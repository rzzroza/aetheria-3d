#!/usr/bin/env python3
"""Fetch a curated set of CC0 glTF models from Poly Haven into the vault.

Only the 1k variant of each model is downloaded, so the vault stays small.
Everything is CC0; the source is the Poly Haven API.
"""
import json
import os
import sys
import urllib.request

VAULT = "/root/projects/game3d/.vault/models"
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36"}
API = "https://api.polyhaven.com"
RES = "1k"

# Nature, village and castle pieces that fit a Witcher-style world.
SLUGS = [
    "pine_tree_01", "fir_tree_01", "tree_small_02", "jacaranda_tree",
    "boulder_01", "rock_07", "rock_moss_set_01", "mountainside",
    "grass_medium_01", "fern_02", "dead_tree_trunk", "tree_stump_01",
    "modular_fort_01", "large_castle_door", "large_iron_gate",
    "wooden_crate_01", "barrel_01", "wooden_barrels_01", "treasure_chest",
    "stone_fire_pit", "vintage_oil_lamp", "wooden_lantern_01",
    "painted_wooden_chair_01", "wooden_table_02", "modular_wooden_pier",
    "antique_estoc", "ornate_war_hammer", "gothic_statue", "marble_bust_01",
]


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120)


def api(path):
    return json.load(get(f"{API}/{path}"))


def fetch(url, path, size):
    if os.path.exists(path) and os.path.getsize(path) == size:
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with get(url) as resp, open(tmp, "wb") as out:
        while chunk := resp.read(1 << 20):
            out.write(chunk)
    os.replace(tmp, path)
    return size


def main():
    total = 0
    for slug in SLUGS:
        try:
            files = api(f"files/{slug}")
            root = files["gltf"][RES]["gltf"]
        except Exception as error:  # a missing model must not stop the batch
            print(f"skip {slug}: {error}", flush=True)
            continue
        entries = {f"{slug}/{slug}_{RES}.gltf": root}
        entries.update({f"{slug}/{rel}": meta for rel, meta in root.get("include", {}).items()})
        got = 0
        for rel, meta in entries.items():
            got += fetch(meta["url"], os.path.join(VAULT, rel), meta["size"])
        total += got
        print(f"{slug}: {got / 1e6:.1f} MB", flush=True)
    print(f"DONE {total / 1e6:.1f} MB", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
