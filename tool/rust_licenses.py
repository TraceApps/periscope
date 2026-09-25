#!/usr/bin/env python3
"""Collects the licenses of every Rust crate Periscope ships, for the app's
Licenses page (assets/licenses/rust.json.gz, read in main.dart).

    tool/rust_licenses.py

Run it after any change to rust/Cargo.lock; test/rust_licenses_test.dart
fails until it has been. It walks the dependency graph from periscope_api
(normal dependencies only: build and dev dependencies don't end up in the
app), on every platform at once, and takes each crate's license files. A
crate that ships none is listed with its license expression alone.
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


def main():
    meta = json.loads(
        subprocess.check_output(
            ["cargo", "metadata", "--format-version", "1", "--locked"], cwd=RUST
        )
    )
    packages = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    root = next(p["id"] for p in meta["packages"] if p["name"] == "periscope_api")

    shipped, stack = set(), [root]
    while stack:
        pid = stack.pop()
        if pid in shipped:
            continue
        shipped.add(pid)
        for dep in nodes[pid]["deps"]:
            if any(k["kind"] is None for k in dep["dep_kinds"]):
                stack.append(dep["pkg"])

    by_text = {}
    for pid in shipped:
        p = packages[pid]
        if p["name"].startswith("periscope"):
            continue  # Periscope itself
        crate_dir = os.path.dirname(p["manifest_path"])
        files = license_files(crate_dir, source_root(p["manifest_path"]))
        texts = []
        for f in files:
            with open(f, encoding="utf-8", errors="replace") as fh:
                texts.append(fh.read().strip())
        text = "\n\n".join(texts) if texts else (
            f"Licensed under {p.get('license') or 'terms in its source'}."
        )
        entry = by_text.setdefault(text, {"license": p.get("license"), "packages": set()})
        entry["packages"].add(f"{p['name']} {p['version']}")

    with open(os.path.join(RUST, "Cargo.lock"), "rb") as fh:
        lock = hashlib.sha256(fh.read()).hexdigest()
    entries = sorted(
        (
            {"packages": sorted(e["packages"]), "license": e["license"], "text": t}
            for t, e in by_text.items()
        ),
        key=lambda e: e["packages"][0],
    )
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    data = json.dumps(
        {"cargoLockSha256": lock, "entries": entries}, ensure_ascii=False, indent=0
    ).encode("utf-8")
    # mtime=0 keeps the file byte-identical between runs on the same lock.
    with open(OUT, "wb") as fh:
        fh.write(gzip.compress(data, compresslevel=9, mtime=0))
    crates = sum(len(e["packages"]) for e in entries)
    print(f"{crates} crates, {len(entries)} distinct license texts -> {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    sys.exit(main())
