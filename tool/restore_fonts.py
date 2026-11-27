#!/usr/bin/env python3
"""Restore original unmodified upstream fonts from lossless transport parts."""
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parent.parent
for item in json.loads((root / 'assets/font-parts/manifest.json').read_text()):
    output = root / item['path']
    data = b''.join((root / name).read_bytes() for name in item['parts'])
    if hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Font checksum mismatch: ' + item['path'])
    output.parent.mkdir(parents=True, exist_ok=True)
    staging = output.with_suffix('.ttf.tmp')
    staging.write_bytes(data)
    staging.replace(output)
    print('Restored and verified:', item['path'])
