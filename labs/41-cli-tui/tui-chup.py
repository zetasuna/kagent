# Chay mot lenh trong pseudo-terminal N giay roi tat, in chu nhin thay duoc tren man hinh (bo ma ANSI).
# Dung de chup man hinh dau cua TUI `kagent` ma khong can go phim.
# Cach dung: python3 labs/41-cli-tui/tui-chup.py <giay> <lenh...>
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

sec = float(sys.argv[1])
cmd = sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"
    os.execvp(cmd[0], cmd)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 140, 0, 0))   # 40 dong x 140 cot
buf = b""
end = time.time() + sec
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            buf += os.read(fd, 65536)
        except OSError:
            break
os.kill(pid, signal.SIGTERM)
time.sleep(0.3)
try:
    os.kill(pid, signal.SIGKILL)
except ProcessLookupError:
    pass
s = buf.decode("utf-8", "replace")
s = re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "\n", s)            # ma dieu khien CSI
s = re.sub(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", "", s)        # ma OSC
s = re.sub(r"\x1b[()=>][A-Z0-9]?", "", s)
seen = []
for line in s.replace("\r", "\n").split("\n"):
    line = line.strip()
    if line and line not in seen:
        seen.append(line)
print("\n".join(seen))
