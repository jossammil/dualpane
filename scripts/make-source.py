#!/usr/bin/env python3
"""Writes an AltStore / SideStore source (apps.json) for a DualPane release."""
import argparse
import datetime
import json
import os

from ipa_info import read_info

parser = argparse.ArgumentParser()
parser.add_argument("--repo", required=True, help="owner/name on GitHub")
parser.add_argument("--ipa", required=True)
parser.add_argument("--ipa-url", required=True)
parser.add_argument("--out", required=True)
args = parser.parse_args()

ipa = read_info(args.ipa)
owner = args.repo.split("/")[0]
icon = (
    f"https://raw.githubusercontent.com/{args.repo}/main/"
    "DualPane/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
)

source = {
    "name": "DualPane",
    "identifier": f"{ipa['bundle_id']}.source",
    "subtitle": "PDFs, websites and notes side by side.",
    "website": f"https://github.com/{args.repo}",
    "iconURL": icon,
    "apps": [
        {
            "name": "DualPane",
            "bundleIdentifier": ipa["bundle_id"],
            "developerName": owner,
            "subtitle": "PDFs, websites and notes side by side.",
            "localizedDescription": (
                "DualPane shows any two PDFs, websites or notes on one screen. Notes can be Markdown "
                "files in your Obsidian vault. Everything stays on the device."
            ),
            "iconURL": icon,
            "tintColor": "1E88E5",
            "category": "utilities",
            # AltStore won't install an app that asks for more than its source lists.
            "appPermissions": {"entitlements": [], "privacy": ipa["privacy"]},
            "versions": [
                {
                    "version": ipa["version"],
                    "buildVersion": str(ipa["build"]),
                    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "downloadURL": args.ipa_url,
                    "size": os.path.getsize(args.ipa),
                    "minOSVersion": ipa["minimum_os"],
                }
            ],
        }
    ],
    "news": [],
}

with open(args.out, "w") as f:
    json.dump(source, f, indent=2)
print(f"wrote {args.out}")
