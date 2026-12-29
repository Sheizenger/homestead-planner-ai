#!/usr/bin/env python3
"""The version, and what changed in it, kept in one place.

Homestead/Homestead/Changelog.json is written by hand, newest release first.
The version in the Xcode project and CHANGELOG.md are made from it:

    python3 scripts/release.py            write both
    python3 scripts/release.py --check    fail if either is behind
    python3 scripts/release.py --version  print the newest version
    python3 scripts/release.py --notes    print its notes, for the release page

To release: add an entry, run this, commit, and push a tag vX.Y.Z.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Homestead/Homestead/Changelog.json"
PROJECT = ROOT / "Homestead/Homestead.xcodeproj/project.pbxproj"
PAGE = ROOT / "CHANGELOG.md"


def notes(release, language="en"):
    names = {"en": ("Added", "Changed", "Fixed"), "ru": ("Новое", "Изменилось", "Исправлено")}[language]
    out = []
    for key, name in zip(("added", "changed", "fixed"), names):
        if release.get(key):
            out += [f"### {name}", "", *(f"- {item[language]}" for item in release[key]), ""]
    return "\n".join(out)


def page(releases):
    out = ["# Changelog", "", "Made from `Homestead/Homestead/Changelog.json` by `scripts/release.py`; the app", "shows the same under Help. Versions follow [semver](https://semver.org).", ""]
    for release in releases:
        out += [f"## {release['version']} — {release['date']}", "", release["title"]["en"] + ".", "", notes(release)]
    return "\n".join(out).rstrip() + "\n"


def project(text, releases):
    # The build number only has to grow, and there is one more each release.
    text = re.sub(r"MARKETING_VERSION = [^;]+;", f"MARKETING_VERSION = {releases[0]['version']};", text)
    return re.sub(r"CURRENT_PROJECT_VERSION = [^;]+;", f"CURRENT_PROJECT_VERSION = {len(releases)};", text)


def main():
    releases = json.loads(SOURCE.read_text(encoding="utf-8"))["releases"]
    for release in releases:
        if not re.fullmatch(r"\d+\.\d+\.\d+", release["version"]) or not re.fullmatch(r"\d{4}-\d\d-\d\d", release["date"]):
            sys.exit(f"error: {release['version']} of {release['date']} is not a version and a date")
    wanted = {PAGE: page(releases), PROJECT: project(PROJECT.read_text(encoding="utf-8"), releases)}

    if "--version" in sys.argv:
        print(releases[0]["version"])
    elif "--notes" in sys.argv:
        newest = releases[0]
        print(f"{newest['title']['en']}.\n\n{notes(newest)}\n---\n\n{newest['title']['ru']}.\n\n{notes(newest, 'ru')}")
    elif "--check" in sys.argv:
        behind = [str(path.relative_to(ROOT)) for path, text in wanted.items() if not path.exists() or path.read_text(encoding="utf-8") != text]
        if behind:
            sys.exit(f"error: behind the changelog: {', '.join(behind)}. Run python3 scripts/release.py")
        print(f"version {releases[0]['version']} (build {len(releases)}) everywhere")
    else:
        for path, text in wanted.items():
            path.write_text(text, encoding="utf-8")
        print(f"version {releases[0]['version']} (build {len(releases)})")


main()
