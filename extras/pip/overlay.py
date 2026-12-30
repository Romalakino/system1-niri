import mmap,cairo
import gi, signal, sys, subprocess,json
for lib,v in [('Gtk','3.0'),('GtkLayerShell','0.1'),('Gst','1.0'),('GstApp','1.0')]: gi.require_version(lib,v)
from gi.repository import GLibUnix,Gtk,GtkLayerShell as Layer,Gio,GLib,Gst,GstApp,GdkPixbuf
gi.require_version("GstAllocators","1.0")
gi.require_version("GstVideo","1.0")
from gi.repository import GstAllocators,GstVideo
wid,x,y,width,height=map(int,sys.argv[1:])
windows=json.loads(subprocess.check_output(['niri','msg','-j','windows']))
if not any(w['id']==wid and w['app_id']=='firefox' and w['title'] in ('Картинка в картинке','Picture-in-Picture') for w in windows): sys.exit()
Gst.init(None)
win=Gtk.Window()
Layer.init_for_window(win)
Layer.set_namespace(win,'firefox-pip-local')
Layer.set_layer(win,Layer.Layer.OVERLAY)
Layer.set_exclusive_zone(win,-1)
Layer.set_keyboard_mode(win,Layer.KeyboardMode.NONE)
for edge,margin in [(Layer.Edge.TOP,y),(Layer.Edge.LEFT,x)]:
    Layer.set_anchor(win,edge,True)
    Layer.set_margin(win,edge,margin)
img=Gtk.Image()
win.add(img)
win.connect('button-press-event',lambda *_:subprocess.run(['niri','msg','action','focus-window','--id',str(wid)]))
win.add_events(1<<8)
bus=Gio.bus_get_sync(Gio.BusType.SESSION)
base='org.gnome.Mutter.ScreenCast'
def call(path,suffix,method,props=None):
    args=None if props is None else GLib.Variant('(a{sv})',(props,))
    return bus.call_sync(base,path,base+suffix,method,args,None,Gio.DBusCallFlags.NONE,2500).unpack()
session,=call('/org/gnome/Mutter/ScreenCast','','CreateSession',{})
pipe=None
def update(sink):
    sample=sink.try_pull_sample(0)
    if sample and sample.get_buffer().n_memory():
        buf=sample.get_buffer()
        fd=GstAllocators.dmabuf_memory_get_fd(buf.peek_memory(0))
        meta=GstVideo.buffer_get_video_meta(buf)
        stride=meta.stride[0]
        if stride<4*width or meta.height<height: return True
        with mmap.mmap(fd,stride*height,access=mmap.ACCESS_READ) as data:
            frame=bytearray(data)
        surface=cairo.ImageSurface.create_for_data(frame,cairo.FORMAT_RGB24,width,height,stride)
        img.set_from_surface(surface)
        if not win.get_visible(): win.show_all()
    return True
def ready(bus,sender,path,iface,signal_name,args,*_):
    global pipe
    node,=args.unpack()
    pipe=Gst.parse_launch(f'pipewiresrc path={node} ! video/x-raw(memory:DMABuf),format=DMA_DRM,drm-format=AR24 ! queue leaky=downstream max-size-buffers=2 ! appsink name=video async=false sync=false max-buffers=1 drop=true')
    watch=pipe.get_bus()
    watch.add_signal_watch()
    watch.connect('message::error',lambda b,m: (print(m.parse_error(),flush=True),Gtk.main_quit()))
    watch.connect('message::eos',lambda *_:Gtk.main_quit())
    pipe.set_state(Gst.State.PLAYING)
    GLib.timeout_add(8,update,pipe.get_by_name('video'))
try:
    stream,=call(session,'.Session','RecordWindow',{'window-id':GLib.Variant('t',wid)})
    bus.signal_subscribe(base,base+'.Stream','PipeWireStreamAdded',stream,None,Gio.DBusSignalFlags.NONE,ready)
    GLib.io_add_watch(0,GLib.IO_HUP|GLib.IO_IN,lambda *_:Gtk.main_quit())
    call(session,'.Session','Start')
    GLib.timeout_add_seconds(4,lambda: False if win.get_visible() else Gtk.main_quit())
    Gtk.main()
finally:
    try: call(session,'.Session','Stop')
    except GLib.Error as e: print(e,flush=True)
    if pipe: pipe.set_state(Gst.State.NULL)
