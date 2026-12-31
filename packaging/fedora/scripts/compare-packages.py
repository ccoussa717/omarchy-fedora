#!/usr/bin/env python3
"""Compare packages.tsv with what Omarchy's stable channel ships.

Prints what is behind; with --write, moves packages.tsv to those versions.
"""
import io, pathlib, subprocess, sys, tarfile, urllib.request

HERE = pathlib.Path(__file__).resolve().parent
# Later databases win: Omarchy's own repository overrides Arch's.
DATABASES = ["https://stable-mirror.omarchy.org/extra/os/x86_64/extra.db",
             "https://pkgs.omarchy.org/stable/x86_64/omarchy.db"]
ARCH_NAME = {"disktree": "disktree-bin", "omarchy-folio": "folio", "omarchy-nerd-font": "ttf-jetbrains-mono-nerd-basic"}
# These link to each other, so a new version of one means rebuilding all.
STACK = {"aquamarine", "hyprcursor", "hyprgraphics", "hyprland", "hyprland-guiutils", "hyprlang", "hyprpicker", "hyprsunset", "hyprtoolkit",
         "hyprutils", "hyprwayland-scanner", "hyprwire", "omarchy-hyprland-titlebars", "xdg-desktop-portal-hyprland"}


def stable_versions():
    found = {}
    for url in DATABASES:
        request = urllib.request.Request(url, headers={"User-Agent": "curl/8"})
        with tarfile.open(fileobj=io.BytesIO(urllib.request.urlopen(request, timeout=40).read())) as db:
            for member in db:
                if member.name.endswith("/desc"):
                    lines = db.extractfile(member).read().decode().split("\n")
                    found[lines[lines.index("%NAME%") + 1]] = lines[lines.index("%VERSION%") + 1]
    return found


def newer(a, b):
    return a != b and subprocess.run(["sort", "-V"], input=f"{a}\n{b}\n", capture_output=True, text=True).stdout.split()[-1] == a


table = HERE / "packages.tsv"
rows = [line.split("\t") for line in table.read_text().splitlines()]
stable = stable_versions()
changed = set()
for row in rows:
    if row[0].startswith("#"):
        continue
    theirs = stable.get(ARCH_NAME.get(row[0], row[0]))
    if theirs is None:
        print(f"UNKNOWN  {row[0]}: not in the stable channel; check it by hand")
        continue
    version = theirs.split(":")[-1].rsplit("-", 1)[0]
    if newer(version, row[1]):
        print(f"BEHIND   {row[0]}: {row[1]} -> {version}")
        changed.add(row[0])
        row[1], row[2] = version, "1"
if "quickshell" in changed:
    print("NOTE     quickshell: set its source commit in packages.tsv from _commit in the omarchy-pkgs PKGBUILD")
if changed & STACK:
    print("NOTE     Hyprland stack changed: refresh patches/ from omarchy-pkgs, then everything in it is rebuilt")
    for row in rows:
        if row[0] in STACK - changed:
            row[2] = str(int(row[2]) + 1)
print(f"{len(changed)} of {sum(not row[0].startswith("#") for row in rows)} packages behind Omarchy stable")
if "--write" in sys.argv:
    table.write_text("\n".join("\t".join(row) for row in rows) + "\n")
