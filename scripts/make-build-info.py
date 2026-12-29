#!/usr/bin/env python3
"""Writes build.json: what the app's update check reads to learn about the newest build.

Lists recent commits so the app can show what changed since the build it's running.
"""
import argparse
import datetime
import json
import subprocess

from ipa_info import read_info

parser = argparse.ArgumentParser()
parser.add_argument("--ipa", required=True)
parser.add_argument("--ipa-url", required=True)
parser.add_argument("--out", required=True)
args = parser.parse_args()

ipa = read_info(args.ipa)
log = subprocess.run(
    ["git", "log", "-n", "30", "--format=%H%x1f%cI%x1f%s", ipa["commit"]],
    check=True, capture_output=True, text=True,
).stdout
changes = []
for line in log.splitlines():
    sha, date, subject = line.split("\x1f", 2)
    changes.append({"commit": sha, "date": date, "summary": subject})

info = {
    "channel": ipa["channel"],
    "version": ipa["version"],
    "build": ipa["build"],
    "commit": ipa["commit"],
    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "ipaURL": args.ipa_url,
    "changes": changes,
}
with open(args.out, "w") as f:
    json.dump(info, f, indent=2)
print(f"wrote {args.out}: {ipa['channel']} {ipa['version']} build {ipa['build']}")
