#!/bin/sh
# SSLA v1.0 or later; non-commercial. Added 2026-11-24.
# Run on macOS, not the iOS Scripting managed shell.
set -eu

fail() { printf '%s\n' "ERROR: $*" >&2; exit 1; }
usage() {
  printf '%s\n' 'Usage: sh tool/build_ios.sh [--export-options /absolute/path/ExportOptions.plist]'
}
EXPORT_OPTIONS=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    --export-options)
      [ "$#" -ge 2 ] || fail '--export-options requires a path'
      [ -z "$EXPORT_OPTIONS" ] || fail 'Duplicate --export-options'
      EXPORT_OPTIONS=$2
      [ -n "$EXPORT_OPTIONS" ] || fail 'Empty ExportOptions path'
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "Unknown argument: $1" ;;
  esac
done

# Resolve input relative to caller before changing to the project root.
if [ -n "$EXPORT_OPTIONS" ]; then
  case "$EXPORT_OPTIONS" in
    /*) ;;
    *) EXPORT_OPTIONS="$PWD/$EXPORT_OPTIONS" ;;
  esac
  [ -f "$EXPORT_OPTIONS" ] && [ -r "$EXPORT_OPTIONS" ] || fail 'ExportOptions must be a readable file'
fi
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
[ "$(uname -s)" = Darwin ] || fail 'Requires macOS with full Xcode; iOS/Linux are not build hosts'
[ -d /Applications ] && [ -d /System/Library ] || fail 'A macOS host is required'
for cmd in flutter xcodebuild xcrun; do
  command -v "$cmd" >/dev/null 2>&1 || fail "Missing tool: $cmd"
done
[ -f pubspec.yaml ] || fail 'Missing pubspec.yaml'
[ -f ios/Runner.xcodeproj/project.pbxproj ] || fail 'Missing iOS Xcode project'
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-path
flutter --version
flutter doctor -v
if [ -n "$EXPORT_OPTIONS" ]; then
  command -v plutil >/dev/null 2>&1 || fail 'Missing plutil'
  plutil -lint "$EXPORT_OPTIONS"
fi

# Resolve packages without intentionally upgrading. Review any lockfile changes.
flutter pub get
# These gates are mandatory: a failing analyzer/test prevents all builds.
flutter analyze
flutter test
flutter build ios --release --no-codesign
[ -d build/ios/iphoneos/Runner.app ] || fail 'Build returned without expected Runner.app'
printf '%s\n' 'Unsigned Runner.app built. This is NOT a signed/installable IPA.'

if [ -n "$EXPORT_OPTIONS" ]; then
  # Refuse stale artifacts instead of deleting user output or reporting an old IPA.
  [ ! -e build/ios/ipa ] || fail 'build/ios/ipa already exists; move it aside before retrying'
  [ ! -e build/ios/archive ] || fail 'build/ios/archive already exists; move it aside before retrying'
  # Intentionally do NOT use --no-codesign here. User supplies signing setup.
  flutter build ipa --release --export-options-plist="$EXPORT_OPTIONS"
  IPA_FOUND=0
  for ipa in build/ios/ipa/*.ipa; do
    if [ -f "$ipa" ] && [ -s "$ipa" ]; then
      printf 'IPA export produced: %s\n' "$ipa"
      IPA_FOUND=1
    fi
  done
  [ "$IPA_FOUND" -eq 1 ] || fail 'No non-empty IPA found after export'
  printf '%s\n' 'IPA file existence checked only; validate signing and install on an authorized device separately.'
else
  printf '%s\n' 'IPA export skipped: no --export-options provided. No IPA completion claimed.'
fi
