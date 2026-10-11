#!/usr/bin/env python3
"""Collects the licenses of every Rust crate Periscope ships, for the app's
Licenses page (assets/licenses/rust.json.gz, read in main.dart), and of
everything the server's image ships, for the web console's (the server and
agent crates, the web's npm packages, its icons and fonts:
rust/crates/periscope-server/licenses.json.gz, served at /api/licenses).

    tool/rust_licenses.py

Run it after any change to rust/Cargo.lock or the web's package-lock.json
(with the web's packages installed); test/rust_licenses_test.dart fails
until it has been. It walks the dependency graph from periscope_api (or the
server and agent; normal dependencies only: build and dev dependencies
don't end up in what's shipped), on every platform at once, and takes each
crate's license files. A crate that ships none is listed with its license
expression alone.
"""

import gzip
import hashlib
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUST = os.path.join(ROOT, "rust")
OUT = os.path.join(ROOT, "assets", "licenses", "rust.json.gz")
SERVER = os.path.join(RUST, "crates", "periscope-server")
SERVER_OUT = os.path.join(SERVER, "licenses.json.gz")
WEB = os.path.join(SERVER, "web")
# Build tools whose code ends up in the web page anyway: Svelte's runtime,
# and what it brings along.
BUNDLED = ("svelte", "clsx", "esm-env")
# tool/build_agent.sh (FFMPEG=) and the Windows builder link FFmpeg into the
# agents the image hands out; built LGPL-only (no --enable-gpl/nonfree).
FFMPEG_LICENSE = os.path.join(ROOT, "tool", "licenses", "FFmpeg-COPYING.LGPLv2.1")
LICENSE_FILE = re.compile(r"^(licen[cs]e|copying|notice|unlicense)([-._].*)?$", re.I)


def license_files(directory, stop):
    """License files in a crate's folder, or the nearest parent that has
    some (a crate inside a git workspace often has them at its root)."""
    # Crates that bundle a C library (OpenH264, say) keep its license beside
    # the vendored source.
    for sub in ("upstream", "LICENSES"):
        nested = os.path.join(directory, sub)
        if os.path.isdir(nested):
            found = [
                os.path.join(nested, f) for f in sorted(os.listdir(nested))
                if LICENSE_FILE.match(f) and os.path.isfile(os.path.join(nested, f))
            ]
            own = [
                os.path.join(directory, f) for f in sorted(os.listdir(directory))
                if LICENSE_FILE.match(f) and os.path.isfile(os.path.join(directory, f))
            ]
            if found:
                return own + found
    d = directory
    while True:
        found = sorted(
            f for f in os.listdir(d)
            if LICENSE_FILE.match(f) and os.path.isfile(os.path.join(d, f))
        )
        if found:
            return [os.path.join(d, f) for f in found]
        parent = os.path.dirname(d)
        if d == stop or parent == d or not parent.startswith(stop):
            return []
        d = parent


def source_root(manifest):
    """How far up to look: the registry crate's own folder, or the git
    checkout or vendored folder it came from."""
    parts = manifest.split(os.sep)
    for marker in ("checkouts", "third_party"):
        if marker in parts:
            i = parts.index(marker)
            return os.sep.join(parts[: i + (3 if marker == "checkouts" else 2)])
    return os.path.dirname(manifest)


def sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def read_texts(files):
    texts = []
    for f in files:
        with open(f, encoding="utf-8", errors="replace") as fh:
            texts.append(fh.read().strip())
    return "\n\n".join(texts)


def crates(meta, roots, by_text):
    """Adds the crates [roots] ship to [by_text] (text -> license, packages)."""
    packages = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    stack = [next(p["id"] for p in meta["packages"] if p["name"] == r) for r in roots]
    shipped = set()
    while stack:
        pid = stack.pop()
        if pid in shipped:
            continue
        shipped.add(pid)
        for dep in nodes[pid]["deps"]:
            if any(k["kind"] is None for k in dep["dep_kinds"]):
                stack.append(dep["pkg"])

    for pid in sorted(shipped):
        p = packages[pid]
        if p["name"].startswith("periscope"):
            continue  # Periscope itself
        crate_dir = os.path.dirname(p["manifest_path"])
        text = read_texts(license_files(crate_dir, source_root(p["manifest_path"]))) or (
            f"Licensed under {p.get('license') or 'terms in its source'}."
        )
        add(by_text, text, p.get("license"), f"{p['name']} {p['version']}")


