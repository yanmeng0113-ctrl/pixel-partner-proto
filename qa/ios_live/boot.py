import hashlib
import json
import os
import re
import subprocess
from pathlib import Path

out = Path(os.environ["RUNNER_TEMP"]) / "evidence"
fixture = Path("game/samples/sample_cat_orange_01.jpg")
sha = hashlib.sha256(fixture.read_bytes()).hexdigest()
assert sha == "4a48b298b0a3b17cf50107d7e00274c46fd2ee0b3d7cd677cb04de8bd95c48b8"

def sim(*args, timeout=100):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()

devices = json.loads(sim("list", "devices", "available", "--json"))["devices"]
phones = []
for runtime, choices in devices.items():
    if ".iOS-" not in runtime:
        continue
    ver = tuple(int(i) for i in re.findall(r"\d+", runtime.split(".iOS-")[1]))
    for d in choices:
        if d["name"].startswith("iPhone"):
            priority = (ver[0] == 18, d["name"] == "iPhone 16", "SE" not in d["name"], "Pro" not in d["name"], ver)
            phones.append((priority, runtime, d))
assert phones, devices.keys()
_, runtime, d = max(phones, key=lambda t:t[0])
udid = d["udid"]
info = dict(runtime=runtime, model=d["name"], udid=udid, selected_source_sha256=sha)
(out/"device.json").write_text(json.dumps(info, indent=2))
print(info, flush=True)
if d["state"] != "Booted":
    sim("boot", udid, timeout=130)
print(sim("bootstatus", udid, "-b", timeout=650), flush=True)
sim("addmedia", udid, str(fixture.resolve()))
print("Orange cat added to photo library", flush=True)
