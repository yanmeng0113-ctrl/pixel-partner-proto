"""Verify real Safari screenshots after giving the iPhone simulator the host's memory."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
from urllib.request import urlopen

URL = "https://yanmeng0113-ctrl.github.io/pixel-partner-proto/"
OUT = Path(os.environ["RUNNER_TEMP"]) / "iphone-smoke"
OUT.mkdir(exist_ok=True)

def sim(*args, timeout=90):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()

def main():
    devices = json.loads(sim("list", "devices", "available", "--json"))["devices"]
    choices = [(runtime, device) for runtime, phones in devices.items() for device in phones
               if ".iOS-" in runtime and device["name"].startswith("iPhone")]
    def priority(choice):
        runtime, device = choice
        name = device["name"]
        return ("SE" in name, name.endswith("e"), "Pro" not in name, "Max" not in name, runtime)
    runtime, phone = max(choices, key=priority)
    udid = phone["udid"]
    with urlopen(URL + "build-info.json", timeout=25) as response:
        release = json.load(response)["source_sha"]
    receipt = {"runtime": runtime, "device": phone["name"], "source_sha": release, "url": URL, "samples": []}
    def save():
        (OUT / "ios.json").write_text(json.dumps(receipt, ensure_ascii=False, indent=2))
    save()
    print("Selected", phone["name"], runtime, flush=True)
    ocr = Path(os.environ["RUNNER_TEMP"]) / "read-iphone-screen"
    subprocess.run(["xcrun", "swiftc", str(Path(__file__).with_name("ios_read_screen.swift")), "-o", str(ocr)],
                   check=True, timeout=160)
    if phone["state"] != "Booted":
        sim("boot", udid)
    sim("bootstatus", udid, "-b", timeout=540)
    frames = []
    try:
        start = time.monotonic()
        sim("openurl", udid, URL)
        for delay in (5, 18, 36, 65, 100, 145):
            time.sleep(max(0, delay - (time.monotonic() - start)))
            frame = OUT / f"safari-{delay}.png"
            sim("io", udid, "screenshot", str(frame))
            elapsed = round(time.monotonic() - start, 1)
            frames.append((frame, elapsed))
            print("Saved Safari display at", elapsed, flush=True)
        try:
            predicate = '(eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "termination") AND (eventMessage CONTAINS[c] "Safari" OR eventMessage CONTAINS[c] "WebContent")'
            with (OUT / "simulator.log").open("w") as log:
                subprocess.run(["xcrun","simctl","spawn",udid,"log","show","--last","4m","--style","compact","--predicate",predicate],
                               stdout=log, stderr=subprocess.STDOUT, timeout=25)
        except subprocess.TimeoutExpired:
            print("Diagnostic log was truncated", flush=True)
    finally:
        sim("shutdown", udid, timeout=120)
    for frame, elapsed in frames:
        words = subprocess.check_output([str(ocr), str(frame)], text=True, timeout=90)
        text = "".join(words.split())
        found = [w for w in ("宠物小屋", "收服新伙伴", "探索战斗", "生境委托", "图鉴", "样本伙伴", "切换出战伙伴", "进度已保存") if w in text]
        receipt["samples"].append({"seconds": elapsed, "home_labels": found, "ocr": words})
        save()
        if "加载中" in text:
            shutil.copyfile(frame, OUT / "loading.png")
        if len(found) >= 2:
            receipt["home_visible"] = True
            receipt["first_verified_frame"] = frame.name
            shutil.copyfile(frame, OUT / "screen.png")
            save()
            print("Verified home screen", found, flush=True)
            return
    raise RuntimeError("The recorded Safari display did not show the game's home screen")

if __name__ == "__main__":
    main()

