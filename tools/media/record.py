"""Grava o fim de uma partida em lote como GIF ou MP4 (PrintWindow, funciona com a janela coberta).

uso: python tools/media/record.py <fila.json> <saida.gif|.mp4> [--tail 14] [--caption "texto"] [--fps 12]
     python tools/media/record.py <luta.replay> <saida.mp4> --live --fps 30 --tail 90   # luta gravada, inteira

Roda run_batch.py com a fila (1 partida), copia a area cliente da janela do jogo num buffer
circular e, quando o jogo fecha (fim de partida no lote), salva os ultimos --tail segundos.
Quadros repetidos (IA pensando, tela parada) saem: o clipe mostra so a acao. --caption
desenha uma faixa com o texto em cima. MP4 precisa do ffmpeg do pacote imageio-ffmpeg.
--live mantem os quadros repetidos (velocidade real, com a pausa de impacto): pra replay.
A janela nao pode estar minimizada.
"""
import argparse, collections, ctypes, ctypes.wintypes as W, io, json, os, subprocess, sys, tempfile, time
from PIL import Image, ImageChops, ImageDraw, ImageFont

ap = argparse.ArgumentParser()
ap.add_argument("queue")
ap.add_argument("out")
ap.add_argument("--tail", type=float, default=14)
ap.add_argument("--caption", default="")
ap.add_argument("--fps", type=int, default=12)
ap.add_argument("--live", action="store_true")
ap.add_argument("--width", type=int, default=0, help="0 = 640 no GIF, 1280 no MP4")
a = ap.parse_args()
MP4 = a.out.lower().endswith(".mp4")
WIDTH = a.width or (1280 if MP4 else 640)

u32, g32 = ctypes.windll.user32, ctypes.windll.gdi32
u32.SetProcessDPIAware()
VP = ctypes.c_void_p  # handles sao ponteiros de 64 bits; sem restype o ctypes os corta para int
for fn, res, args in ((u32.GetWindowDC, VP, [VP]), (u32.ReleaseDC, ctypes.c_int, [VP, VP]),
                      (u32.PrintWindow, ctypes.c_bool, [VP, VP, ctypes.c_uint]),
                      (u32.GetClientRect, ctypes.c_bool, [VP, VP]), (u32.IsWindow, ctypes.c_bool, [VP]),
                      (g32.CreateCompatibleDC, VP, [VP]), (g32.CreateCompatibleBitmap, VP, [VP, ctypes.c_int, ctypes.c_int]),
                      (g32.SelectObject, VP, [VP, VP]), (g32.DeleteObject, ctypes.c_bool, [VP]), (g32.DeleteDC, ctypes.c_bool, [VP]),
                      (g32.GetDIBits, ctypes.c_int, [VP, VP, ctypes.c_uint, ctypes.c_uint, VP, VP, ctypes.c_uint])):
    fn.restype, fn.argtypes = res, args


def game_hwnd():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq YourOnlyMoveIsHUSTLE.exe", "/FO", "CSV", "/NH"],
                         capture_output=True, text=True).stdout
    pids = {int(l.split('","')[1]) for l in out.splitlines() if l.startswith('"YourOnly')}
    found = []

    def cb(h, _):
        pid = W.DWORD()
        u32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        if pid.value in pids and u32.IsWindowVisible(h):
            found.append(h)
        return True
    u32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, W.HWND, W.LPARAM)(cb), 0)
    return found[0] if found else None


def grab(h):
    # PrintWindow com PW_CLIENTONLY|PW_RENDERFULLCONTENT (1|2): le a janela mesmo atras de outras
    r = W.RECT()
    u32.GetClientRect(h, ctypes.byref(r))
    w, ht = r.right, r.bottom
    if w < 100 or ht < 100:
        return None
    wdc = u32.GetWindowDC(h)
    mdc = g32.CreateCompatibleDC(wdc)
    bmp = g32.CreateCompatibleBitmap(wdc, w, ht)
    g32.SelectObject(mdc, bmp)
    u32.PrintWindow(h, mdc, 3)
    bi = (ctypes.c_uint32 * 10)(40, w, (-ht) & 0xffffffff, 1 | (32 << 16), 0, 0, 0, 0, 0, 0)
    buf = ctypes.create_string_buffer(w * ht * 4)
    g32.GetDIBits(mdc, bmp, 0, ht, buf, bi, 0)
    g32.DeleteObject(bmp)
    g32.DeleteDC(mdc)
    u32.ReleaseDC(h, wdc)
    return Image.frombuffer("RGB", (w, ht), buf, "raw", "BGRX", 0, 1)


