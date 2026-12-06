#!/usr/bin/env python3
# 一次性：给 gen_gnome_script.py 与 build_boot.sh 打补丁（账号参数化 + boot.img 断言）
# 用完即删（由 patch-accounts.yml 调一次）。
import sys

# ---- 1) 生成器：账号参数化 ----
p = "scripts/prod/gen_gnome_script.py"
s = open(p).read()
if "USER_NAME" in s:
    print("gen 已打过补丁，跳过")
else:
    var = r''': "${USER_NAME:=ubuntu}"
: "${USER_PASS:=ubuntu}"
: "${ROOT_PASS:=root}"

case "$USER_NAME" in
  ""|*[!a-z0-9_-]*|[0-9-]*) echo "::error::用户名只能用小写字母/数字/下划线/连字符，且不能以数字或连字符开头"; exit 1 ;;
esac
case "$USER_NAME" in root|daemon|bin|sys|sync|games|man|lp|mail|news|uucp|proxy|www-data|backup|list|irc|gnats|nobody)
  echo "::error::$USER_NAME 是系统保留名"; exit 1 ;;
esac
for pw in "$USER_PASS" "$ROOT_PASS"; do
  if printf '%s' "$pw" | grep -q '[[:cntrl:]:]'; then
    echo "::error::密码不能包含冒号或控制字符（chpasswd 用冒号分隔，换行会截断）"; exit 1
  fi
done
[ -n "$USER_PASS" ] && [ -n "$ROOT_PASS" ] || { echo "::error::密码不能为空"; exit 1; }
export USER_NAME USER_PASS ROOT_PASS

'''
    a1 = ': "${RUNNER_TEMP:=/tmp/gh-runner}"'
    assert a1 in s, "gen 里找不到 RUNNER_TEMP anchor"
    s = s.replace(a1, var + a1, 1)

    acnt = r'''ACNT_EXACT = [
    ('sudo rm -rf "$R/home/ubuntu"', 'sudo rm -rf "$R/home/$USER_NAME"'),
    ("""sudo sed -i '/^ubuntu:/d' "$R/$f\"""", 'sudo sed -i "/^$USER_NAME:/d" "$R/$f"'),
    ("""if ! grep -q '^ubuntu:' "$R/etc/passwd"; then""", 'if ! grep -q "^$USER_NAME:" "$R/etc/passwd"; then'),
    ('adm ubuntu >>"$LOG"', 'adm "$USER_NAME" >>"$LOG"'),
    ('echo "ubuntu:ubuntu" | sudo chroot', "printf '%s:%s\\n' \"$USER_NAME\" \"$USER_PASS\" | sudo chroot"),
    ('echo "root:root" | sudo chroot', "printf 'root:%s\\n' \"$ROOT_PASS\" | sudo chroot"),
    ("""chk "ubuntu 用户 uid 1000"    "grep -q '^ubuntu:x:1000:' $R/etc/passwd\"""",
     'chk "$USER_NAME 用户 uid 1000" "grep -q ^$USER_NAME:x:1000: $R/etc/passwd"'),
    ("""chk "ubuntu 在 sudo 组"       "grep -q '^sudo:.*ubuntu' $R/etc/group\"""",
     'chk "$USER_NAME 在 sudo 组" "grep -q ^sudo:.*$USER_NAME $R/etc/group"'),
    ("""chk "ubuntu 有密码条目"       "sudo grep -q '^ubuntu:' $R/etc/shadow\"""",
     'chk "$USER_NAME 有密码条目" "sudo grep -q ^$USER_NAME: $R/etc/shadow"'),
    ("""chk "ubuntu 密码非空非锁"     "! sudo grep -qE '^ubuntu:[*!]' $R/etc/shadow\"""",
     'chk "$USER_NAME 密码非空非锁" "! sudo grep -qE ^$USER_NAME:[*!] $R/etc/shadow"'),
    ("""chk "ubuntu 家目录存在"       "test -d $R/home/ubuntu\"""",
     'chk "$USER_NAME 家目录存在" "test -d $R/home/$USER_NAME"'),
    ("grep -q '^ubuntu:'", "grep -q ^$USER_NAME:"),
    ("grep '^ubuntu:'", "grep ^$USER_NAME:"),
    ("""- 账户 ubuntu/ubuntu（uid 1000，sudo 组），root/root\\n""",
     """- 账户 $USER_NAME（uid 1000，sudo 组，密码见构建输入）+ root\\n"""),
]
ACNT_SKIP = ('REF_DIR=', 'DEFAULT_ISO=', 'NAME="caihong-', '"$OUT_DIR"/caihong-', 'cdimage.ubuntu.com')


def apply_account(text):
    for a, b in ACNT_EXACT:
        text = text.replace(a, b)
    out = []
    for line in text.split("\n"):
        out.append(line if any(m in line for m in ACNT_SKIP) else line.replace("ubuntu", "$USER_NAME"))
    return "\n".join(out)


'''
    a2 = "def build(src, out):"
    assert a2 in s
    s = s.replace(a2, acnt + a2, 1)

    a3 = r'    content = HEAD + "\n" + "\n".join(body)'
    assert a3 in s, "gen 里找不到 content 拼装行"
    s = s.replace(a3, r'    content = HEAD + "\n" + apply_account("\n".join(body))', 1)
    open(p, "w").write(s)
    print("gen patched")

# ---- 2) boot 脚本：加 boot.img 硬断言，发版移交给 workflow ----
q = "scripts/prod/build_boot.sh"
t = open(q).read()
if "boot.img 硬断言" in t:
    print("boot 脚本已打过补丁，跳过")
else:
    ins = r'''
# boot.img 硬断言：宁可这里红，也不要 artifact 里只有内核
BOOT_IMG="$OUT_BOOT/caihong-boot-linux.img"
test -f "$BOOT_IMG" || { echo '::error::mkbootimg 没产出 boot.img'; exit 1; }
BSIZE=$(stat -c%s "$BOOT_IMG")
[ "$BSIZE" -gt 1048576 ] || { echo "::error::boot.img 只有 $BSIZE 字节，不正常"; exit 1; }
python3 - "$BOOT_IMG" <<'PYEOF'
import sys
h = open(sys.argv[1], "rb").read(64)
assert h[:8] == b"ANDROID!", "boot.img magic 不是 ANDROID!"
hv = int.from_bytes(h[40:44], "little")
assert hv == 2, "header_version=%d，期望 2" % hv
print("boot.img ok: magic=ANDROID! header_version=2")
PYEOF
echo "boot.img = $BSIZE 字节" | tee boot-size.txt
'''
    a4 = 'ls -lh "$OUT_BOOT/"'
    assert a4 in t
    t = t.replace(a4, a4 + ins, 1)
    i = t.index("# 6) 追加进 rootfs release")
    cut = t.rindex("\n\n", 0, i)
    tail = '''# ---------------------------------------------------------------------------
# 6) 发版交给 workflow（本脚本只负责产出 boot.img + 校验和）
# ---------------------------------------------------------------------------
echo "产物：$OUT_BOOT（boot.img/BOOT-INFO/SHA256SUMS）与 $OUT_KERNEL（Image/dtb）"
'''
    t = t[:cut] + "\n\n" + tail
    open(q, "w").write(t)
    print("boot patched")
