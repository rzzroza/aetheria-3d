#!/usr/bin/env python3
"""Fill the local CC0 asset vault (gitignored) up to a size target.

Source: Poly Haven API (all assets CC0). Downloads 4k PBR texture sets
(diffuse + normal + roughness), some 4k HDRIs and a few glTF models until
the target size is reached. Writes a manifest TSV next to the vault.
"""
import json
import os
import sys
import urllib.request

VAULT = "/root/rzzroza/1vs1/game3d/.vault"
TARGET = 5 * 1024**3  # 5 GiB
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36"}
API = "https://api.polyhaven.com"


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120)


def api(path):
    return json.load(get(f"{API}/{path}"))


def vault_size():
    total = 0
    for root, _dirs, files in os.walk(VAULT):
        for f in files:
            total += os.path.getsize(os.path.join(root, f))
    return total


def download(url, rel, size, manifest, kind):
    path = os.path.join(VAULT, rel)
    if os.path.exists(path) and os.path.getsize(path) == size:
        return 0  # already present: do not re-count toward the target
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with get(url) as r, open(tmp, "wb") as f:
        while chunk := r.read(1 << 20):
            f.write(chunk)
    os.replace(tmp, path)
    manifest.write(f"{kind}\t{rel}\t{size}\n")
    manifest.flush()
    return size


def main():
    os.makedirs(VAULT, exist_ok=True)
    manifest = open(os.path.join(VAULT, "MANIFEST.tsv"), "a")
    have = vault_size()
    print(f"vault starts at {have / 1e9:.2f} GB", flush=True)

    textures = api("assets?t=textures")
    for slug in sorted(textures):
        if have >= TARGET:
            break
        try:
            files = api(f"files/{slug}")
        except Exception as exc:
            print(f"skip {slug}: {exc}", flush=True)
            continue
        for group in ("Diffuse", "nor_gl", "Rough"):
            node = files.get(group, {}).get("4k", {}).get("jpg")
            if not node:
                continue
            have += download(
                node["url"], f"textures/{slug}/{os.path.basename(node['url'])}",
                node["size"], manifest, group)
        print(f"{slug}: {have / 1e9:.2f} GB", flush=True)

    hdris = api("assets?t=hdris")
    for slug in sorted(hdris):
        if have >= TARGET:
            break
        try:
            files = api(f"files/{slug}")
        except Exception:
            continue
        node = files.get("hdri", {}).get("4k", {}).get("hdr")
        if node and node["size"] < 200 * 1024**2:
            have += download(node["url"], f"hdri/{os.path.basename(node['url'])}",
                             node["size"], manifest, "hdri")
            print(f"hdri {slug}: {have / 1e9:.2f} GB", flush=True)

    models = api("assets?t=models")
    for slug in sorted(models):
        if have >= TARGET:
            break
        try:
            files = api(f"files/{slug}")
        except Exception:
            continue
        root = files.get("gltf", {}).get("1k", {}).get("gltf")
        if not root or root["size"] > 100 * 1024**2:
            continue
        total = root["size"] + sum(i["size"] for i in root.get("include", {}).values())
        if total > 150 * 1024**2:
            continue
        entries = {f"{slug}/{slug}_1k.gltf": root} | {
            f"{slug}/{rel}": meta for rel, meta in root.get("include", {}).items()}
        for rel, meta in entries.items():
            have += download(meta["url"], f"models/{rel}", meta["size"], manifest, "model")
        print(f"model {slug}: {have / 1e9:.2f} GB", flush=True)

    manifest.close()
    print(f"DONE vault at {vault_size() / 1e9:.2f} GB", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
