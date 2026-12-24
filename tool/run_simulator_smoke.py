"""Drive only the isolated simulator entry point on a disposable CI runner."""
import json
import pathlib
import plistlib
import subprocess
import time

app = pathlib.Path("build/ios/iphonesimulator/Runner.app")
bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
out = pathlib.Path("build/simulator-evidence")
out.mkdir(exist_ok=True)


def sim(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=240).strip()


devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
for kind, mode in (("iPhone", "light"), ("iPad", "dark")):
    candidates = [(runtime, d) for runtime, entries in devices.items() if "iOS-26-" in runtime
                  for d in entries if d["name"].startswith(kind)]
    if not candidates:
        raise RuntimeError(f"No iOS 26 runtime for {kind}")
    runtime, device = sorted(candidates, key=lambda pair: pair[0])[-1]
    uid = device["udid"]
    print(runtime, device["name"], mode, flush=True)
    if device["state"] == "Shutdown":
        sim("boot", uid)
    try:
        sim("bootstatus", uid, "-b")
        sim("ui", uid, "appearance", mode)
        sim("install", uid, str(app))
        sim("launch", uid, bundle)
        docs = pathlib.Path(sim("get_app_container", uid, bundle, "data")) / "Documents"
        ready = docs / "ready"
        captured = set()
        for _ in range(420):
            if (docs / "failed").exists():
                raise RuntimeError((docs / "failed").read_text()[:2000])
            if (docs / "done").exists():
                break
            if ready.exists() and ready.stat().st_size:
                page = ready.read_text()
                if page not in {"qimao", "fanqie", "book-settings", "settings", "qimao-detail",
                                "fanqie-detail", "reviews", "tasks", "accounts", "theme", "library",
                                "export", "content"}:
                    raise RuntimeError("Unexpected view")
                sim("io", uid, "screenshot", str(out / f"{kind}-{page}.png"))
                captured.add(page)
                ready.unlink()
            time.sleep(.25)
        if len(captured) != 13 or not (docs / "done").exists():
            raise RuntimeError(f"Incomplete capture: {sorted(captured)}")
        print("Captured", len(captured), "screens", flush=True)
    finally:
        sim("shutdown", uid)
