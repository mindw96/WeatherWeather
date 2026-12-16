#!/usr/bin/env python3
"""Check the shipped app, its controls and optional Swift localization extraction."""
import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def resource(bundle, language, name):
    file = bundle / "Resources" / (language + ".lproj") / (name + ".strings")
    # Xcode may emit either a binary plist or an OpenStep strings file.
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(file)]))


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("--extracted", type=Path, help="Intermediates directory for this build")
args = parser.parse_args()
host = args.app / "Contents"
widget = host / "PlugIns/WeatherWidgets.appex/Contents"
for bundle in (host, widget):
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    require(info["CFBundleDevelopmentRegion"] == "en", f"Unexpected fallback in {bundle}")

tables = {}
tokens = re.compile(r"%(@|lld|d|%)|\$\{([^}]+)\}")
for name in ("Localizable", "InfoPlist", "LiveWeather", "AppShortcuts"):
    en, ko = (resource(host, lang, name) for lang in ("en", "ko"))
    require(en and en.keys() == ko.keys(), f"{name} key mismatch: {en.keys() ^ ko.keys()}")
    tables[name] = en
    for key in en:
        require(en[key].strip() and ko[key].strip(), f"Empty translation for {key}")
        require(not re.search("[가-힣]", en[key]), f"Korean in English table: {key}")
        require(tokens.findall(en[key]) == tokens.findall(ko[key]), f"Placeholder mismatch: {key}")
        if name == "AppShortcuts":
            require("${applicationName}" in en[key], f"Missing app name in {key}")
    if name in ("InfoPlist", "Localizable"):
        for lang, entries in (("en", en), ("ko", ko)):
            require(resource(widget, lang, name) == entries, f"Widget {lang}/{name} differs")
    if name == "InfoPlist":
        for field in ("CFBundleName", "CFBundleDisplayName"):
            require(en[field] == "Window Weather" and ko[field] == "쌓임쌓임", field)
    print(f"{name}: {len(en)} pairs")

if args.extracted:
    seen = set()
    for file in args.extracted.rglob("*.stringsdata"):
        for name, entries in json.loads(file.read_text()).get("tables", {}).items():
            for entry in entries:
                key = entry["key"]
                require(key in tables.get(name, {}), f"{file.name}: missing {name}/{key}")
                seen.add((name, key))
    require({"Localizable", "LiveWeather", "AppShortcuts"} <= {name for name, _ in seen},
            "Missing Swift extraction data. Build with SWIFT_EMIT_LOC_STRINGS=YES.")
    print(f"{len(seen)} extracted keys verified")
