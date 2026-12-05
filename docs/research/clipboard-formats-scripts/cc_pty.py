"""Drive Claude Code's prompt in a pseudo-terminal and report image chips.

Usage: python3 -I cc_pty.py <workdir> <payload-name>
Payloads are terminal byte sequences that a terminal would send on paste or keypress.
Nothing is submitted: the script never sends a bare Enter after the payload.
"""
import os, pty, re, select, sys, time

workdir, payload_name = sys.argv[1], sys.argv[2]
P1 = "/tmp/slots-research/out/shot 1.png"
P2 = "/tmp/slots-research/out/shot-2.png"
BP_START, BP_END = b"\x1b[200~", b"\x1b[201~"
payloads = {
    "empty-paste": BP_START + BP_END,
    "ctrl-v": b"\x16",
    "one-path": BP_START + P2.encode() + BP_END,
    "two-paths-escaped": BP_START + (P1.replace(" ", "\\ ") + " " + P2).encode() + BP_END,
    "text-and-paths": BP_START + ("Comment for shot 1\n" + P1.replace(" ", "\\ ") + "\nComment for shot 2\n" + P2).encode() + BP_END,
    "file-url": BP_START + ("file://" + P2).encode() + BP_END,
    "inline-path": BP_START + ("look at " + P2 + " please").encode() + BP_END,
}
data = payloads[payload_name]

pid, fd = pty.fork()
if pid == 0:
    os.chdir(workdir)
    os.environ["TERM"] = "xterm-256color"
    os.execvp("claude", ["claude"])

def read_for(seconds):
    out = b""
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 65536)
            except OSError:
                break
            if not chunk:
                break
            out += chunk
    return out

def plain(b):
    s = b.decode("utf-8", "replace")
    s = re.sub(r"\x1b\[[0-9;?<>=]*[ -/]*[@-~]", " ", s)
    s = re.sub(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", " ", s)
    return re.sub(r"[ \t]+", " ", s)

boot = read_for(12)
# Enable bracketed paste is announced by the app with ESC[?2004h.
print("bracketed paste enabled:", b"\x1b[?2004h" in boot)
os.write(fd, data)
after = read_for(6)
text = plain(after)
chips = sorted(set(re.findall(r"\[Image #\d+\]", text)))
print("payload:", payload_name)
if os.environ.get("DBG"): print("BOOT>>", plain(boot)[-1500:]); print("AFTER>>", text[-2500:])
print("image chips:", chips)
for needle in ["No image found", "Comment for shot", "shot-2.png", "shot 1.png", "file://", "Image in clipboard", "look at"]:
    if needle in text:
        print("saw:", needle)
os.write(fd, b"\x03")
time.sleep(0.3)
os.write(fd, b"\x03")
time.sleep(0.5)
try:
    os.kill(pid, 9)
except ProcessLookupError:
    pass
