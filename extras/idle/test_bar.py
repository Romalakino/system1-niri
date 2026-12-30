import os, json, socket, time, threading
import bar
from pathlib import Path
bar.marker=Path("test-marker")
bar.dock_marker=Path("test-dock-marker")
dock_calls=[]
dock_enabled=True
ws = [{"id":1, "is_active":True, "active_window_id":8},{"id":2,"is_active":False,"active_window_id":None}]
wins = [{"workspace_id":1}]
status = dict(locked=False,panelOpen=False,barVisible=True)
overview = dict(is_open=False)
calls=[]
configs=[]
def run(*a):
    if a[0]=='niri' and a[2]=='action':
        configs.append(a[-1])
        return
    if a[0]=='niri':
        return json.dumps({'windows':wins,'overview-state':overview,'workspaces':ws}[a[-1]])
    if a[-1]=='dock.enabled': return b'true' if dock_enabled else b'false'
    if a[-1] in ('dock-hide','dock-show'):
        dock_calls.append(a[-1])
        return
    if a[-1]=='status': return json.dumps(status)
    assert a[-1]=='default'
    calls.append(a[-2])
    status['barVisible']=a[-2]=='bar-show'
bar.command=run
bar.check_workspace()
assert calls==[]
ws[0]['is_active']=False
ws[1]['is_active']=True
for key in ['locked','panelOpen','barVisible']:
    status[key]=not status[key]
    bar.check_workspace()
    status[key]=not status[key]
    assert calls==[]
overview['is_open']=True
bar.check_workspace()
overview['is_open']=False
assert calls==[]
print('occupied / locked / panel / already hidden / overview: OK')
r,w=os.pipe()
server=socket.socket(socket.AF_UNIX)
os.environ["NIRI_SOCKET"]=str(Path("test_socket").resolve())
server.bind(os.environ["NIRI_SOCKET"])
server.listen()
def listener():
    bar.while_idle(os.fdopen(r,'rb',buffering=0))
    bar.restore()
t=threading.Thread(target=listener,daemon=True)
t.start()
conn,_=server.accept()
assert conn.recv(100)==b'"EventStream"\n'
def event(name,data,expected):
    conn.sendall(json.dumps({name:data}).encode()+b'\n')
    for _ in range(100):
        if len(calls)>=len(expected):break
        time.sleep(0.01)
    assert calls==expected, calls
event("WorkspacesChanged",{},['bar-hide'])
wins.append({"workspace_id":2})
event("WindowOpenedOrChanged",{"window":wins[-1]},["bar-hide","bar-show"])
wins.pop()
event("WindowClosed",{},["bar-hide","bar-show","bar-hide"])
os.write(w,b'active\n')
t.join(1)
assert calls==['bar-hide','bar-show']*2 and not bar.marker.exists()
print('empty desktop / new window / last window closed / activity: OK')
Path("test_socket").unlink()
assert configs==[str(bar.idle_config),str(bar.base_config)]*2
print('cursor config switches and restores: OK')

assert dock_calls==['dock-hide','dock-show']*2 and not bar.dock_marker.exists()
dock_enabled=False
bar.check_workspace()
bar.restore()
assert dock_calls==['dock-hide','dock-show']*2
bar.dock_marker.touch()
bar.restore()
assert dock_calls[-1]=='dock-show' and len(dock_calls)==5 and not bar.dock_marker.exists()
print('dock idle, resume, disabled preference, restart recovery: OK')
