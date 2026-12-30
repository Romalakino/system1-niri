"""Hide the cursor, top bar and dock only on an empty, idle Niri workspace."""
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys

marker = Path(os.environ["XDG_RUNTIME_DIR"]) / "niri-idle-bar.hidden"
# Noctalia saves dock-hide across restarts. Remember ownership across reboots too.
state_dir = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
dock_marker = state_dir / "niri-idle-bar" / "dock-hidden"
helper = Path(__file__).with_name("idle-events")
base_config = Path.home() / ".config/niri/config.kdl"
idle_config = Path(__file__).with_name("idle-cursor.kdl")


def command(*args):
    return subprocess.check_output(args, timeout=2)


def restore():
    try:
        restore_bar()
    finally:
        if dock_marker.exists():
            command("noctalia", "msg", "dock-show")
            dock_marker.unlink(missing_ok=True)


def restore_bar():
    if marker.exists():
        try:
            command("niri", "msg", "action", "load-config-file", "--path", str(base_config))
        finally:
            command("noctalia", "msg", "bar-show", "default")
        marker.unlink(missing_ok=True)


def check_workspace():
    workspaces = json.loads(command("niri", "msg", "-j", "workspaces"))
    active = [w for w in workspaces if w["is_active"]]
    if len(active) != 1 or active[0]["active_window_id"] is not None:
        restore()
        return
    if json.loads(command("niri", "msg", "-j", "overview-state"))["is_open"]:
        restore()
        return
    workspace = active[0]["id"]
    windows = json.loads(command("niri", "msg", "-j", "windows"))
    if any(w["workspace_id"] == workspace for w in windows):
        restore()
        return
    if not marker.exists():
        status = json.loads(command("noctalia", "msg", "status"))
        if status["locked"] or status["panelOpen"] or not status["barVisible"]:
            return
        marker.touch(mode=0o600)
        command("noctalia", "msg", "bar-hide", "default")
        command("niri", "msg", "action", "load-config-file", "--path", str(idle_config))
        if command("noctalia", "msg", "config-get", "dock.enabled").strip() == b"true":
            dock_marker.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            dock_marker.touch(mode=0o600)
            command("noctalia", "msg", "dock-hide")
    return workspace


def relevant(line, hidden_workspace):
    if line.startswith((b'{"WorkspacesChanged"', b'{"WorkspaceActivated"',
                        b'{"WorkspaceActiveWindowChanged"', b'{"OverviewOpenedOrClosed"',
                        b'{"WindowClosed"')):
        return True
    if hidden_workspace is not None and line.startswith(b'{"WindowOpenedOrChanged"'):
        window = json.loads(line)["WindowOpenedOrChanged"]["window"]
        return window.get("workspace_id") == hidden_workspace
    return False


def while_idle(events):
    # Subscribe only during inactivity, so a window opening also restores the bar.
    with socket.socket(socket.AF_UNIX) as stream:
        stream.connect(os.environ["NIRI_SOCKET"])
        stream.sendall(b'"EventStream"\n')
        hidden_workspace = None
        pending = b""
        while True:
            ready, _, _ = select.select([events, stream], [], [])
            if events in ready:
                if events.readline() != b"active\n":
                    raise RuntimeError("Idle event stream stopped")
                return
            data = stream.recv(65536)
            if not data:
                raise RuntimeError("Niri event stream stopped")
            *lines, pending = (pending + data).split(b"\n")
            if any(relevant(line, hidden_workspace) for line in lines):
                hidden_workspace = check_workspace()


def main():
    restore()
    if sys.argv[1] == "restore":
        return
    proc = subprocess.Popen([helper, sys.argv[1]], stdout=subprocess.PIPE, bufsize=0)
    try:
        for event in proc.stdout:
            if event == b"idle\n":
                while_idle(proc.stdout)
                restore()
        raise RuntimeError("Wayland idle monitor stopped")
    finally:
        proc.terminate()
        proc.wait()
        restore()


if __name__ == "__main__":
    main()
