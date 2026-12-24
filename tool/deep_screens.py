"""Disposable iOS 26 simulator. Exercise each group in a fresh process."""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import time


def sim(*args, suite='', timeout=180):
    return subprocess.check_output(
        ['xcrun', 'simctl', *args], text=True, timeout=timeout,
        env={**os.environ, 'SIMCTL_CHILD_MAOFAN_SUITE': suite}).strip()


def run(kind):
    assert kind in ('iPhone', 'iPad')
    app = Path('build/ios/iphonesimulator/Runner.app')
    bundle = plistlib.loads((app / 'Info.plist').read_bytes())['CFBundleIdentifier']
    out = Path('build/simulator-evidence')
    out.mkdir(exist_ok=True)
    devices = json.loads(sim('list', 'devices', 'available', '-j'))['devices']
    choices = [(rt, d) for rt, ds in devices.items() if 'iOS-26-' in rt
               for d in ds if d['name'].startswith(kind)]
    runtime = max(rt for rt, _ in choices)
    preferred = 'iPhone 16' if kind == 'iPhone' else 'iPad mini (A17 Pro)'
    device = max((d for rt, d in choices if rt == runtime), key=lambda x: x['name'] == preferred)
    uid = device['udid']
    print(runtime, device['name'], flush=True)
    if device['state'] == 'Shutdown':
        sim('boot', uid)
    try:
        for step in [('install', uid, str(app)), ('ui', uid, 'appearance',
                     'dark' if kind == 'iPad' else 'light')]:
            for attempt in range(4):
                try:
                    sim(*step, timeout=300)
                    break
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    if attempt == 3:
                        raise
                    time.sleep(12)
        docs = Path(sim('get_app_container', uid, bundle, 'data')) / 'Documents'
        groups = {
            'tools': ['tasks', 'accounts', 'theme', 'library', 'export'],
            'design': ['title', 'title-layout', 'marker', 'layout', 'content'],
            'details': ['qimao-detail', 'catalog', 'fanqie-detail'],
            'browse': ['qimao', 'fanqie', 'book-settings', 'settings', 'reviews'],
        }
        failures = []
        for suite, expected in groups.items():
            try:
                for name in ['ready', 'next', 'failed', 'done']:
                    (docs / name).unlink(missing_ok=True)
                print('Launching', suite, flush=True)
                sim('launch', '--terminate-running-process', uid, bundle,
                    suite=suite, timeout=360)
                for page in [*expected, 'done']:
                    deadline = time.monotonic() + 150
                    signal = docs / ('done' if page == 'done' else 'ready')
                    while not signal.exists():
                        if (docs / 'failed').exists():
                            raise RuntimeError((docs / 'failed').read_text()[:450])
                        if time.monotonic() > deadline:
                            raise RuntimeError('Timeout waiting for ' + page)
                        time.sleep(.3)
                    if (docs / 'failed').exists():
                        raise RuntimeError((docs / 'failed').read_text()[:450])
                    if page != 'done':
                        assert signal.read_text() == page, signal.read_text()
                        snap = out / f'{kind}-{page}.png'
                        sim('io', uid, 'screenshot', str(snap))
                        print('Captured', page, snap.stat().st_size, flush=True)
                        signal.unlink()
            except Exception as error:
                print('Failure', suite, str(error)[:600], flush=True)
                failures.append(suite)
            finally:
                try:
                    sim('terminate', uid, bundle, timeout=60)
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    pass
        assert not failures, failures
        assert len(list(out.glob(f'{kind}-*.png'))) == 18
    finally:
        sim('shutdown', uid)


if __name__ == '__main__':
    run(sys.argv[1])
