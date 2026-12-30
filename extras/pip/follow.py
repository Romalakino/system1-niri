import select, os, socket, json, subprocess as sp, sys, pathlib, signal
def msg(*args):
    with socket.socket(socket.AF_UNIX) as s:
        s.connect(os.environ['NIRI_SOCKET'])
        s.sendall((json.dumps(args[0])+'\n').encode())
        return json.loads(s.makefile().readline())['Ok'][args[0]]
def action(name,*args):
    return sp.run(['niri','msg','action',name,*map(str,args)]).returncode == 0
def pip(w):
    return w.get('app_id')=='firefox' and w.get('title') in ('Картинка в картинке','Picture-in-Picture')
child=key=None
def overlay(target):
    global child,key
    if key==target: return
    if child and child.poll() is None:
        child.stdin.close()
        try: child.wait(timeout=1)
        except sp.TimeoutExpired: child.kill()
    key=target
    script=pathlib.Path(__file__).with_name('overlay.py')
    if target and script.exists():
        child=sp.Popen([sys.executable,str(script),*map(str,target)],stdin=sp.PIPE)
def sync():
    windows=msg('Windows')
    ws=next((x for x in msg('Workspaces') if x['is_focused']),None)
    target=None
    for w in windows:
        if not pip(w) or not ws: continue
        i=w['id']
        if not w['is_floating']:
            if not action('move-window-to-floating','--id',i): continue
            action('set-window-width','--id',i,448)
            action('set-window-height','--id',i,252)
        if w['workspace_id']!=ws['id']:
            action('move-window-to-workspace','--window-id',i,'--focus','false',ws['idx'])
            continue
        focus=next((x for x in windows if x['is_focused']),None)
        pos=w['layout']['tile_pos_in_workspace_view']
        if focus and focus['id']!=i and pos:
            out=msg('Outputs')[ws['output']]['logical']
            size=w['layout']['window_size']
            other=focus['layout']
            corner=other['tile_pos_in_workspace_view']
            overlap=focus['is_floating'] and corner and all(
                a<b+m and b<a+n for a,n,b,m in zip(pos,size,corner,other['tile_size']))
            if overlap or other['window_size']==[out['width'],out['height']]:
                xy=[max(0,min(round(v),out[d]-n)) for v,d,n in zip(pos,('width','height'),size)]
                target=(i,*xy,*size)
    overlay(target)
signal.signal(signal.SIGTERM,lambda *_:sys.exit())
try:
    ids=set()
    with socket.socket(socket.AF_UNIX) as s:
        s.connect(os.environ['NIRI_SOCKET'])
        s.sendall(b'"EventStream"\n')
        tail=b''
        while True:
            data=s.recv(262144)
            if not data: break
            lines= (tail+data).split(b'\n')
            tail=lines.pop()
            dirty=False
            for line in lines:
                name,data=next(iter(json.loads(line).items()))
                if name=='WindowsChanged':
                    ids={w['id'] for w in data['windows'] if pip(w)}
                elif name=='WindowOpenedOrChanged':
                    w=data['window']
                    (ids.add if pip(w) else ids.discard)(w['id'])
                elif name=='WindowClosed': ids.discard(data['id'])
                elif name not in ('WorkspaceActivated','WorkspacesChanged','WindowFocusChanged','WindowLayoutsChanged'): continue
                dirty=True
            if not dirty: continue
            if ids:
                sync()
                if select.select([s],[],[],0)[0]:
                    import time
                    time.sleep(.009)
            else: overlay(None)
finally: overlay(None)
