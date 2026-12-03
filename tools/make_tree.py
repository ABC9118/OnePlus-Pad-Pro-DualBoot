#!/usr/bin/env python3
"""按 packaging/map.tsv 把 unowned.txt 里的文件从 rootfs 复制到 packaging/<pkg>/tree/

用法： ./tools/make_tree.py <rootfs 挂载点>
前置： manifest.tsv / unowned.txt 已生成，packaging/map.tsv 已写好
"""
import pathlib
import shutil
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    root = pathlib.Path(sys.argv[1]).resolve()
    out = pathlib.Path("packaging")

    rules = []
    map_file = out / "map.tsv"
    if not map_file.is_file():
        print(f"ERROR: {map_file} 不存在", file=sys.stderr)
        return 2
    for line in map_file.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        pkg, prefix = parts[0].strip(), parts[1].strip()
        rules.append((prefix, pkg))
    rules.sort(key=lambda x: -len(x[0]))  # 最长前缀优先

    stats = {}
    copied = 0
    missing = 0
    for line in pathlib.Path("unowned.txt").read_text().splitlines():
        rel = line.strip()
        if not rel:
            continue
        src = root / rel.lstrip("/")
        if src.is_symlink():
            pkg = next((p for pre, p in rules if rel.startswith(pre)), "caihong-platform")
            dst = out / pkg / "tree" / rel.lstrip("/")
            dst.parent.mkdir(parents=True, exist_ok=True)
            if not dst.is_symlink():
                dst.symlink_to(src.readlink())
            stats[pkg] = stats.get(pkg, 0) + 1
            copied += 1
            continue
        if not src.exists() or src.is_dir():
            missing += 1
            continue
        pkg = next((p for pre, p in rules if rel.startswith(pre)), "caihong-platform")
        dst = out / pkg / "tree" / rel.lstrip("/")
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst, follow_symlinks=False)
        stats[pkg] = stats.get(pkg, 0) + 1
        copied += 1

    print(f"复制 {copied} 个条目，跳过 {missing} 个（不存在或目录）")
    for pkg, n in sorted(stats.items()):
        print(f"  {pkg}: {n}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
