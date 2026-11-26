#!/usr/bin/env bash
# Every tr("...") string in the plugins must have a Portuguese entry in plugins/orbital.ui/I18n.js,
# and every entry must be used (so the dictionary never drifts from the interface).
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import glob, re, sys
dic = open("plugins/orbital.ui/I18n.js", encoding="utf-8").read()
keys = set(re.findall(r'"((?:[^"\\]|\\.)*)"\s*:', dic))
norm = lambda s: s.encode().decode("unicode_escape").encode("latin-1", "backslashreplace").decode("unicode_escape") if "\\u" in s else s
used = set()
for f in glob.glob("plugins/orbital.*/*.qml"):
    for m in re.findall(r'\btr\("((?:[^"\\]|\\.)*)"\)', open(f, encoding="utf-8").read()):
        used.add(m.replace("\\u203A", "›").replace("\\u2039", "‹").replace("\\u2026", "…"))
missing = sorted(used - keys); unused = sorted(keys - used)
for m in missing: print("FAIL - no Portuguese entry for:", m)
for u in unused: print("FAIL - unused dictionary entry:", u)
if missing or unused: sys.exit(1)
print(f"ok   - {len(used)} interface strings, all translated, none unused")

# Doctor: its dictionary is shared with DoctorModel.js (strings built at run time), so the strict
# "none unused" rule does not apply to all of it. What is checked: every literal string the Doctor
# code asks for has a Portuguese entry, and the entries of the retired compressed-memory wording
# (the bare "Compressed" label and the percentage-style row) are gone.
doc = open("plugins/orbital.doctor/I18n.js", encoding="utf-8").read()
doc_keys = {k.replace("\\u2026", "…") for k in re.findall(r'^\s*"((?:[^"\\]|\\.)*)"\s*:', doc, re.M)}
doc_used = set()
for f in glob.glob("plugins/orbital.doctor/*.qml") + ["plugins/orbital.doctor/DoctorModel.js"]:
    text = open(f, encoding="utf-8").read()
    for m in re.findall(r'\b(?:tr|I18n\.t)\(\s*"((?:[^"\\]|\\.)*)"', text):
        doc_used.add(m.replace("\\u2026", "…"))
doc_missing = sorted(doc_used - doc_keys)
for m in doc_missing: print("FAIL - Doctor: no Portuguese entry for:", m)
stale = [k for k in ("Compressed", "%s of RAM · holds %s of data") if k in doc_keys]
for k in stale: print("FAIL - Doctor: stale dictionary entry:", k)
if doc_missing or stale: sys.exit(1)
print(f"ok   - Doctor: {len(doc_used)} literal strings translated, retired compressed-memory wording gone")
PY
