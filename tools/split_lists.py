#!/usr/bin/env python3
"""把 unowned-ours.txt 按 packaging/map.tsv 拆成 packaging/lists/<pkg>.lst

用法： ./tools/split_lists.py [unowned-ours.txt]
"""
import collections
import pathlib
import sys

DEFAULT_INPUT = "unowned-ours.txt"


def main() -> int:
    src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_INPUT)
    if not src.is_file():
        print(f"ERROR: 找不到 {src}", file=sys.stderr)
        return 2

    rules = []
    for line in pathlib.Path("packaging/map.tsv").read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        rules.append((parts[1].strip(), parts[0].strip()))
    rules.sort(key=lambda x: -len(x[0]))

    groups = collections.defaultdict(list)
    for path in src.read_text().split():
        pkg = "caihong-platform"
        for prefix, name in rules:
            if path.startswith(prefix):
                pkg = name
                break
        groups[pkg].append(path)

    out = pathlib.Path("packaging/lists")
    out.mkdir(parents=True, exist_ok=True)
    for pkg, items in sorted(groups.items()):
        target = out / f"{pkg}.lst"
        target.write_text("\n".join(sorted(items)) + "\n")
        print(f"{len(items):5d}  {target}")

    total = sum(len(v) for v in groups.values())
    print(f"合计 {total} 条 -> {len(groups)} 个包")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
