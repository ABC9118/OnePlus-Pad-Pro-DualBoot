#!/usr/bin/env python3
# 一次性：给生成器补两处（父 shell 可见 ISO 变量 / ROOTFS）
p = 'scripts/prod/gen_gnome_script.py'
s = open(p).read()

OLD = """        if "iso.env" in run:
            lines.append('. "$RUNNER_TEMP/iso.env"')"""
NEW = """        if "iso.env" in run:
            # iso.env 是上一 step 写在文件里的，source 出来的是 ISO_* 名字；
            # 挂载/下载这些 step 用的是裸 NAME/URL/WANT，这里在父 shell 映射一份（subshell 继承）
            lines.append('. "$RUNNER_TEMP/iso.env"')
            lines.append('NAME="$ISO_NAME"; URL="$ISO_RESOLVED_URL"; WANT="$ISO_SHA"; export NAME URL WANT')"""
assert OLD in s, '找不到 iso.env 分支'
s = s.replace(OLD, NEW, 1)

OLD2 = 'export REPORT\n'
assert OLD2 in s, '找不到 export REPORT'
NEW2 = ('export REPORT\n'
        '\n'
        '# ROOTFS / M：解底包 step 里的赋值只活在子 shell，父 shell 也要有一份供后续 step 继承\n'
        'ROOTFS="$RUNNER_TEMP/rootfs"\n'
        'M=/mnt/iso/casper\n'
        'export ROOTFS M\n')
s = s.replace(OLD2, NEW2, 1)
open(p, 'w').write(s)
print('gen patched')
