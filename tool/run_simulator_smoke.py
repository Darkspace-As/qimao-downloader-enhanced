"""Drive only the isolated simulator entry point on a disposable CI runner."""
import json
import pathlib
import plistlib
import subprocess
import sys
import time


def sim(*args, timeout=90):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


SHEETS = {"review-report": "reviews", "coverage-report": "tasks",
          "library-form": "library", "metadata-form": "book-settings", "cleanup-confirm": "settings",
          "budget-form": "tasks", "color-form": "theme", "typography-form": "export"}
PAGES = {"qimao", "fanqie", "book-settings", "settings", "qimao-detail",
         "fanqie-detail", "reviews", "tasks", "accounts", "theme", "library",
         "export", "content", "title", "catalog", "title-layout",
         "layout", "marker"} | set(SHEETS)


def capture_frame(uid, path, frames, *, check=None, parent=None):
    # Never publish a stale or partial screenshot, even on failure.
    candidate = path.with_suffix(".pending.png")
    deadline = time.monotonic() + 105

    def pixel_key():
        command = ["build/check-frame", str(candidate)]
        if parent is not None:
            command.append(str(parent))
        return subprocess.check_output(command, timeout=10, text=True).strip()

    try:
        for attempt in range(8 if parent is not None else 3):
            left = deadline - time.monotonic()
            if left < 11:
                break
            try:
                sim("io", uid, "screenshot", str(candidate), timeout=min(24, left - 10))
                key = (check or pixel_key)()
                if key and key not in frames:
                    if check is None:
                        candidate.replace(path)
                    frames.add(key)
                    return
                reason = "duplicate"
            except subprocess.TimeoutExpired:
                reason = "timeout"
            except subprocess.CalledProcessError as error:
                reason = "unchanged sheet" if error.returncode == 2 else "unreadable"
            print("Retrying invalid frame", path.name, attempt + 1, reason, flush=True)
            time.sleep(min(1 + attempt, 4))
    finally:
        if check is None:
            candidate.unlink(missing_ok=True)
    raise RuntimeError(f"Blank, missing or repeated screenshot for {path.name}")


def verify_native_driver(app):
    # Swift strings must be in Runner or its debug dylib, never rely on the
    # Dart method name in App.framework to prove the native side is present.
    binaries = [app / "Runner", app / "Runner.debug.dylib"]
    if not any(f.is_file() and b"keepSimulatorAwake" in f.read_bytes() for f in binaries):
        raise RuntimeError("Simulator native idle timer handler missing")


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
        # A booted device can still be migrating data and launching services.
        sim("bootstatus", uid, "-b", timeout=540)
        app = pathlib.Path("build/ios/iphonesimulator/Runner.app")
        verify_native_driver(app)
        bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
        out = pathlib.Path("build/simulator-evidence")
        out.mkdir(exist_ok=True)
        # A booted runtime may still be migrating system data. Use actual
        # app installation/launch readiness and require every frame below.
        deadline = time.monotonic() + 420
        for step in (("install", uid, str(app)), ("ui", uid, "appearance", mode), ("launch", uid, bundle)):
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
        stage_file = docs / "stage"
        native_file = docs / "native-stage"
        last_native = ""
        stages = set()
        stage = "waiting for Dart entry"
        captured = set()
        frames = set()
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            if stage_file.is_file():
                current = stage_file.read_text().strip()
                if current and stage != current:
                    stage = current
                    print("App stage", stage, flush=True)
                    # Give each cold sheet one bounded presentation window.
                    # Repeated polls do not extend it.
                    if current.startswith("render ") and current[7:] in SHEETS and current not in stages:
                        stages.add(current)
                        deadline = time.monotonic() + 180
            if native_file.is_file():
                milestone = native_file.read_text().strip()
                if milestone and milestone != last_native:
                    last_native = milestone
                    print("UIKit stage", milestone, flush=True)
            if (docs / "failed").exists():
                raise RuntimeError(f"{stage}: " + (docs / "failed").read_text()[:2000])
            if (docs / "done").exists():
                break
            if ready.exists() and ready.stat().st_size:
                page = ready.read_text()
                if page not in PAGES or page in captured:
                    raise RuntimeError("Unexpected view")
                print("Capturing", kind, page, flush=True)
                path = out / f"{kind}-{page}.png"
                parent = SHEETS.get(page)
                if parent is not None and parent not in captured:
                    raise RuntimeError("No validated parent for " + page)
                capture_frame(uid, path, frames, parent=out / f"{kind}-{parent}.png" if parent else None)
                deadline = time.monotonic() + 75
                captured.add(page)
                ready.unlink()
            time.sleep(.25)
        if captured != PAGES or not (docs / "done").exists():
            raise RuntimeError(f"Incomplete capture at {stage}: {sorted(captured)}")
        print("Captured", len(captured), "screens", flush=True)
    finally:
        try:
            sim("shutdown", uid, timeout=25)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            print("Shutdown did not finish on disposable runner", flush=True)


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