def add(by_text, text, license, package):
    entry = by_text.setdefault(text, {"license": license, "packages": set()})
    entry["packages"].add(package)


def write(path, head, by_text):
    entries = sorted(
        (
            {"packages": sorted(e["packages"]), "license": e["license"], "text": t}
            for t, e in by_text.items()
        ),
        key=lambda e: e["packages"][0],
    )
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = json.dumps({**head, "entries": entries}, ensure_ascii=False, indent=0).encode("utf-8")
    # mtime=0 keeps the file byte-identical between runs on the same lock.
    with open(path, "wb") as fh:
        fh.write(gzip.compress(data, compresslevel=9, mtime=0))
    count = sum(len(e["packages"]) for e in entries)
    print(f"{count} packages, {len(entries)} distinct license texts -> {os.path.relpath(path, ROOT)}")


def web(by_text):
    """The web console's npm packages (not the ones only its build uses),
    and the icons and fonts it carries."""
    with open(os.path.join(WEB, "package-lock.json"), encoding="utf-8") as fh:
        lock = json.load(fh)
    for key, p in lock["packages"].items():
        name = key.removeprefix("node_modules/").split("/node_modules/")[-1]
        if not key or (p.get("dev") and name not in BUNDLED):
            continue
        folder = os.path.join(WEB, key)
        if not os.path.isdir(folder):
            sys.exit(f"{key} isn't installed: run npm ci in {os.path.relpath(WEB, ROOT)} first")
        files = [os.path.join(folder, f) for f in sorted(os.listdir(folder)) if LICENSE_FILE.match(f)]
        text = read_texts(files) or f"Licensed under {p.get('license') or 'terms in its source'}."
        add(by_text, text, p.get("license"), f"{name} {p['version']}")
    phosphor = os.path.join(WEB, "node_modules", "@phosphor-icons", "core")
    with open(os.path.join(phosphor, "package.json"), encoding="utf-8") as fh:
        version = json.load(fh)["version"]
    add(by_text, read_texts([os.path.join(phosphor, "LICENSE")]), "MIT", f"Phosphor Icons {version}")
    fonts = os.path.join(WEB, "public", "fonts")
    add(by_text, read_texts([os.path.join(fonts, "AtkinsonHyperlegible-OFL.txt")]), "OFL-1.1", "Atkinson Hyperlegible")
    add(by_text, read_texts([os.path.join(fonts, "JetBrainsMono-OFL.txt")]), "OFL-1.1", "JetBrains Mono")
    add(
        by_text,
        "Operating system logos from Simple Icons (https://simpleicons.org), "
        "released under CC0 1.0 Universal. The logos remain the trademarks of "
        "their owners and are shown only to say what a computer runs.",
        "CC0-1.0",
        "Simple Icons",
    )


def ffmpeg(by_text):
    """FFmpeg, linked into the agents (its version from build_agent.sh)."""
    with open(os.path.join(ROOT, "tool", "build_agent.sh"), encoding="utf-8") as fh:
        version = re.search(r"^FFMPEG=(\S+)", fh.read(), re.M).group(1)
    add(
        by_text,
        "FFmpeg (https://ffmpeg.org), linked into Periscope Agent, is licensed "
        "under the GNU Lesser General Public License version 2.1 or later. "
        "Its source is at https://ffmpeg.org/releases/.\n\n" + read_texts([FFMPEG_LICENSE]),
        "LGPL-2.1-or-later",
        f"FFmpeg {version}",
    )


def main():
    meta = json.loads(
        subprocess.check_output(
            ["cargo", "metadata", "--format-version", "1", "--locked"], cwd=RUST
        )
    )
    lock = sha256(os.path.join(RUST, "Cargo.lock"))

    app = {}
    crates(meta, ["periscope_api"], app)
    write(OUT, {"cargoLockSha256": lock}, app)

    server = {}
    crates(meta, ["periscope-server", "periscope-agent"], server)
    web(server)
    ffmpeg(server)
    write(
        SERVER_OUT,
        {"cargoLockSha256": lock, "packageLockSha256": sha256(os.path.join(WEB, "package-lock.json"))},
        server,
    )


if __name__ == "__main__":
    sys.exit(main())
