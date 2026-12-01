#!/bin/sh
# SSLA v1.0 or later; non-commercial. Added 2026-12-01.
# Package a freshly built device .app as an unsigned candidate, not a signed release.
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
[ "$(uname -s)" = Darwin ] || { echo 'Requires macOS' >&2; exit 1; }
APP="$ROOT/build/ios/iphoneos/Runner.app"
OUT="$ROOT/dist/ios-candidate"
[ -d "$APP" ] && [ -f "$APP/Info.plist" ] || { echo 'Missing device Runner.app' >&2; exit 1; }
[ ! -e "$OUT" ] || { echo 'Candidate output already exists; move it aside first' >&2; exit 1; }
mkdir -p "$ROOT/dist"
WORK=$(mktemp -d "$ROOT/dist/.ios-candidate.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$WORK/Payload" "$WORK/output"
ditto "$APP" "$WORK/Payload/Runner.app"
IPA="$WORK/output/qimao-ios-unsigned.ipa"
(cd "$WORK" && zip -qry "$IPA" Payload)
python3 - "$IPA" "$(git rev-parse HEAD)" <<'PY'
import hashlib
import json
import pathlib
import plistlib
import sys
import zipfile

ipa = pathlib.Path(sys.argv[1])
commit = sys.argv[2]
root = "Payload/Runner.app/"
with zipfile.ZipFile(ipa) as archive:
    bad = archive.testzip()
    if bad:
        raise SystemExit(f"ZIP integrity check failed: {bad}")
    names = archive.namelist()
    if len(names) != len(set(names)):
        raise SystemExit("Duplicate ZIP entries")
    if any(not n.startswith("Payload/") or ".." in pathlib.PurePosixPath(n).parts for n in names):
        raise SystemExit("Invalid package entry")
    info = plistlib.loads(archive.read(root + "Info.plist"))
    executable = info.get("CFBundleExecutable")
    if not isinstance(executable, str) or not executable or "/" in executable or executable in (".", ".."):
        raise SystemExit("Invalid bundle executable")
    if not archive.getinfo(root + executable).file_size:
        raise SystemExit("Empty bundle executable")
    if "iPhoneOS" not in info.get("CFBundleSupportedPlatforms", []):
        raise SystemExit("Not an iPhoneOS device bundle")
    for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
        if not info.get(key):
            raise SystemExit(f"Missing bundle metadata: {key}")

digest = hashlib.sha256()
with ipa.open("rb") as stream:
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(chunk)
sha = digest.hexdigest()
manifest = {
    "file": ipa.name,
    "sha256": sha,
    "bytes": ipa.stat().st_size,
    "commit": commit,
    "bundle_id": info["CFBundleIdentifier"],
    "version": info["CFBundleShortVersionString"],
    "build": info["CFBundleVersion"],
    "platform": "iPhoneOS",
    "signing_verified": False,
    "install_verified": False,
    "status": "unsigned-candidate",
}
(ipa.parent / "SHA256SUMS").write_text(f"{sha}  {ipa.name}\n", encoding="utf-8")
(ipa.parent / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps(manifest, indent=2))
PY
mv "$WORK/output" "$OUT"
printf '%s\n' 'Unsigned candidate packaged and ZIP integrity checked; signing and device installation are not verified.'
