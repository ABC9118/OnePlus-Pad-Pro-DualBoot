#!/usr/bin/env python3
# 一次性：REPORT 在父 shell 里定（原 workflow 靠 GITHUB_ENV 跨 step 传，搬成单脚本后子 shell 赋值失效）
TXT = '''# REPORT 必须在父 shell 定：原 step 的赋值只活在子 shell 里（workflow 时代靠 GITHUB_ENV 传）
case "$STAGE" in
  g3) REPORT="${REPORT:-ops/g3-report.md}" ;;
  *)  REPORT="${REPORT:-ops/g2-report.md}" ;;
esac
export REPORT

'''
p = 'scripts/prod/gen_gnome_script.py'
s = open(p).read()
if 'REPORT 必须在父 shell' in s:
    print('gen 已修，跳过')
else:
    a = 'mkdir -p "$RUNNER_TEMP"\n'
    assert a in s, 'gen 里找不到 RUNNER_TEMP 锚点'
    s = s.replace(a, a + TXT, 1)
    open(p, 'w').write(s)
    print('gen patched')
