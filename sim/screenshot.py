#!/usr/bin/env python3
"""Screenshots end to end: the code of tools/nanolynx_link.py reads the screen of the simulated
Lynx through the BL616's SPI, and each picture is compared, point by point, with what the bench
shows on HDMI at that moment. Run by sim/run_screenshot.sh; the cases run side by side."""

import os
import struct
import subprocess
import sys
import tempfile
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "sim" / "out"
sys.path.insert(0, str(ROOT / "tools"))
import nanolynx_link as nl  # noqa: E402

CASES = {
    "shot48": ["+model=0", "+shotglitch=1"],        # a write to both banks as the pause falls
    "shot48s": ["+model=0", "+smooth=1"],
    "shot48off": ["+model=0", "+shotoff=2", "+shotaltg=1", "+scan=1", "+wide=1"],
    "shot48x3": ["+model=0", "+smooth=1", "+scan=1", "+scan3=1"],
    "shot96": ["+model=1", "+shotma=27d5", "+smooth=1", "+scan=2"],       # wraps in the video RAM
    "shot96x3": ["+model=1", "+shotma=07fe", "+scan=3", "+scan3=1", "+wide=1"],
    "shot128": ["+model=3", "+shotma=0fc3", "+scan=3"],
    "shot128s": ["+model=3", "+smooth=1", "+scan=1"],
    "shot128w": ["+model=3", "+smooth=1", "+wide=1"],
    "shot128x3": ["+model=3", "+shotaltg=1", "+smooth=1", "+scan=2", "+scan3=1"],
}


def read_png(data):
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    at, size, body = 8, None, b""
    while at < len(data):
        length, = struct.unpack_from(">I", data, at)
        kind, chunk = data[at + 4:at + 8], data[at + 8:at + 8 + length]
        assert struct.unpack_from(">I", data, at + 8 + length)[0] == zlib.crc32(kind + chunk)
        size = struct.unpack(">II", chunk[:8]) if kind == b"IHDR" else size
        body += chunk if kind == b"IDAT" else b""
        at += length + 12
    raw, stride = zlib.decompress(body), size[0] * 3 + 1
    return size, [raw[y * stride + 1:(y + 1) * stride] for y in range(size[1])]


def read_ppm(path):
    _, size, top, values = path.read_text().split("\n", 3)
    width, height = map(int, size.split())
    scale = 255 // int(top)
    data = bytes(int(v) * scale for v in values.split())
    return (width, height), [data[y * width * 3:(y + 1) * width * 3] for y in range(height)]


class SimulatedLink(nl.NanoLynxLink):
    """NanoLynxLink over the bench's pipes; it is also the clock of nanolynx_link."""

    def __init__(self, tag):
        self.requests = (OUT / f"{tag}_in").open("wb", buffering=0)
        self.answers = (OUT / f"{tag}_out").open("rb", buffering=0)
        self.count, self.waited, self.lose = 0, 0.0, 0

    def transact(self, payload):
        self.count += 1
        if self.count == self.lose:             # the answer is lost: transact sends it again
            self.exchange(payload)
        return self.exchange(payload)

    def exchange(self, payload):
        self.requests.write(bytes((len(payload),)) + payload)
        answer = b""
        while len(answer) <= len(payload):
            part = self.answers.read(len(payload) + 1 - len(answer))
            if not part:
                raise RuntimeError("the simulation stopped")
            answer += part
        return answer

    def wait(self, seconds):
        self.waited += seconds
        self.requests.write(b"\xfe" * max(1, round(seconds * 1000)))


def run(tag):
    for name in (f"{tag}_in", f"{tag}_out"):
        (OUT / name).unlink(missing_ok=True)
        os.mkfifo(OUT / name)
    log = (OUT / f"{tag}.log").open("w")
    bench = subprocess.Popen([str(OUT / "obj_boot" / "tb_lynx_boot"), "+frames=1000", "+shot=14", f"+tag={tag}",
                              "+overlay=0", *CASES[tag]], cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    link = SimulatedLink(tag)
    results = []
    x3 = "+scan3=1" in CASES[tag]
    # One process per case: nanolynx_link's clock can be the simulation's.
    nl.time.sleep = link.wait
    nl.time.monotonic = lambda: link.waited
    with tempfile.TemporaryDirectory() as folder:
        for native in (True, False):
            before = link.count
            link.lose = before + 300            # one link error in each picture
            size, picture = read_png(nl.save_screenshot(link, Path(folder), native=native).read_bytes())
            shown_size, shown = read_ppm(OUT / f"{tag}_shot{'' if native else '_hdmi'}.ppm")
            if native and x3:                   # HDMI only reads the lines it shows: 5 to 244
                picture, shown = picture[5:245], shown[5:245]
            if not native:                      # the picture's place in the 1280 x 720 one, and the
                left, width = (128, 1024) if "+wide=1" in CASES[tag] else (168, 944) if x3 else (208, 864)
                top, height = (0, 720) if x3 else (8, 704)
                left += 3                       # three points that rgb comes after x
                shown = [row[left * 3:(left + width) * 3] for row in shown[top:top + height]]
                shown_size = (width, height)
            colours = len({row[i:i + 3] for row in picture for i in range(0, len(row), 3)})
            wrong = sum(a[i:i + 3] != b[i:i + 3] for a, b in zip(picture, shown) for i in range(0, len(a), 3))
            results.append((size == shown_size and not wrong and colours >= 4,
                            f"{size[0]}x{size[1]}, {wrong} points unlike the screen, {colours} colours, "
                            f"{link.count - before} requests"))
    if tag == "shot48":                         # a computer that disappears
        link.transact(bytes((nl.CMD_SHOT_HOLD,)))
        held = link.screen_info().held
        link.wait(0.11)
        results.append((held and not link.screen_info().held, "Lynx released without the computer"))
    link.requests.write(b"\0")
    bench.wait()                                # no timeout: that would call time.sleep, the simulation
    return results


def main():
    if len(sys.argv) == 2:
        results = run(sys.argv[1])
        for ok, text in results:
            print("ok  " if ok else "FAIL", f"{sys.argv[1]}: {text}")
        return not all(ok for ok, _ in results)
    with ThreadPoolExecutor() as pool:
        runs = list(pool.map(lambda tag: subprocess.run([sys.executable, __file__, tag], capture_output=True,
                                                       text=True, timeout=300), CASES))
    for done in runs:
        print("\n".join(line for line in done.stdout.splitlines() if line[:4] in ("ok  ", "FAIL")) or done.stderr)
    for tag in CASES:
        print(f"{tag}:", (OUT / f"{tag}.log").read_text().split("screenshots: ")[-1].splitlines()[0])
    return int(any(done.returncode for done in runs))


if __name__ == "__main__":
    raise SystemExit(main())
