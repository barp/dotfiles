#!/usr/bin/python3
"""Bridge fcitx5's kimpanel protocol to line-delimited JSON on stdout.

Quickshell 0.3.1 ships only DBusMenu and Io -- no generic D-Bus -- so the QML
panel cannot speak to fcitx directly. This owns the bus name that makes fcitx
hand over candidate rendering, and relays what it hears.

The shebang is deliberate: /usr/bin/python3, not mise's, because PyGObject is
a pacman package and is absent from the mise interpreter.

Two halves of the protocol, which is the thing worth knowing here:

  * org.kde.kimpanel.inputmethod -- broadcast SIGNALS carrying visibility and
    aux text (ShowLookupTable, UpdateAux, ...). Observed empirically.

  * org.kde.impanel2 -- METHOD CALLS to /org/kde/impanel carrying the actual
    candidates: SetLookupTable(as labels, as texts, as attrs, b hasPrev,
    b hasNext, i cursor, i layout). The highlighted candidate arrives as
    `cursor` here and nowhere else -- there is no UpdateLookupTableCursor
    signal in practice, so subscribing to signals alone yields a candidate
    list that is both empty and unhighlighted.

Verified against a live capture of fcitx5 5.1.22 + mozc, not from the spec.
"""

import json
import sys

import gi

gi.require_version("GLib", "2.0")
gi.require_version("Gio", "2.0")
from gi.repository import GLib, Gio  # noqa: E402

IMPANEL_PATH = "/org/kde/impanel"
IMPANEL_IFACE = "org.kde.impanel"
IMPANEL2_IFACE = "org.kde.impanel2"
INPUTMETHOD_IFACE = "org.kde.kimpanel.inputmethod"

NODE_XML = """
<node>
  <interface name='org.kde.impanel'>
    <signal name='PanelCreated'/>
  </interface>
  <interface name='org.kde.impanel2'>
    <method name='SetLookupTable'>
      <arg type='as' name='labels' direction='in'/>
      <arg type='as' name='texts' direction='in'/>
      <arg type='as' name='attrs' direction='in'/>
      <arg type='b' name='hasPrev' direction='in'/>
      <arg type='b' name='hasNext' direction='in'/>
      <arg type='i' name='cursor' direction='in'/>
      <arg type='i' name='layout' direction='in'/>
    </method>
    <method name='SetSpotRect'>
      <arg type='i' name='x' direction='in'/>
      <arg type='i' name='y' direction='in'/>
      <arg type='i' name='w' direction='in'/>
      <arg type='i' name='h' direction='in'/>
    </method>
    <method name='SetRelativeSpotRect'>
      <arg type='i' name='x' direction='in'/>
      <arg type='i' name='y' direction='in'/>
      <arg type='i' name='w' direction='in'/>
      <arg type='i' name='h' direction='in'/>
    </method>
  </interface>
</node>
"""

state = {
    "preedit": "",
    "preeditVisible": False,
    "aux": "",
    "auxVisible": False,
    "labels": [],
    "texts": [],
    "cursor": -1,
    "hasPrev": False,
    "hasNext": False,
    "tableVisible": False,
}


def emit():
    sys.stdout.write(json.dumps(state, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def log(msg):
    sys.stderr.write(f"kimpanel-bridge: {msg}\n")
    sys.stderr.flush()


def on_method(_conn, _sender, _path, _iface, method, params, invocation):
    if method == "SetLookupTable":
        labels, texts, _attrs, has_prev, has_next, cursor, _layout = params
        state["labels"] = [str(x) for x in labels]
        state["texts"] = [str(x) for x in texts]
        state["hasPrev"] = bool(has_prev)
        state["hasNext"] = bool(has_next)
        state["cursor"] = int(cursor)
        emit()
    # SetSpotRect / SetRelativeSpotRect are where the caret is. Deliberately
    # ignored: the whole point of this panel is to stop following a position
    # that Proton games never report correctly.
    invocation.return_value(None)


def on_signal(_conn, _sender, _path, _iface, member, params):
    args = list(params) if params is not None else []

    if member == "UpdatePreeditText":
        # Usually empty: with on-the-spot the client draws its own preedit.
        state["preedit"] = str(args[0]) if args else ""
    elif member == "ShowPreedit":
        state["preeditVisible"] = bool(args[0]) if args else False
    elif member == "UpdateAux":
        # Carries mozc's position readout, e.g. "[2/19]".
        state["aux"] = str(args[0]) if args else ""
    elif member == "ShowAux":
        state["auxVisible"] = bool(args[0]) if args else False
    elif member == "ShowLookupTable":
        state["tableVisible"] = bool(args[0]) if args else False
    elif member == "Enable":
        if not (bool(args[0]) if args else False):
            state.update(preedit="", labels=[], texts=[], cursor=-1,
                         tableVisible=False, preeditVisible=False,
                         aux="", auxVisible=False)
    else:
        return
    emit()


def on_name_acquired(conn, name, _user_data=None):
    conn.emit_signal(None, IMPANEL_PATH, IMPANEL_IFACE, "PanelCreated", None)
    log(f"owned {name}, panel announced")


def on_name_lost(_conn, name, _user_data=None):
    log(f"lost {name}; exiting")
    loop.quit()


conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
node = Gio.DBusNodeInfo.new_for_xml(NODE_XML)
for iface in node.interfaces:
    conn.register_object(IMPANEL_PATH, iface, on_method, None, None)
conn.signal_subscribe(
    None, INPUTMETHOD_IFACE, None, None, None,
    Gio.DBusSignalFlags.NONE, on_signal,
)
Gio.bus_own_name_on_connection(
    conn, IMPANEL_IFACE, Gio.BusNameOwnerFlags.REPLACE,
    on_name_acquired, on_name_lost,
)

emit()
loop = GLib.MainLoop()
loop.run()
