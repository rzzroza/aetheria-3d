#!/usr/bin/env python3
"""Import selected texture sets from .vault into godot/assets/textures/hd/.

Reads .vault/MANIFEST.tsv for available files instead of guessing paths.

Usage:
  python3 tools/import_vault.py --set NAME --maps diff,nor_gl,rough --res 1k --dry-run
  python3 tools/import_vault.py --set NAME --max-mb 200

Options:
  --set NAME           Texture set name (must exist in MANIFEST.tsv)
  --maps MAPS          Comma-separated map types: diff, nor_gl, rough
  --res RES            Resolution suffix (default: 1k)
  --dry-run            Don't write files, just preview
  --max-mb N           Maximum total size in MB to import (default: 200)
"""
from __future__ import annotations

import argparse
import os
import shutil
import sys

VAULT = ".vault"
GODOT_TEX = "godot/assets/textures/hd"
MANIFEST = os.path.join(VAULT, "MANIFEST.tsv")


def parse_manifest(path: str) -> dict[str, list[tuple[str, str, int]]]:
    """Parse .vault/MANIFEST.tsv into {set_name: [(map_type, rel_path, size)]}.

    Manifest format:  kind\trelative_path\tsize_in_bytes
    e.g.  Diffuse\ttextures/asphalt_01/asphalt_01_diff_4k.jpg\t12674373
    """
    sets: dict[str, list[tuple[str, str, int]]] = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            parts = line.split("\t")
            if len(parts) < 3:
                continue
            kind, rel_path, size_str = parts[0], parts[1], parts[2]
            try:
                size = int(size_str)
            except ValueError:
                continue
            # Set name is the first path component after the root, e.g. "asphalt_01"
            set_name = rel_path.split("/")[1]
            if set_name not in sets:
                sets[set_name] = []
            sets[set_name].append((kind, rel_path, size))
    return sets


def resolution_of(rel_path: str) -> str:
    """Extract the resolution token from a vault filename, e.g. '_4k' -> '4k'."""
    stem = os.path.splitext(os.path.basename(rel_path))[0]
    token = stem.rsplit("_", 1)[-1]
    return token if token and token[0].isdigit() and token.endswith("k") else ""


def main() -> int:
    ap = argparse.ArgumentParser(__doc__)
    ap.add_argument("--set", required=True, help="Texture set name")
    ap.add_argument(
        "--maps",
        default="diff,nor_gl,rough",
        help="Comma-separated map types: diff, nor_gl, rough",
    )
    ap.add_argument("--res", default="1k", help="Resolution suffix (default: 1k)")
    ap.add_argument("--dry-run", action="store_true", help="Don't write files")
    ap.add_argument("--max-mb", type=int, default=200, help="Max total size in MB")
    args = ap.parse_args()

    # Parse wanted map types
    wanted_maps = [m.strip().lower() for m in args.maps.split(",")]

    # Read manifest
    if not os.path.isfile(MANIFEST):
        print(f"error: manifest not found: {MANIFEST}", file=sys.stderr)
        return 2

    sets = parse_manifest(MANIFEST)

    if args.set not in sets:
        available = sorted(sets.keys())[:20]
        print(
            f"error: set '{args.set}' not found in manifest.",
            file=sys.stderr,
        )
        print(f"Available sets (first 20): {available}", file=sys.stderr)
        return 1

    entries = sets[args.set]

    # Filter by requested map types, then prefer the requested resolution.
    # Manifest kinds: "Diffuse", "nor_gl", "Rough"
    # User-facing names: "diff", "nor_gl", "rough"
    by_map: dict[str, list[tuple[str, str, int]]] = {}
    for map_type, rel_path, size in entries:
        norm = map_type.lower()
        if norm == "diffuse":
            norm = "diff"
        if norm not in wanted_maps:
            continue
        by_map.setdefault(norm, []).append((map_type, rel_path, size))

    filtered: list[tuple[str, str, int]] = []
    for norm in wanted_maps:
        candidates = by_map.get(norm, [])
        if not candidates:
            continue
        exact = [c for c in candidates if resolution_of(c[1]) == args.res]
        if exact:
            filtered.extend(exact)
        else:
            res = resolution_of(candidates[0][1]) or "unknown"
            print(
                f"note: {norm}: no {args.res} file in vault, using {res}",
                file=sys.stderr,
            )
            filtered.append(candidates[0])

    if not filtered:
        print(
            f"error: no files matching maps '{args.maps}' found for set '{args.set}'.",
            file=sys.stderr,
        )
        return 1

    # Calculate total source size and check max-mb cap
    total_size = sum(s for _, _, s in filtered)
    max_bytes = args.max_mb * 1024 * 1024
    if total_size > max_bytes:
        print(
            f"error: total size {total_size / (1024*1024):.2f} MB exceeds --max-mb "
            f"{args.max_mb} MB cap",
            file=sys.stderr,
        )
        return 1

    # Copy files
    skipped = 0
    copied = 0
    total_copied_size = 0

    os.makedirs(GODOT_TEX, exist_ok=True)

    for map_type, rel_path, size in filtered:
        src = os.path.join(VAULT, rel_path)
        basename = os.path.basename(rel_path)
        dst = os.path.join(GODOT_TEX, basename)

        if os.path.lexists(dst):
            skipped += 1
            continue

        if not args.dry_run:
            shutil.copy2(src, dst)

        copied += 1
        total_copied_size += size

    # Print size summary
    print(f"Import summary for set '{args.set}':")
    print(f"  Maps: {args.maps}")
    print(f"  Resolution: {args.res}")
    print(f"  Files selected: {copied}")
    print(f"  Files skipped (already present): {skipped}")
    print(f"  Total source size: {total_copied_size / (1024*1024):.2f} MB")
    if not args.dry_run:
        print(f"  Destination: {GODOT_TEX}/")
        print(f"  (Total added: {total_copied_size / (1024*1024):.2f} MB)")

    print(f"DONE (dry-run={args.dry_run})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())