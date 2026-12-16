"""Check the system integration payload of a macOS or iOS app before installation."""
import json
import pathlib
import plistlib
import subprocess
import sys


COMMANDS = {"ChooseWeatherIntent", "HideWeatherIntent", "ShowWeatherIntent", "ResumeAutomaticWeatherIntent"}


def inspect_bundle(path, *, watch=False):
    mac = (path / "Contents").is_dir()
    contents = path / "Contents" if mac else path
    resources = contents / "Resources" if mac else contents
    executable_dir = contents / "MacOS" if mac else contents
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    required = [resources / "PrivacyInfo.xcprivacy"]
    if not watch:
        required.append(resources / "Metadata.appintents/extract.actionsdata")
    if info["CFBundlePackageType"] == "APPL":
        required.append(resources / ("AppIcon.icns" if mac else "Assets.car"))
    for file in required:
        if not file.is_file() or file.stat().st_size == 0:
            raise SystemExit(f"Missing or empty app resource: {file}")
    if not watch:
        metadata = json.loads((resources / "Metadata.appintents/extract.actionsdata").read_bytes())
        missing = COMMANDS.difference(metadata.get("actions", {}))
        if missing:
            raise SystemExit(f"Missing intents in {path.name}: {sorted(missing)}")
        if info["CFBundlePackageType"] == "APPL":
            shortcuts = {item["actionIdentifier"] for item in metadata.get("autoShortcuts", [])}
            if not COMMANDS.issubset(shortcuts):
                raise SystemExit(f"Missing App Shortcuts: {sorted(COMMANDS - shortcuts)}")
        elif mac and "ChooseWeatherConfiguration" not in metadata["actions"]:
            raise SystemExit("The Mac effect control must support configuration.")
    executable = executable_dir / info["CFBundleExecutable"]
    archs = subprocess.check_output(["/usr/bin/lipo", "-archs", executable], text=True).split()
    return info, set(archs)


def verify(app):
    mac = (app / "Contents").is_dir()
    host, host_archs = inspect_bundle(app)
    widget, widget_archs = inspect_bundle((app / "Contents" if mac else app) / "PlugIns/WeatherWidgets.appex")
    if host.get("NSSupportsLiveActivities") is not True:
        raise SystemExit("The app must enable Live Activities.")
    if widget.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension":
        raise SystemExit("The extension must use the WidgetKit extension point.")
    if widget["CFBundleIdentifier"] != host["CFBundleIdentifier"] + ".WeatherWidgets":
        raise SystemExit("Unexpected WeatherWidgets bundle ID.")
    embedded = [widget]
    if not mac:
        watch, _ = inspect_bundle(app / "Watch/WatchWeather.app", watch=True)
        if not watch.get("WKApplication") or watch.get("WKCompanionAppBundleIdentifier") != host["CFBundleIdentifier"]:
            raise SystemExit("The embedded watchOS app must be paired with the iOS host.")
        if set(host.get("UIDeviceFamily", [])) != {1, 2} or watch.get("UIDeviceFamily") != [4]:
            raise SystemExit("Expected support for iPhone, iPad, and Apple Watch.")
        embedded.append(watch)
    for info in embedded:
        for key in ("CFBundleVersion", "CFBundleShortVersionString"):
            if not host.get(key) or host[key] != info.get(key):
                raise SystemExit(f"{info['CFBundleIdentifier']} and host must agree on {key}.")
    if not host_archs or host_archs != widget_archs:
        raise SystemExit(f"Architecture mismatch: host {host_archs}, extension {widget_archs}")
    print(f"WeatherWidgets and host App Intents verified ({', '.join(sorted(host_archs))}).")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: verify_widgets.py APP_PATH")
    verify(pathlib.Path(sys.argv[1]))
