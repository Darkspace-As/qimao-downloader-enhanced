"""Drive only the isolated simulator entry point on a disposable CI runner."""
import hashlib
import json
import pathlib
import plistlib
import subprocess
import sys
import time


def sim(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=240).strip()


def capture(kind, mode, warmup=False):
    devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
    candidates = [(runtime, d) for runtime, entries in devices.items() if "iOS-26-" in runtime
                  for d in entries if d["name"].startswith(kind)]
    if not candidates:
        raise RuntimeError(f"No iOS 26 runtime for {kind}")
    runtime = max(rt for rt, _ in candidates)
    preferred = "iPhone 16" if kind == "iPhone" else "iPad (A16)"
    choices = [d for rt, d in candidates if rt == runtime]
    device = next((d for d in choices if d["name"] == preferred), choices[0])
    uid = device["udid"]
    print(runtime, device["name"], mode, flush=True)
    if device["state"] == "Shutdown":
        sim("boot", uid)
    if warmup:
        return
    try:
        app = pathlib.Path("build/ios/iphonesimulator/Runner.app")
        bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
        out = pathlib.Path("build/simulator-evidence")
        out.mkdir(exist_ok=True)
        # A booted runtime may still be migrating system data. Use actual
        # app installation/launch readiness and require every frame below.
        for step in (("install", uid, str(app)), ("ui", uid, "appearance", mode), ("launch", uid, bundle)):
            deadline = time.monotonic() + 540
            while True:
                try:
                    print("Starting", step[0], flush=True)
                    sim(*step)
                    break
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(10)
        docs = pathlib.Path(sim("get_app_container", uid, bundle, "data")) / "Documents"
        ready = docs / "ready"
        captured = set()
        frames = set()
        for _ in range(2400):
            if (docs / "failed").exists():
                raise RuntimeError((docs / "failed").read_text()[:2000])
            if (docs / "done").exists():
                break
            if ready.exists() and ready.stat().st_size:
                page = ready.read_text()
                if page not in {"qimao", "fanqie", "book-settings", "settings", "qimao-detail",
                                "fanqie-detail", "reviews", "tasks", "accounts", "theme", "library",
                                "export", "content", "title", "catalog", "title-layout",
                                "layout", "marker"} or page in captured:
                    raise RuntimeError("Unexpected view")
                print("Capturing", kind, page, flush=True)
                path = out / f"{kind}-{page}.png"
                for attempt in range(3):
                    sim("io", uid, "screenshot", str(path))
                    key = hashlib.sha256(path.read_bytes()).digest()
                    if key not in frames:
                        frames.add(key)
                        break
                    time.sleep(2)
                else:
                    raise RuntimeError(f"Repeated screenshot for {page}")
                captured.add(page)
                ready.unlink()
            time.sleep(.25)
        if len(captured) != 18 or not (docs / "done").exists():
            raise RuntimeError(f"Incomplete capture: {sorted(captured)}")
        print("Captured", len(captured), "screens", flush=True)
    finally:
        sim("shutdown", uid)


if __name__ == "__main__":
    arg = sys.argv[1]
    if arg == "--boot":
        name = sys.argv[2] if len(sys.argv) > 2 else "iPhone"
        if name not in {"iPhone", "iPad"}:
            raise ValueError(name)
        capture(name, "light" if name == "iPhone" else "dark", warmup=True)
    elif arg in {"iPhone", "iPad"}:
        capture(arg, "light" if arg == "iPhone" else "dark")
    else:
        raise ValueError(arg)