def caption(img, text):
    if not text:
        return img
    d = ImageDraw.Draw(img)
    size = max(14, img.width // 40)
    try:
        font = ImageFont.truetype("segoeuib.ttf", size)
    except OSError:
        font = ImageFont.load_default()
    pad = size // 2
    d.rectangle((0, 0, img.width, size + 2 * pad), fill=(0, 0, 0))
    d.text((pad * 2, pad), text, font=font, fill=(255, 255, 255))
    return img


batch = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "batch")
if a.queue.endswith(".replay"):
    q = {"matches": [{"p1": "?", "p2": "?", "variant": "replay", "replay": os.path.abspath(a.queue).replace("\\", "/")}]}
    a.queue = os.path.join(tempfile.mkdtemp(), "replay.json")
    json.dump(q, open(a.queue, "w", encoding="utf-8"))
proc = subprocess.Popen([sys.executable, "run_batch.py", os.path.abspath(a.queue), "--jobs", "1", "--procdump", "never"], cwd=batch)
buf = collections.deque(maxlen=int(a.tail * a.fps * 4))  # folga: quadros parados saem depois
last, h, first, n = None, None, 0, 0
while proc.poll() is None:
    t0 = time.time()
    if h is None or not u32.IsWindow(h):
        h = game_hwnd()
    img = grab(h) if h and u32.IsWindow(h) else None
    if img is not None:
        img = img.resize((WIDTH, int(img.height * WIDTH / img.width) // 2 * 2))
        first = first or t0
        new = last is None or ImageChops.difference(img, last).getbbox()
        if new:
            j = io.BytesIO()
            img.save(j, "JPEG", quality=95)
            shot, last = j.getvalue(), img
        if a.live:  # um quadro a cada 1/fps, repetindo o ultimo se a copia atrasou
            due = int((time.time() - first) * a.fps) + 1 - n
            buf.extend([shot] * due)
            n += due
        elif new:
            buf.append(shot)
    time.sleep(max(0, 1 / a.fps - (time.time() - t0)))

frames = list(buf)  # JPEG fechado: aberto, 60 s de 1280x720 a 30 fps passaria de 5 GB
while frames and Image.open(io.BytesIO(frames[-1])).convert("L").getextrema()[1] < 20:  # janela fechando (preto)
    frames.pop()
frames = frames[-int(a.tail * a.fps):]
if not frames:
    sys.exit("nenhum quadro capturado")


def titled(b):
    return caption(Image.open(io.BytesIO(b)).convert("RGB"), a.caption)


if MP4:
    import imageio_ffmpeg
    ff = subprocess.Popen([imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "image2pipe", "-c:v", "mjpeg",
                           "-framerate", str(a.fps), "-i", "-", "-c:v", "libx264", "-preset", "medium", "-crf", "20",
                           "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.out], stdin=subprocess.PIPE)
    for b in frames:
        if a.caption:
            titled(b).save(ff.stdin, "JPEG", quality=95)
        else:
            ff.stdin.write(b)
    ff.stdin.close()
    ff.wait()
else:
    p = [titled(b).convert("P", palette=Image.ADAPTIVE, colors=128) for b in frames]
    p[0].save(a.out, save_all=True, append_images=p[1:], duration=int(1000 / a.fps), loop=0, optimize=True)
print(a.out, len(frames), "quadros,", len(set(map(id, frames))), "diferentes,", round(os.path.getsize(a.out) / 2 ** 20, 1), "MB")
