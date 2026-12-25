"""Fails when an app string has no Portuguese translation, or a translation is no longer used."""

import json
import re
import sys
from pathlib import Path

root = Path(__file__).parent.parent
# Literals that look like sentences but are never shown.
IGNORED = {"Watch", "Mistakes", "Supino reto (barra)", "Demo", "% × %", "H", "Lift", "Content", "Time", "Movement", "CFBundleShortVersionString", "CFBundleVersion", "PUT", "Lateral raise", "% · %",
           # Kilo is the name; the rest are units, HTTP and error text no one reads in the app.
           "Kilo", "% g", "% kcal", "% %", "% % · %", "% × % · %", "POST", "Content-Type", "User-Agent", "Lift/1.0 (iOS)", "X-Lift-Signature", "X-Lift-Signed-At", "HTTP %", "Unreadable answer", "ANTHROPIC_API_KEY is not set"}


def placeholders(text):
    return re.sub(r"%(lld|@)", "%", text)


used = set()
for folder in ("Shared", "iOS", "Watch", "Wake", "Extensions/WakeMonitor", "Extensions/WakeShield", "Widgets"):
    for file in (root / folder).glob("*.swift"):
        source = re.sub(r"^\s*//.*$|Text\(verbatim: .*?\)", "", file.read_text(), flags=re.M)
        for literal in re.findall(r'"((?:[^"\\\n]|\\\((?:[^()\n]|\((?:[^()\n]|\([^()\n]*\))*\))*\)|\\.)+)"', source):
            text = re.sub(r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)", "%", literal).replace("\\n", "\n").replace('\\"', '"')
            if re.match(r"[A-Z]|iPhone |kcal |last time |reps(, |$)|of %|% ", text) and text not in IGNORED:
                used.add(text)

catalog = json.loads((root / "Shared/Localizable.xcstrings").read_text())["strings"]
translated = {placeholders(key) for key, value in catalog.items() if "pt-BR" in value.get("localizations", {})}
for text in sorted(used - translated):
    print("missing translation:", text)
for text in sorted(translated - used):
    print("unused:", text)
# App Store Connect rejects a permission text that is missing in any language, English included.
permissions = json.loads((root / "Shared/InfoPlist.xcstrings").read_text())["strings"]
incomplete = [key for key, value in permissions.items() if not {"en", "pt-BR"} <= value["localizations"].keys()]
for key in incomplete:
    print("missing permission text:", key)
sys.exit(used != translated or bool(incomplete))
