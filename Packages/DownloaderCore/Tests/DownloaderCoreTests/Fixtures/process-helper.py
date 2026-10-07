# Test-only process tree and arbitrary pipe boundaries; no product shell/script support.
import os, signal, sys, time
mode = sys.argv[1]
if mode == 'tree':
    pid = os.fork()
    if pid == 0:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        while True: time.sleep(0.02)
    print(f'{os.getpid()} {pid}', flush=True)
    while True: time.sleep(0.02)
elif mode == 'ffmpeg-tree':
    import subprocess
    child = subprocess.Popen([sys.argv[2], '-v', 'error', '-re', '-f', 'lavfi', '-i', 'color=s=320x180:r=30', '-f', 'null', '-'])
    print(f'{os.getpid()} {child.pid}', flush=True)
    while True: time.sleep(0.02)
elif mode == 'pipes':
    for _ in range(100):
        os.write(2, b'e' * 16384)
        for byte in '雪\n'.encode(): os.write(1, bytes([byte]))
elif mode == 'hang':
    while True: time.sleep(0.02)
elif mode == 'fail':
    sys.exit(7)
