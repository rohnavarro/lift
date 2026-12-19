"""Fails when an app string has no Portuguese translation, or a translation is no longer used."""

import json
import re
import sys
from pathlib import Path

root = Path(__file__).parent.parent
# Literals that look like sentences but are never shown.
IGNORED = {"Watch", "Lift", "Content"}


def placeholders(text):
    return re.sub(r"%(lld|@)", "%", text)


used = set()
for folder in ("Shared", "iOS", "Watch"):
    for file in (root / folder).glob("*.swift"):
        source = re.sub(r"^\s*//.*$|Text\(verbatim: .*?\)", "", file.read_text(), flags=re.M)
        for literal in re.findall(r'"((?:[^"\\\n]|\\\((?:[^()\n]|\((?:[^()\n]|\([^()\n]*\))*\))*\)|\\.)+)"', source):
            text = re.sub(r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)", "%", literal)
            if re.match(r"[A-Z]|iPhone |% ", text) and text not in IGNORED:
                used.add(text)

catalog = json.loads((root / "Shared/Localizable.xcstrings").read_text())["strings"]
translated = {placeholders(key) for key, value in catalog.items() if "pt-BR" in value.get("localizations", {})}
for text in sorted(used - translated):
    print("missing translation:", text)
for text in sorted(translated - used):
    print("unused:", text)
sys.exit(used != translated)
