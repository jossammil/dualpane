"""Reads the version details an IPA was built with, so published files always match it."""
import plistlib
import re
import zipfile


def read_info(ipa_path):
    with zipfile.ZipFile(ipa_path) as ipa:
        name = next(n for n in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        info = plistlib.loads(ipa.read(name))
    return {
        "bundle_id": info["CFBundleIdentifier"],
        "version": info["CFBundleShortVersionString"],
        "build": int(info["CFBundleVersion"]),
        "commit": info["DualPaneCommit"],
        "channel": info["DualPaneChannel"],
        "minimum_os": info["MinimumOSVersion"],
        "privacy": {key: text for key, text in info.items() if key.endswith("UsageDescription")},
    }
