"""Finalize documentation only after the requested RC25 release is verified."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

assets, head, ci, build = sys.argv[1:]
assets = Path(assets)
m = json.loads((assets / "manifest.json").read_text(encoding="utf-8"))
ipa = assets / "qimao-ios-unsigned.ipa"
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
assert m["commit"] == head and m["sha256"] == digest
assert m["bytes"] == ipa.stat().st_size and m["build"] == "202612035"
assert m["status"] == "unsigned-candidate" and not m["install_verified"]
assert not m["signing_verified"]
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None and "Payload/Runner.app/Info.plist" in z.namelist()
assert ci.isdigit() and build.isdigit()
root = Path(__file__).resolve().parent.parent
docs = root / "docs"
repo = "https://github.com/Darkspace-As/qimao-downloader-enhanced"
values = {"@SOURCE@":head, "@CI@":ci, "@BUILD@":build, "@BYTES@":str(m["bytes"]), "@SHA256@":digest}
def render(name):
    value = (root / "tool" / "freeze" / name).read_text(encoding="utf-8")
    for key, replacement in values.items():
        value = value.replace(key, replacement)
    return value
readme = root / "README.md"
(docs / "README_ARCHIVE_RC24.md").write_text(readme.read_text(encoding="utf-8"), encoding="utf-8")
readme.write_text(render("README.md"), encoding="utf-8")
(docs / "PROJECT_FREEZE.md").write_text(render("PROJECT_FREEZE.md"), encoding="utf-8")
for name, addition in [
    ("ROADMAP.md", "# 暂停开发与恢复入口\n\nRC25 已发布并完成附件及正式 CI 核验。当前暂时封存，不安排新的开发。恢复时先读 [PROJECT_FREEZE.md](PROJECT_FREEZE.md)，其中包含未完成事项、真机复测及恢复顺序。以下为历次开发记录。\n\n"),
    ("CHANGELOG.md", "## RC25 · 封存前预发行\n\n- 缓存缺口有界重新核验，新增段评缺口分类，保留书评原停止提示及原文件。\n- 正式 CI、发行及真实附件校验完成；实际来源与签名真机仍未验收。\n- [封存记录](PROJECT_FREEZE.md) · [专项说明](RC25_CACHE_GAPS.md) · [RC25 Release]("+repo+"/releases/tag/v3.0.0-rc.25)\n\n")
]:
    p = docs / name
    p.write_text(addition + p.read_text(encoding="utf-8"), encoding="utf-8")
print("RC25 release assets verified; freeze documentation rendered.")
