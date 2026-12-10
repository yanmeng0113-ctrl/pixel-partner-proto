"""Check that the published game draws the home screen in iPhone Simulator Safari."""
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

def run(*args, timeout=90):
    return subprocess.check_output(args, text=True, timeout=timeout).strip()

def sim(*args, timeout=90):
    return run("xcrun", "simctl", *args, timeout=timeout)

def main():
    runtimes = json.loads(sim("list", "devices", "available", "--json"))["devices"]
    iphones = [(runtime, phone) for runtime, devices in runtimes.items()
               for phone in devices if ".iOS-" in runtime and phone["name"].startswith("iPhone")]
    runtime, phone = max(iphones, key=lambda item: tuple(int(n) for n in item[0].split("iOS-")[1].split("-")))
    udid = phone["udid"]
    with urlopen(URL + "build-info.json", timeout=20) as response:
        release = json.load(response)["source_sha"]
    receipt = {"runtime": runtime, "device": phone["name"], "source_sha": release, "url": URL, "samples": []}
    if phone["state"] != "Booted":
        sim("boot", udid)
    sim("bootstatus", udid, "-b", timeout=240)
    ocr = OUT / "read-screen"
    subprocess.run(["xcrun", "swiftc", str(Path(__file__).with_name("ios_read_screen.swift")), "-o", str(ocr)], check=True)
    start = time.monotonic()
    sim("openurl", udid, URL)
    evidence = OUT / "screen.png"
    try:
        reopened = False
        for attempt in range(12):
            time.sleep(7)
            sim("io", udid, "screenshot", str(evidence))
            words = run(str(ocr), str(evidence))
            text = "".join(words.split())
            found = [w for w in ("宠物小屋", "收服新伙伴", "探索战斗", "生境委托", "图鉴", "样本伙伴", "切换出战伙伴", "进度已保存") if w in text]
            receipt["samples"].append({"seconds": round(time.monotonic()-start, 1), "home_labels": found, "ocr": words})
            print(receipt["samples"][-1], flush=True)
            if "加载中" in text:
                shutil.copyfile(evidence, OUT / "loading.png")
            if len(found) >= 2:
                receipt["home_visible"] = True
                return
            if not reopened and attempt >= 1 and "Maps" in words and "Settings" in words:
                reopened = True
                receipt["reopened_from_springboard"] = True
                sim("openurl", udid, URL)
        raise RuntimeError("Home screen could not be verified from the simulator display")
    finally:
        (OUT / "ios.json").write_text(json.dumps(receipt, ensure_ascii=False, indent=2))
        if not receipt.get("home_visible"):
            with (OUT / "simulator.log").open("w") as log:
                subprocess.run(["xcrun", "simctl", "spawn", udid, "log", "show", "--last", "6m",
                                "--style", "compact", "--predicate",
                                '(eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "termination") AND (eventMessage CONTAINS[c] "Safari" OR eventMessage CONTAINS[c] "WebContent")'],
                               stdout=log, stderr=subprocess.STDOUT, timeout=40)
        # The artifact contains the receipt and screenshot, not the compiled helper.
        ocr.unlink(missing_ok=True)

if __name__ == "__main__":
    main()

