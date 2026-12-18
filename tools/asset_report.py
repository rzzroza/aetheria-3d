#!/usr/bin/env python3
"""Report .vault asset sizes by category and flag budget overruns.

Usage:
  python3 tools/asset_report.py [vault_path] [--check]

Exit codes (--check): 0 = within budgets, 1 = over budget / error.
"""
from __future__ import annotations

import argparse
import os
import sys

# Budget per top-level vault category (bytes). Keep in sync with docs/ASSET-BUDGET.md.
# "total" is the hard cap for all vault assets combined.
BUDGET_BYTES: dict[str, int] = {
    "textures": 4 * 1024**3,      # 4.0 GiB  (env PBR source textures)
    "hdri": 512 * 1024**2,        # 0.5 GiB
    "models": 2 * 1024**3,        # 2.0 GiB
    "audio": 800 * 1024**2,       # 0.8 GiB
    "ui": 100 * 1024**2,          # 0.1 GiB
}
TOTAL_BUDGET_BYTES = 10 * 1024**3  # 10 GiB hard cap (all assets, shipped)


def human(n: int) -> str:
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    v = float(n)
    for u in units:
        if abs(v) < 1024 or u == units[-1]:
            return f"{v:.2f} {u}" if u != "B" else f"{int(v)} B"
        v /= 1024
    return f"{n} B"


def dir_size(path: str) -> int:
    total = 0
    for root, _dirs, files in os.walk(path, followlinks=False):
        for name in files:
            p = os.path.join(root, name)
            try:
                if not os.path.islink(p):
                    total += os.path.getsize(p)
            except OSError:
                pass
    return total


def collect_categories(vault: str) -> dict[str, int]:
    cats: dict[str, int] = {}
    try:
        entries = sorted(os.listdir(vault))
    except OSError as e:
        print(f"error: cannot read vault {vault!r}: {e}", file=sys.stderr)
        sys.exit(2)
    for name in entries:
        p = os.path.join(vault, name)
        if os.path.isdir(p) and not os.path.islink(p):
            cats[name] = dir_size(p)
        elif os.path.isfile(p) and not os.path.islink(p):
            # loose files (e.g. MANIFEST.tsv) grouped as _root
            cats.setdefault("_root", 0)
            try:
                cats["_root"] += os.path.getsize(p)
            except OSError:
                pass
    return cats


def fmt_row(cols: list[str], widths: list[int]) -> str:
    return "  ".join(c.ljust(w) for c, w in zip(cols, widths))


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("vault", nargs="?", default=".vault", help="vault path (default: .vault)")
    ap.add_argument("--check", action="store_true", help="exit non-zero when over budget")
    args = ap.parse_args(argv)

    vault = args.vault
    if not os.path.isdir(vault):
        print(f"error: vault not found: {vault}", file=sys.stderr)
        return 2

    cats = collect_categories(vault)
    total = sum(cats.values())

    # Include budgeted categories that are absent from vault (size 0) for visibility.
    rows: list[tuple[str, int, int | None, str]] = []
    seen: set[str] = set()
    for name in sorted(cats):
        budget = BUDGET_BYTES.get(name)
        over = budget is not None and cats[name] > budget
        flag = "OVER" if over else ("ok" if budget is not None else "-")
        rows.append((name, cats[name], budget, flag))
        seen.add(name)
    for name in sorted(BUDGET_BYTES):
        if name not in seen:
            rows.append((name, 0, BUDGET_BYTES[name], "ok (missing)"))

    name_w = max([len("category"), *(len(r[0]) for r in rows), len("TOTAL")])
    size_w = max(len("size"), len(human(total)))
    budget_w = max(len("budget"), *(len(human(r[2])) if r[2] is not None else len("-") for r in rows), len(human(TOTAL_BUDGET_BYTES)))
    status_w = max(len("status"), *(len(r[3]) for r in rows), len("OVER"))

    header = fmt_row(["category", "size", "budget", "status"], [name_w, size_w, budget_w, status_w])
    sep = fmt_row(["-" * name_w, "-" * size_w, "-" * budget_w, "-" * status_w], [name_w, size_w, budget_w, status_w])
    print(header)
    print(sep)
    for name, size, budget, flag in rows:
        bstr = human(budget) if budget is not None else "-"
        print(fmt_row([name, human(size), bstr, flag], [name_w, size_w, budget_w, status_w]))
    print(sep)
    total_flag = "OVER" if total > TOTAL_BUDGET_BYTES else "ok"
    print(fmt_row(["TOTAL", human(total), human(TOTAL_BUDGET_BYTES), total_flag], [name_w, size_w, budget_w, status_w]))

    over_cats = [r[0] for r in rows if r[3] == "OVER"]
    over_total = total > TOTAL_BUDGET_BYTES
    if args.check and (over_cats or over_total):
        problems = []
        if over_cats:
            problems.append("categories over budget: " + ", ".join(over_cats))
        if over_total:
            problems.append(f"total over {human(TOTAL_BUDGET_BYTES)}")
        print(f"\nCHECK FAILED: {'; '.join(problems)}", file=sys.stderr)
        return 1
    if args.check:
        print("\nCHECK OK: within budgets")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
