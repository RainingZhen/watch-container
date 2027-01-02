"""Match actual 45 mm runtimes. Require ten native PNGs at S8 resolution."""
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

out = Path("preview")
extra = ["cooking-detail", "todo-detail", "order", "scrub", "rail-hours", "rail-seconds", "rail-open"]


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def prepare():
    ids = [p["id"] for p in load(Path("modules.json"))["pages"]]
    if len(ids) != 10 or len(set(ids)) != 10 or ids[0] != "glance":
        raise ValueError("Expected 10 unique pages starting with glance")
    if not all(re.fullmatch(r"[A-Za-z0-9_-]+", name) for name in ids):
        raise ValueError("Unsafe or unrecognized page ID")
    (out / "pages.txt").write_text("".join(
        f"{i:02d} {name}\n" for i, name in enumerate(ids, 1)
    ))
    (out / "pages.txt").open("a").writelines(f"{i:02d} {name}\n" for i, name in enumerate(extra, 11))
    # Frame 18 is the later reading of the live countdown in the same session.
    with (out / "pages.txt").open("a") as plan:
        plan.write("19 glance-mid\n20 launcher\n21 parcel-single\n22 parcel-double\n"
                   "23 parcel-detail\n24 parcel-many\n25 parcel-empty\n26 setup\n"
                   "27 weather-rain\n28 weather-stale\n29 weather-empty\n")
    devices = load(out / "devices.json")["devicetypes"]
    runtimes = load(out / "runtimes.json")["runtimes"]
    runtimes = sorted((r for r in runtimes
                       if ".watchOS-" in r["identifier"] and r.get("isAvailable", True)
                       and int(r["version"].split(".")[0]) >= 10),
                      key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True)
    matches = [d for d in devices if "Apple Watch" in d["name"]
               and re.search(r"\b45\s*mm\b", d["name"], re.I)]
    matches.sort(key=lambda d: ("Series 8" not in d["name"], "Series 9" not in d["name"]))
    choices = []
    for device in matches:
        for runtime in runtimes:
            supported = {s["identifier"] for s in runtime.get("supportedDeviceTypes", [])}
            if not supported or device["identifier"] in supported:
                choices.append(f'{device["identifier"]} {runtime["identifier"]}\n')
    if not choices:
        raise RuntimeError("No compatible 45 mm watchOS simulator; see devices.json and runtimes.json")
    (out / "candidates.txt").write_text("".join(choices))


def verify():
    seen = set()
    for line in (out / "pages.txt").read_text().splitlines():
        name = line.replace(" ", "-") + ".png"
        data = (out / "pages" / name).read_bytes()
        if (data[:8] != b"\x89PNG\r\n\x1a\n" or
                struct.unpack(">II", data[16:24]) != (396, 484)):
            raise ValueError(f"{name}: expected a native 396 x 484 PNG")
        digest = hashlib.sha256(data).digest()
        if digest in seen:
            raise ValueError(f"{name}: duplicated screenshot")
        seen.add(digest)
    second = (out / "pages/18-rail-later.png").read_bytes()
    if hashlib.sha256(second).digest() in seen or struct.unpack(">II", second[16:24]) != (396, 484):
        raise ValueError("Expected a second distinct countdown frame at 396 x 484")
    if len(seen) != 28:
        raise ValueError("Missing page screenshots")


if __name__ == "__main__":
    verify() if "--verify" in sys.argv else prepare()
