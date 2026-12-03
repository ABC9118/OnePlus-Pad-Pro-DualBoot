#!/usr/bin/env python3
"""把 unowned-ours.txt 按 packaging/map.tsv 拆成 packaging/lists/<pkg>.lst

用法： ./tools/split_lists.py [unowned-ours.txt]

packaging/exclude.txt：不该进任何设备包的路径（系统级配置），格式：
    前缀<TAB>必须包含的子串（可省略）
  - 只写前缀：该前缀下全部丢弃
  - 带子串：仅丢弃不含该子串的（用来“只保留 caihong 的” ）
"""
import collections
import pathlib
import sys

DEFAULT_INPUT = "unowned-ours.txt"


def read_rules(path: pathlib.Path):
    rules = []
    if not path.is_file():
        return rules
    for line in path.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        prefix = parts[0].strip()
        keep = parts[1].strip() if len(parts) > 1 else ""
        if prefix:
            rules.append((prefix, keep))
    return rules


def main() -> int:
    src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_INPUT)
    if not src.is_file():
        print(f"ERROR: 找不到 {src}", file=sys.stderr)
        return 2

    map_rules = sorted(read_rules(pathlib.Path("packaging/map.tsv")), key=lambda x: -len(x[0]))
    ex_rules = read_rules(pathlib.Path("packaging/exclude.txt"))

    def excluded(path: str) -> bool:
        for prefix, keep in ex_rules:
            if path.startswith(prefix) and (not keep or keep in path):
                return True
        return False

    groups = collections.defaultdict(list)
    dropped = 0
    for path in src.read_text().split():
        if excluded(path):
            dropped += 1
            continue
        pkg = "caihong-platform"
        for prefix, name in map_rules:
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
    print(f"合计 {total} 条 -> {len(groups)} 个包，排除 {dropped} 条系统级配置")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
