#!/bin/sh
# Validate real output from the same EPUB exporter used by normal downloads.
set -eu
dir="${1:-build/epub-samples}"
version=5.4.0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$dir/reports"
# Version-pinned official W3C distribution, normal TLS verification.
curl --fail --show-error --silent --location --retry 2 --max-time 120 \
  --proto '=https' --proto-redir '=https' \
  "https://github.com/w3c/epubcheck/releases/download/v$version/epubcheck-$version.zip" \
  -o "$work/epubcheck.zip"
sha256sum "$work/epubcheck.zip" | tee "$dir/reports/epubcheck-distribution.sha256"
unzip -q "$work/epubcheck.zip" -d "$work"
jar="$work/epubcheck-$version/epubcheck.jar"
test -f "$jar"
java -jar "$jar" --version
status=0
for mode in bubble topRight bottomRight number text customImage qimao fanqie qimao-supplement fanqie-supplement; do
  sample="$dir/sample-$mode.epub"
  test -f "$sample"
  echo "Checking $sample"
  python3 tool/check_epub.py "$sample" || status=1
  if ! java -jar "$jar" "$sample" --failonwarnings --json "$dir/reports/$mode.json"; then
    cat "$dir/reports/$mode.json" || true
    status=1
  fi
done
if [ "${RC18_REQUIRE_INCREMENTAL:-0}" = 1 ]; then
  sample="$dir/sample-rc18-incremental.epub"
  test -f "$sample"
  python3 tool/check_epub.py "$sample" || status=1
  if ! java -jar "$jar" "$sample" --failonwarnings --json "$dir/reports/rc18-incremental.json"; then
    cat "$dir/reports/rc18-incremental.json" || true
    status=1
  fi
fi
if [ "${MAOFAN_REQUIRE_RESUME:-0}" = 1 ]; then
  sample="$dir/sample-resume-121.epub"
  test -f "$sample"
  python3 tool/check_epub.py "$sample" || status=1
  if ! java -jar "$jar" "$sample" --failonwarnings --json "$dir/reports/resume-121.json"; then
    cat "$dir/reports/resume-121.json" || true
    status=1
  fi
fi
exit "$status"
