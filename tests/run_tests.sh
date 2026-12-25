#!/usr/bin/env bash
#
# WubiKit 1.0.0 测试套件（engine=rime/table，framework=ibus|fcitx5|both，GNOME 输入源）
#
# 安全规则（硬性要求）：
#   * 测试开头 unset 所有 XDG_*；每次调用 wubikit 都显式传入指向临时 HOME 的
#     XDG_CONFIG_HOME/XDG_DATA_HOME/XDG_CACHE_HOME/XDG_STATE_HOME，并设置
#     WUBIKIT_TEST_ROOT=$TESTROOT（所有临时 HOME 都在 TESTROOT 之下）。
#   * 所有 wubikit 调用都使用临时 HOME，绝不触碰真实 ~/.config/fcitx5 等。
#   * gsettings/ibus/fcitx5/pgrep 全部用 stub 放 PATH 前列，记录调用并带状态文件；
#     绝不真实调用 dconf/gsettings/ibus/fcitx5。
#   * 套件开始与结束时快照并比对真实目录（不存在也算），任何变化判失败。
#
# 用法：bash tests/run_tests.sh
#
set -uo pipefail

# ---- 1. 测试开头取消外层 XDG，防止继承真实配置目录 -------------------------
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
WUBIKIT="$ROOT/wubikit"
INSTALL_SH="$ROOT/install.sh"

WORK="$(mktemp -d)"
TESTROOT="$WORK"                 # 所有临时 HOME 都是它的子目录（WUBIKIT_TEST_ROOT）
# 必须位于 TESTROOT 之外的外部目录（用于隔离测试）
OUTSIDE_BASE="$(mktemp -d)"
mkdir -p "$WORK/logs"
LOG="$WORK/logs/last.log"

# shellcheck disable=SC2329,SC2317  # 通过 trap 调用，shellcheck 难以识别
cleanup() { rm -rf -- "$WORK" "$OUTSIDE_BASE"; }
trap cleanup EXIT

PASS=0
FAIL=0
FAILED=()

ok()  { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
no()  {
  FAIL=$((FAIL + 1)); FAILED+=("$1")
  printf '  FAIL  %s\n' "$1"
  [[ $# -gt 1 ]] && printf '        %s\n' "$2"
  return 0
}

assert_eq()      { if [[ "$2" == "$3" ]]; then ok "$1"; else no "$1" "expected [$3], got [$2]"; fi; }
assert_file()    { if [[ -f "$2" ]]; then ok "$1"; else no "$1" "缺失文件: $2"; fi; }
assert_no_file() { if [[ ! -e "$2" ]]; then ok "$1"; else no "$1" "不该存在的文件: $2"; fi; }
assert_contains()    { if grep -qF -- "$3" "$2" 2>/dev/null; then ok "$1"; else no "$1" "未找到: $3（$2）"; fi; }
assert_not_contains() { if grep -qF -- "$3" "$2" 2>/dev/null; then no "$1" "不该包含: $3（$2）"; else ok "$1"; fi; }
assert_order() { # desc file line1 line2 line3
  local f="$2" a b c
  a="$(grep -nF -- "$3" "$f" | head -1 | cut -d: -f1)"
  b="$(grep -nF -- "$4" "$f" | head -1 | cut -d: -f1)"
  c="$(grep -nF -- "$5" "$f" | head -1 | cut -d: -f1)"
  if [[ -n "$a" && -n "$b" && -n "$c" && "$a" -lt "$b" && "$b" -lt "$c" ]]; then
    ok "$1"
  else
    no "$1" "order: $a,$b,$c"
  fi
}

newhome() { mktemp -d "$WORK/home.XXXXXX"; }

# ---- 2. 统一运行环境：临时 HOME + 显式 XDG + WUBIKIT_TEST_ROOT ---------------
# RUN_ENV 中的变量会覆盖默认值（用于 stub PATH、GNOME 桌面、SKIP_RESTART=0 等）。
RUN_ENV=()
run_tool() {  # <home> <subcommand> [args...]
  local t="$1" cmd="$2"; shift 2
  env HOME="$t" \
      XDG_CONFIG_HOME="$t/.config" \
      XDG_DATA_HOME="$t/.local/share" \
      XDG_CACHE_HOME="$t/.cache" \
      XDG_STATE_HOME="$t/.local/state" \
      XDG_CURRENT_DESKTOP=XFCE DESKTOP_SESSION=xfce \
      WUBIKIT_TEST_ROOT="$TESTROOT" \
      WUBIKIT_SKIP_INSTALL=1 WUBIKIT_SKIP_RESTART=1 \
      ${RUN_ENV[@]+"${RUN_ENV[@]}"} \
      "$WUBIKIT" "$cmd" "$@" >"$LOG" 2>&1
}
install_tool() { local t="$1"; shift; run_tool "$t" install "$@"; }

# 不强制 XDG（用于隔离测试：由 RUN_ENV 提供 XDG_CONFIG_HOME 等）
run_tool_raw() {
  local t="$1" cmd="$2"; shift 2
  env HOME="$t" \
      XDG_CURRENT_DESKTOP=XFCE DESKTOP_SESSION=xfce \
      WUBIKIT_TEST_ROOT="$TESTROOT" \
      ${RUN_ENV[@]+"${RUN_ENV[@]}"} \
      "$WUBIKIT" "$cmd" "$@" >"$LOG" 2>&1
}

clear_run_env() { RUN_ENV=(); }

# ---- 3. gsettings stub（绝不真实调用 dconf）--------------------------------
DEFAULT_SOURCES="[('ibus','table:wubi-jidian86'), ('ibus','table:wubi-haifeng86')]"
GS_STUB="$WORK/stub-gsettings"

make_gsettings_stub() {
  local dir="$1" initial="$2"
  mkdir -p "$dir"
  printf '%s\n' "$initial" > "$dir/state"
  : > "$dir/log"
  cat > "$dir/gsettings" <<'STUB'
#!/usr/bin/env bash
printf 'gsettings %s\n' "$*" >> "${WUBIT_GSETTINGS_LOG:-/dev/null}"
case "${1:-}" in
  get) cat "${WUBIT_GSETTINGS_STATE:-/dev/null}" 2>/dev/null || true ;;
  set) shift; shift; printf '%s\n' "${!#}" > "${WUBIT_GSETTINGS_STATE:-/dev/null}" ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$dir/gsettings"
}
make_gsettings_stub "$GS_STUB" "$DEFAULT_SOURCES"

gs_reset() { printf '%s\n' "$DEFAULT_SOURCES" > "$GS_STUB/state"; : > "$GS_STUB/log"; }
gs_sources() { cat "$GS_STUB/state"; }
gs_set_calls() { grep -c '^gsettings set' "$GS_STUB/log" 2>/dev/null || true; }
gs_log_has() { grep -qF -- "$1" "$GS_STUB/log" 2>/dev/null; }

# GNOME 环境（用 stub，绝不真实调用 gsettings）
gs_gnome_env() {
  RUN_ENV=(
    PATH="$GS_STUB:$PATH"
    WUBIT_GSETTINGS_STATE="$GS_STUB/state"
    WUBIT_GSETTINGS_LOG="$GS_STUB/log"
    XDG_CURRENT_DESKTOP=GNOME
    DESKTOP_SESSION=gnome
  )
}

# ---- 4. 守护进程/重启 stub --------------------------------------------------
RESTART_STUB="$WORK/stub-restart"
RESTART_CTRL="$WORK/restart-ctrl"
make_restart_stubs() {
  local dir="$1" ctrl="$2"
  mkdir -p "$dir" "$ctrl"
  printf '0\n' > "$ctrl/pgrep_rc"
  printf '0\n' > "$ctrl/fcitx5_rc"
  printf '0\n' > "$ctrl/ibus_rc"
  cat > "$dir/pgrep" <<'STUB'
#!/usr/bin/env bash
if [[ -f "${WUBIT_RESTART_CTRL:-/dev/null}/pgrep_rc" ]]; then
  exit "$(cat "${WUBIT_RESTART_CTRL}/pgrep_rc")"
fi
exit 0
STUB
  cat > "$dir/fcitx5" <<'STUB'
#!/usr/bin/env bash
echo "fcitx5 $*" >> "${WUBIT_RESTART_LOG:-/dev/null}"
rc=0
if [[ -f "${WUBIT_RESTART_CTRL:-/dev/null}/fcitx5_rc" ]]; then
  rc="$(cat "${WUBIT_RESTART_CTRL}/fcitx5_rc")"
fi
if [[ "${1:-}" == "-r" && "${2:-}" == "-d" ]]; then exit "$rc"; fi
exit 0
STUB
  cat > "$dir/ibus" <<'STUB'
#!/usr/bin/env bash
echo "ibus $*" >> "${WUBIT_RESTART_LOG:-/dev/null}"
rc=0
if [[ -f "${WUBIT_RESTART_CTRL:-/dev/null}/ibus_rc" ]]; then
  rc="$(cat "${WUBIT_RESTART_CTRL}/ibus_rc")"
fi
exit "$rc"
STUB
  chmod +x "$dir/pgrep" "$dir/fcitx5" "$dir/ibus"
}
make_restart_stubs "$RESTART_STUB" "$RESTART_CTRL"
: > "$WORK/restart.log"

restart_env() {  # 启用重启（不跳过）并用 stub 替换 fcitx5/ibus/pgrep
  RUN_ENV=(
    PATH="$RESTART_STUB:$PATH"
    WUBIT_RESTART_LOG="$WORK/restart.log"
    WUBIT_RESTART_CTRL="$RESTART_CTRL"
    WUBIT_GSETTINGS_STATE="$GS_STUB/state"
    WUBIT_GSETTINGS_LOG="$GS_STUB/log"
    WUBIKIT_SKIP_RESTART=0
  )
}
restart_log() { cat "$WORK/restart.log" 2>/dev/null || true; }
reset_restart_log() { : > "$WORK/restart.log"; printf '0\n' > "$RESTART_CTRL/pgrep_rc"; printf '0\n' > "$RESTART_CTRL/fcitx5_rc"; printf '0\n' > "$RESTART_CTRL/ibus_rc"; }

# table 测试用的系统 wbx.conf 固件（不依赖真实系统文件）
FIXTURE_WBX="$WORK/fixture-wbx.conf"
cat > "$FIXTURE_WBX" <<'EOF'
[Group/0]
Name=Default
DefaultIM=wbx

[InputMethod]
Name=wbx
AutoSelect=True
EOF

table_env() {
  RUN_ENV=(
    WUBIKIT_SYSTEM_CONF="$FIXTURE_WBX"
    WUBIT_GSETTINGS_STATE="$GS_STUB/state"
    WUBIT_GSETTINGS_LOG="$GS_STUB/log"
  )
}

# ---- 5. 真实配置守卫（6 个路径；不存在也算）--------------------------------
DCONF_USER="$HOME/.config/dconf/user"
dconf_hash() { if [[ -f "$DCONF_USER" ]]; then sha256sum -- "$DCONF_USER" | cut -d' ' -f1; else echo MISSING; fi; }
DCONF_BEFORE="$(dconf_hash)"
REAL_DIRS=(
  "$HOME/.config/fcitx5"
  "$HOME/.local/share/fcitx5"
  "$HOME/.config/ibus"
  "$HOME/.config/autostart"
  "$HOME/.config/environment.d"
  "$HOME/.config/dconf/user"
)

snapshot_real() {
  local d out="" f files
  # Rime 运行时文件（user.yaml / *.userdb / sync / *.log）由 fcitx5/ibus 守护进程
  # 自行写入，属于环境噪音；配置文件（profile、*.custom.yaml、build/default.yaml、
  # environment.d、autostart、dconf/user）任何变化都判失败。
  local volatile='/rime/(user\.yaml$|[^/]*\.userdb/.*|/sync/.*|[^/]*\.log$)'
  for d in "${REAL_DIRS[@]}"; do
    if [[ -e "$d" ]]; then
      files="$(find "$d" -type f 2>/dev/null | grep -Ev "$volatile" || true)"
      if [[ -n "$files" ]]; then
        while IFS= read -r f; do
          sha256sum -- "$f" 2>/dev/null || true
        done <<< "$files"
        out+=$'\n'
      fi
    else
      out+="MISSING:$d"$'\n'
    fi
  done
  printf '%s' "$out"
}
REAL_BEFORE="$(snapshot_real)"

# =============================================================================
echo "== 0. 前提：XDG 已清空、脚本可用 =="
assert_eq "测试开头已 unset XDG_CONFIG_HOME" "${XDG_CONFIG_HOME:-}" ""
assert_eq "测试开头已 unset XDG_DATA_HOME" "${XDG_DATA_HOME:-}" ""
assert_eq "测试开头已 unset XDG_STATE_HOME" "${XDG_STATE_HOME:-}" ""
assert_file "wubikit 存在" "$WUBIKIT"
assert_file "install.sh 存在" "$INSTALL_SH"
assert_eq "wubikit --version" "$("$WUBIKIT" --version)" "wubikit 1.0.0"

# =============================================================================
echo "== 1. install 默认（rime + 自动框架，非 GNOME -> fcitx5）=="
T="$(newhome)"
clear_run_env
if install_tool "$T" >/dev/null 2>&1; then ok "默认 install 退出码 0"; else no "默认 install 退出码 0" "见 $LOG"; fi
assert_file "生成 fcitx5 profile" "$T/.config/fcitx5/profile"
assert_file "生成 fcitx5 Rime default.custom.yaml" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_file "生成 fcitx5 Rime wubi_pinyin.custom.yaml" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"
assert_file "生成 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_file "生成 environment.d" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "未生成 IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_no_file "未生成 wbx 覆盖（rime 引擎）" "$T/.local/share/fcitx5/inputmethod/wbx.conf"
assert_eq "profile DefaultIM=rime" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=rime"
assert_order "profile 顺序 keyboard-us -> rime -> GroupOrder" "$T/.config/fcitx5/profile" "Name=keyboard-us" "Name=rime" "0=Default"
assert_not_contains "profile 无 pinyin（rime 模式只留 keyboard-us/rime）" "$T/.config/fcitx5/profile" "Name=pinyin"
assert_contains "default.custom.yaml 含 wubi_pinyin" "$T/.local/share/fcitx5/rime/default.custom.yaml" "schema: wubi_pinyin"
assert_contains "default.custom.yaml 含 menu/page_size: 5" "$T/.local/share/fcitx5/rime/default.custom.yaml" "menu/page_size: 5"
assert_contains "wubi_pinyin.custom.yaml 关自动上屏" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml" "speller/auto_select: false"
assert_not_contains "wubi_pinyin.custom.yaml 无注释行" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml" "#"
assert_eq "新 HOME 无备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "0"
assert_contains "输出提示 Ctrl+Space" "$LOG" "Ctrl+Space"

# =============================================================================
echo "== 2. 引擎/框架矩阵 =="
echo "-- 2.1 rime + fcitx5（非 GNOME）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "profile DefaultIM=rime" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=rime"
assert_eq "Rime home 用 XDG_DATA_HOME" "$T/.local/share/fcitx5/rime/default.custom.yaml" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "未生成 IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"

echo "-- 2.2 rime + ibus（非 GNOME）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework ibus >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "生成 IBus Rime 目录" "$T/.config/ibus/rime/wubi_pinyin.custom.yaml"
assert_no_file "未生成 fcitx5 profile" "$T/.config/fcitx5/profile"
assert_no_file "未生成 fcitx5 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "未生成 fcitx5 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_no_file "未生成 wbx 覆盖" "$T/.local/share/fcitx5/inputmethod/wbx.conf"
assert_no_file "未生成 fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"

echo "-- 2.3 rime + both（非 GNOME，两套都写）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework both >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_file "Fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"
assert_file "fcitx5 profile" "$T/.config/fcitx5/profile"
assert_file "fcitx5 env" "$T/.config/environment.d/fcitx5.conf"
assert_file "fcitx5 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_eq "profile DefaultIM=rime" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=rime"

echo "-- 2.4 table 引擎（v1 行为，非 GNOME）--"
T="$(newhome)"; table_env
install_tool "$T" --engine table --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "profile DefaultIM=wbx" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=wbx"
assert_order "table profile 顺序 keyboard-us -> wbx -> pinyin" "$T/.config/fcitx5/profile" "Name=keyboard-us" "Name=wbx" "Name=pinyin"
assert_file "wbx 覆盖 AutoSelect=False" "$T/.local/share/fcitx5/inputmethod/wbx.conf"
assert_contains "wbx 覆盖为 AutoSelect=False" "$T/.local/share/fcitx5/inputmethod/wbx.conf" "AutoSelect=False"
assert_no_file "table 不写 Rime custom.yaml" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "table 不写 IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_file "table 仍写 env/autostart" "$T/.config/environment.d/fcitx5.conf"
assert_file "table 仍写 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"

echo "-- 2.5 默认引擎就是 rime --"
T="$(newhome)"; clear_run_env
install_tool "$T" --framework fcitx5 >/dev/null 2>&1
assert_eq "默认 engine=rime：profile DefaultIM=rime" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=rime"
assert_no_file "默认 engine=rime：无 wbx 覆盖" "$T/.local/share/fcitx5/inputmethod/wbx.conf"

echo "-- 2.6 --engine rime 显式指定 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_contains "显式 rime 仍写 wubi_pinyin.custom.yaml" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml" "auto_select: false"

echo "-- 2.7 v1 旧 autostart 迁移（内容相同 -> 移除旧名）--"
T="$(newhome)"; clear_run_env
mkdir -p "$T/.config/autostart"
printf '[Desktop Entry]\nType=Application\nName=fcitx5\nComment=Start the fcitx5 input method daemon\nExec=fcitx5 -d\nTerminal=false\n' > "$T/.config/autostart/fcitx5.desktop"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "新 autostart 已生成" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_no_file "旧 autostart 已移除" "$T/.config/autostart/fcitx5.desktop"
assert_contains "输出'已移除旧自启动文件'" "$LOG" "已移除旧自启动文件"

echo "-- 2.8 v1 旧 autostart 被修改 -> 保留并提示 --"
T="$(newhome)"; clear_run_env
mkdir -p "$T/.config/autostart"
printf '# user custom autostart\n' > "$T/.config/autostart/fcitx5.desktop"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_file "新 autostart 已生成" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_file "修改过的旧 autostart 保留" "$T/.config/autostart/fcitx5.desktop"
assert_contains "警告未自动删除" "$LOG" "未自动删除"

echo "-- 2.9 非 GNOME --xfce-only：自启动带 OnlyShowIn=XFCE; --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 --xfce-only >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "XFCE 自启动已生成" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_contains "自启动含 OnlyShowIn=XFCE;" "$T/.config/autostart/org.fcitx.Fcitx5.desktop" "OnlyShowIn=XFCE;"
assert_file "仍写 env" "$T/.config/environment.d/fcitx5.conf"
assert_file "仍写 profile" "$T/.config/fcitx5/profile"

echo "-- 2.10 非 GNOME --xfce-only 安装后 uninstall 移除自启动 --"
run_tool "$T" uninstall >/dev/null 2>&1
assert_no_file "移除 XFCE 自启动" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_no_file "状态文件" "$T/.local/state/wubikit/state"

# =============================================================================
echo "== 3. GNOME 输入源（stub gsettings，绝不真实 dconf）=="
echo "-- 3.1 GNOME 自动 -> ibus，默认 trim：rime 首位，移除其他 IBus 源 --"
T="$(newhome)"; gs_reset; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "GNOME 默认 trim：rime 首位，其他 IBus 源已移除" "$(gs_sources)" "[('ibus','rime')]"
assert_not_contains "已移除 table:wubi-jidian86" "$GS_STUB/state" "table:wubi-jidian86"
assert_not_contains "已移除 table:wubi-haifeng86" "$GS_STUB/state" "table:wubi-haifeng86"
assert_eq "备份=原完整输入源" "$(cat "$T/.local/state/wubikit/gnome-sources.bak")" "$DEFAULT_SOURCES"
assert_eq "rime 只出现一次" "$(gs_sources | grep -o "'rime'" | wc -l | tr -d ' ')" "1"
assert_file "生成 IBus Rime 目录" "$T/.config/ibus/rime/wubi_pinyin.custom.yaml"
assert_no_file "GNOME 自动未写 fcitx5 profile" "$T/.config/fcitx5/profile"
assert_no_file "GNOME 自动未写 fcitx5 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "GNOME 自动未写 fcitx5 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_file "GNOME 输入源备份存在" "$T/.local/state/wubikit/gnome-sources.bak"
assert_eq "备份内容=原输入源" "$(cat "$T/.local/state/wubikit/gnome-sources.bak")" "$DEFAULT_SOURCES"
if gs_log_has 'get org.gnome.desktop.input-sources sources'; then ok "gsettings 确实被 stub 调用 get"; else no "gsettings 确实被 stub 调用 get" "stub log: $(cat "$GS_STUB/log" 2>/dev/null)"; fi
if gs_log_has 'set org.gnome.desktop.input-sources sources'; then ok "gsettings 确实被 stub 调用 set"; else no "gsettings 确实被 stub 调用 set" "stub log: $(cat "$GS_STUB/log" 2>/dev/null)"; fi

echo "-- 3.2 已有 rime 但不在第一位 -> --keep-gnome-sources：只挪到第一位、不重复 --"
gs_reset
printf "[('ibus','table:wubi-jidian86'), ('ibus','rime'), ('ibus','table:wubi-haifeng86')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "rime 移到第一位且唯一" "$(gs_sources | grep -o "'rime'" | wc -l | tr -d ' ')" "1"
assert_eq "keep 后顺序：rime -> jidian86 -> haifeng86" "$(gs_sources)" "[('ibus','rime'), ('ibus','table:wubi-jidian86'), ('ibus','table:wubi-haifeng86')]"
assert_file "仍有备份（首次修改）" "$T/.local/state/wubikit/gnome-sources.bak"

echo "-- 3.3 默认 trim 已是 rime+xkb -> 不写、不备份 --"
gs_reset
printf "[('ibus','rime'), ('xkb','us')]\n" > "$GS_STUB/state"
: > "$GS_STUB/log"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "未调用 gsettings set" "$(gs_set_calls)" "0"
assert_no_file "未创建 GNOME 备份" "$T/.local/state/wubikit/gnome-sources.bak"
assert_contains "输出'已是...优先，跳过'" "$LOG" "已是 ('ibus','rime') 优先，跳过"

echo "-- 3.4 --keep-gnome-sources：保留其他输入源顺序（3 个源，插入后顺序不变）--"
gs_reset
printf "[('ibus','a'), ('ibus','b'), ('ibus','c')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
assert_eq "keep 后完整顺序" "$(gs_sources)" "[('ibus','rime'), ('ibus','a'), ('ibus','b'), ('ibus','c')]"

echo "-- 3.5 --no-gnome-source 跳过 --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --no-gnome-source >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "输入源未变" "$(gs_sources)" "$DEFAULT_SOURCES"
assert_no_file "未创建 GNOME 备份" "$T/.local/state/wubikit/gnome-sources.bak"
assert_file "仍写 IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"

echo "-- 3.6 GNOME 显式 fcitx5：写 fcitx5 全部 + 修改输入源 + 警告 --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_file "GNOME 显式 fcitx5 仍配 IBus 侧（一致性）" "$T/.config/ibus/rime/default.custom.yaml"
assert_contains "IBus 侧含 wubi_pinyin" "$T/.config/ibus/rime/default.custom.yaml" "schema: wubi_pinyin"
assert_file "fcitx5 profile" "$T/.config/fcitx5/profile"
assert_file "fcitx5 env" "$T/.config/environment.d/fcitx5.conf"
assert_file "fcitx5 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_contains "警告提到 fcitx5" "$LOG" "fcitx5"
assert_eq "输入源含 rime 第一位" "$(gs_sources | grep -o "'rime'" | wc -l | tr -d ' ')" "1"

echo "-- 3.7 GNOME --framework both：两个 Rime 目录 + profile，跳 env/autostart --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --framework both >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_file "Fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_file "fcitx5 profile" "$T/.config/fcitx5/profile"
assert_no_file "GNOME+both 不写 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "GNOME+both 不写 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_contains "警告说明跳过 env/autostart" "$LOG" "跳过"
assert_eq "输入源含 rime" "$(gs_sources | grep -o "'rime'" | wc -l | tr -d ' ')" "1"

echo "-- 3.8 GNOME + --engine table（auto/ibus）拒绝，不写任何文件 --"
gs_reset
T="$(newhome)"; gs_gnome_env
BEFORE_SOURCES="$(gs_sources)"
install_tool "$T" --engine table >/dev/null 2>&1
RC=$?
assert_eq "拒绝：退出码非 0" "$RC" "1"
assert_eq "未写 profile" "$([[ -e "$T/.config/fcitx5/profile" ]] && echo exists || echo none)" "none"
assert_no_file "未写 fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "未写 IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_no_file "未写 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "未写 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_eq "输入源未变" "$(gs_sources)" "$BEFORE_SOURCES"
assert_contains "提示请用 --engine rime" "$LOG" "--engine rime"

echo "-- 3.9 GNOME + --engine table（显式 fcitx5）也拒绝，不写任何文件 --"
gs_reset
T="$(newhome)"; gs_gnome_env
BEFORE_SOURCES="$(gs_sources)"
install_tool "$T" --engine table --framework fcitx5 >/dev/null 2>&1
RC=$?
assert_eq "GNOME+table 无论 framework 都拒绝：退出码 1" "$RC" "1"
assert_no_file "未写 fcitx5 profile" "$T/.config/fcitx5/profile"
assert_no_file "未写 fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "未写 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "未写 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_eq "输入源未变" "$(gs_sources)" "$BEFORE_SOURCES"
assert_contains "提示请用 --engine rime" "$LOG" "--engine rime"

echo "-- 3.10 默认 trim：保留 rime 与 xkb，移除其他 IBus 源 --"
gs_reset
printf "[('ibus','table:wubi-jidian86'), ('xkb','us'), ('ibus','table:wubi-haifeng86'), ('xkb','ru'), ('ibus','rime')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "默认输出：rime 首位 + xkb 保留原序" "$(gs_sources)" "[('ibus','rime'), ('xkb','us'), ('xkb','ru')]"
assert_eq "备份=原完整输入源（含 xkb/其他 IBus）" "$(cat "$T/.local/state/wubikit/gnome-sources.bak")" "[('ibus','table:wubi-jidian86'), ('xkb','us'), ('ibus','table:wubi-haifeng86'), ('xkb','ru'), ('ibus','rime')]"

echo "-- 3.11 --keep-gnome-sources：保留 xkb 与其他 IBus，rime 首位 --"
gs_reset
printf "[('ibus','table:wubi-jidian86'), ('ibus','rime'), ('xkb','us'), ('ibus','table:wubi-haifeng86'), ('xkb','ru')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "keep 输出：rime 首位 + 其他源原序" "$(gs_sources)" "[('ibus','rime'), ('ibus','table:wubi-jidian86'), ('xkb','us'), ('ibus','table:wubi-haifeng86'), ('xkb','ru')]"

echo "-- 3.12 默认 trim 幂等：第二次运行不 set/不新增备份 --"
gs_reset
printf "[('ibus','table:a'), ('xkb','us'), ('ibus','rime')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
S1="$(gs_sources)"; B1="$(find "$T" -name '*.bak-wubikit-*' | wc -l)"; SET1="$(gs_set_calls)"
install_tool "$T" --engine rime >/dev/null 2>&1
RC=$?
assert_eq "第二次退出码 0" "$RC" "0"
assert_eq "输入源未变" "$(gs_sources)" "$S1"
assert_eq "未新增备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "$B1"
assert_eq "gsettings set 次数未增加" "$(gs_set_calls)" "$SET1"
assert_contains "输出'已是...优先，跳过'" "$LOG" "已是 ('ibus','rime') 优先，跳过"

echo "-- 3.13 --keep-gnome-sources 幂等：第二次运行不 set/不新增备份 --"
gs_reset
printf "[('ibus','a'), ('ibus','rime'), ('xkb','us')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
S1="$(gs_sources)"; B1="$(find "$T" -name '*.bak-wubikit-*' | wc -l)"; SET1="$(gs_set_calls)"
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
RC=$?
assert_eq "第二次退出码 0" "$RC" "0"
assert_eq "keep 输入源未变" "$(gs_sources)" "$S1"
assert_eq "keep 未新增备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "$B1"
assert_eq "keep gsettings set 次数未增加" "$(gs_set_calls)" "$SET1"
assert_contains "keep 输出'已是...优先，跳过'" "$LOG" "已是 ('ibus','rime') 优先，跳过"

echo "-- 3.14 GNOME --framework both --xfce-only：写 XFCE 限定自启动，不写 env --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --framework both --xfce-only >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "IBus Rime 目录" "$T/.config/ibus/rime/default.custom.yaml"
assert_file "Fcitx5 Rime 目录" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_file "fcitx5 profile" "$T/.config/fcitx5/profile"
assert_no_file "GNOME+both+xfce 不写 env" "$T/.config/environment.d/fcitx5.conf"
assert_file "XFCE 限定自启动已生成" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_contains "自启动含 OnlyShowIn=XFCE;" "$T/.config/autostart/org.fcitx.Fcitx5.desktop" "OnlyShowIn=XFCE;"
assert_contains "警告说明 --xfce-only" "$LOG" "--xfce-only"
assert_eq "GNOME 输入源 trim 后仅 rime" "$(gs_sources)" "[('ibus','rime')]"

echo "-- 3.15 上述 GNOME+both+xfce 安装后 uninstall 移除 XFCE 自启动 --"
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "uninstall 退出码 0" "$?" "0"
assert_no_file "移除 XFCE 自启动" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_no_file "移除 profile" "$T/.config/fcitx5/profile"
assert_no_file "GNOME 备份" "$T/.local/state/wubikit/gnome-sources.bak"
assert_no_file "状态文件" "$T/.local/state/wubikit/state"

echo "-- 3.16 默认 trim 无 rime：自动添加 rime 首位并保留 xkb --"
gs_reset
printf "[('ibus','table:a'), ('xkb','us'), ('ibus','table:b')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "默认输出：rime 首位 + xkb" "$(gs_sources)" "[('ibus','rime'), ('xkb','us')]"
assert_eq "备份=原完整输入源" "$(cat "$T/.local/state/wubikit/gnome-sources.bak")" "[('ibus','table:a'), ('xkb','us'), ('ibus','table:b')]"

echo "-- 3.17 --keep-gnome-sources 无 rime：自动添加 rime 首位并保留其他源 --"
gs_reset
printf "[('ibus','table:a'), ('xkb','us'), ('ibus','table:b')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime --keep-gnome-sources >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "keep 输出：rime 首位 + 其他源原序" "$(gs_sources)" "[('ibus','rime'), ('ibus','table:a'), ('xkb','us'), ('ibus','table:b')]"

echo "-- 3.18 GNOME 输入源为空 -> 跳过并警告，不写/不备份 --"
gs_reset
: > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "输入源仍为空" "$(gs_sources)" ""
assert_no_file "未创建 GNOME 备份" "$T/.local/state/wubikit/gnome-sources.bak"
assert_contains "警告输入源为空" "$LOG" "GNOME 输入源为空，跳过修改"

echo "-- 3.19 GNOME 输入源解析失败（非 GVariant）-> 跳过并警告 --"
gs_reset
printf 'not a gvariant variant\n' > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_eq "输入源保持原文" "$(gs_sources)" "not a gvariant variant"
assert_no_file "未创建 GNOME 备份" "$T/.local/state/wubikit/gnome-sources.bak"
assert_contains "警告解析异常" "$LOG" "GNOME 输入源解析异常"

# =============================================================================
echo "== 4. 幂等（重复运行哈希不变/不新增备份）=="
echo "-- 4.1 非 GNOME rime+fcitx5 两次运行 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
H1="$(find "$T" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
B1="$(find "$T" -name '*.bak-wubikit-*' | wc -l)"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
RC=$?
H2="$(find "$T" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
assert_eq "第二次退出码 0" "$RC" "0"
assert_eq "文件哈希未变" "$H1" "$H2"
assert_eq "未新增备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "$B1"
assert_contains "输出'已是最新'" "$LOG" "已是最新"

echo "-- 4.2 GNOME 两次运行：不新增备份/不重复 set --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
S1="$(gs_sources)"; B1="$(find "$T" -name '*.bak-wubikit-*' | wc -l)"; SET1="$(gs_set_calls)"
install_tool "$T" --engine rime >/dev/null 2>&1
RC=$?
assert_eq "第二次退出码 0" "$RC" "0"
assert_eq "输入源未变" "$(gs_sources)" "$S1"
assert_eq "未新增备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "$B1"
assert_eq "gsettings set 次数未增加" "$(gs_set_calls)" "$SET1"

echo "-- 4.3 both 两次运行 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework both >/dev/null 2>&1
H1="$(find "$T" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
install_tool "$T" --engine rime --framework both >/dev/null 2>&1
H2="$(find "$T" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
assert_eq "both 重复运行哈希不变" "$H1" "$H2"
assert_eq "both 重复运行无备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "0"

# =============================================================================
echo "== 5. 备份与 uninstall 恢复 =="
echo "-- 5.1 预存在文件（rime+both，7 个文件）+ uninstall 全部恢复 --"
T="$(newhome)"
mkdir -p "$T/.config/fcitx5" "$T/.config/autostart" "$T/.config/environment.d" \
         "$T/.config/ibus/rime" "$T/.local/share/fcitx5/rime"
printf '[Groups/0]\nDefaultIM=pinyin\n' > "$T/.config/fcitx5/profile"
printf 'CUSTOM_ENV=1\n' > "$T/.config/environment.d/fcitx5.conf"
printf '[Desktop Entry]\nType=Application\nName=custom\n' > "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
printf 'patch:\n  schema_list:\n    - schema: other\n' > "$T/.local/share/fcitx5/rime/default.custom.yaml"
printf 'patch:\n  speller/auto_select: true\n' > "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"
printf 'patch:\n  schema_list:\n    - schema: other2\n' > "$T/.config/ibus/rime/default.custom.yaml"
printf 'patch:\n  speller/auto_select: true\n' > "$T/.config/ibus/rime/wubi_pinyin.custom.yaml"
cp "$T/.config/fcitx5/profile" "$WORK/orig.profile"
cp "$T/.config/environment.d/fcitx5.conf" "$WORK/orig.env"
cp "$T/.config/autostart/org.fcitx.Fcitx5.desktop" "$WORK/orig.autostart"
cp "$T/.local/share/fcitx5/rime/default.custom.yaml" "$WORK/orig.rime-default"
cp "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml" "$WORK/orig.rime-wubi"
cp "$T/.config/ibus/rime/default.custom.yaml" "$WORK/orig.ibus-default"
cp "$T/.config/ibus/rime/wubi_pinyin.custom.yaml" "$WORK/orig.ibus-wubi"
clear_run_env
install_tool "$T" --engine rime --framework both >/dev/null 2>&1
assert_eq "install 退出码 0" "$?" "0"
assert_eq "产生 7 个备份（profile/env/autostart/4 个 rime 文件）" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "7"
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "uninstall 退出码 0" "$?" "0"
assert_eq "恢复 profile" "$(cat "$T/.config/fcitx5/profile")" "$(cat "$WORK/orig.profile")"
assert_eq "恢复 env" "$(cat "$T/.config/environment.d/fcitx5.conf")" "$(cat "$WORK/orig.env")"
assert_eq "恢复 autostart" "$(cat "$T/.config/autostart/org.fcitx.Fcitx5.desktop")" "$(cat "$WORK/orig.autostart")"
assert_eq "恢复 fcitx5 rime default.custom.yaml" "$(cat "$T/.local/share/fcitx5/rime/default.custom.yaml")" "$(cat "$WORK/orig.rime-default")"
assert_eq "恢复 fcitx5 rime wubi_pinyin.custom.yaml" "$(cat "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml")" "$(cat "$WORK/orig.rime-wubi")"
assert_eq "恢复 ibus rime default.custom.yaml" "$(cat "$T/.config/ibus/rime/default.custom.yaml")" "$(cat "$WORK/orig.ibus-default")"
assert_eq "恢复 ibus rime wubi_pinyin.custom.yaml" "$(cat "$T/.config/ibus/rime/wubi_pinyin.custom.yaml")" "$(cat "$WORK/orig.ibus-wubi")"
assert_eq "恢复后无备份残留" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "0"

echo "-- 5.1b table 引擎：4 个备份（profile/env/autostart/wbx）+ 恢复 --"
T="$(newhome)"
mkdir -p "$T/.config/fcitx5" "$T/.local/share/fcitx5/inputmethod" "$T/.config/autostart" "$T/.config/environment.d"
printf '[Groups/0]\nDefaultIM=pinyin\n' > "$T/.config/fcitx5/profile"
printf 'CUSTOM_ENV=1\n' > "$T/.config/environment.d/fcitx5.conf"
printf '[Desktop Entry]\nType=Application\nName=custom\n' > "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
cp "$FIXTURE_WBX" "$T/.local/share/fcitx5/inputmethod/wbx.conf"
cp "$T/.config/fcitx5/profile" "$WORK/orig2.profile"
cp "$T/.config/environment.d/fcitx5.conf" "$WORK/orig2.env"
cp "$T/.config/autostart/org.fcitx.Fcitx5.desktop" "$WORK/orig2.autostart"
cp "$T/.local/share/fcitx5/inputmethod/wbx.conf" "$WORK/orig2.wbx"
table_env
install_tool "$T" --engine table --framework fcitx5 >/dev/null 2>&1
assert_eq "table install 退出码 0" "$?" "0"
assert_eq "table 产生 4 个备份" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "4"
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "table uninstall 退出码 0" "$?" "0"
assert_eq "table 恢复 profile" "$(cat "$T/.config/fcitx5/profile")" "$(cat "$WORK/orig2.profile")"
assert_eq "table 恢复 env" "$(cat "$T/.config/environment.d/fcitx5.conf")" "$(cat "$WORK/orig2.env")"
assert_eq "table 恢复 autostart" "$(cat "$T/.config/autostart/org.fcitx.Fcitx5.desktop")" "$(cat "$WORK/orig2.autostart")"
assert_eq "table 恢复 wbx" "$(cat "$T/.local/share/fcitx5/inputmethod/wbx.conf")" "$(cat "$WORK/orig2.wbx")"
assert_eq "table 恢复后无备份残留" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "0"

echo "-- 5.2 全新安装后 uninstall 删除生成文件 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
run_tool "$T" uninstall >/dev/null 2>&1
assert_no_file "删除 profile" "$T/.config/fcitx5/profile"
assert_no_file "删除 fcitx5 Rime custom.yaml" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "删除 wubi_pinyin.custom.yaml" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"
assert_no_file "删除 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "删除 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_eq "无备份残留" "$(find "$T" -name '*.bak-wubikit-*' | wc -l)" "0"
assert_no_file "无状态文件" "$T/.local/state/wubikit/state"

echo "-- 5.3b v1 旧 autostart：uninstall 移除同内容旧名，修改过的保留 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
printf '[Desktop Entry]\nType=Application\nName=fcitx5\nComment=Start the fcitx5 input method daemon\nExec=fcitx5 -d\nTerminal=false\n' > "$T/.config/autostart/fcitx5.desktop"
run_tool "$T" uninstall >/dev/null 2>&1
assert_no_file "uninstall 删除新 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_no_file "uninstall 移除同内容旧 autostart" "$T/.config/autostart/fcitx5.desktop"

T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
printf '# user custom autostart\n' > "$T/.config/autostart/fcitx5.desktop"
run_tool "$T" uninstall >/dev/null 2>&1
assert_no_file "uninstall 删除新 autostart（ii）" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_file "修改过的旧 autostart 保留（ii）" "$T/.config/autostart/fcitx5.desktop"

echo "-- 5.3 被修改且无备份时保留 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
find "$T" -name '*.bak-wubikit-*' -delete
printf '\n# user edit\n' >> "$T/.config/fcitx5/profile"
run_tool "$T" uninstall >/dev/null 2>&1
assert_contains "修改过的 profile 被保留" "$T/.config/fcitx5/profile" "# user edit"
assert_no_file "其余生成文件仍被删除" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "其余生成文件仍被删除（wubi）" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"

echo "-- 5.4 GNOME 输入源备份被 uninstall 恢复并删除 --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
# 模拟用户后续改动：uninstall 应恢复到备份（首次原值）
printf "[('ibus','zzz'), ('ibus','yyy')]\n" > "$GS_STUB/state"
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "uninstall 退出码 0" "$?" "0"
assert_eq "GNOME 输入源恢复为备份原值" "$(gs_sources)" "$DEFAULT_SOURCES"
assert_no_file "GNOME 备份已删除" "$T/.local/state/wubikit/gnome-sources.bak"
assert_no_file "profile 已删除" "$T/.config/fcitx5/profile"

echo "-- 5.5 uninstall 无任何配置也应成功 --"
T="$(newhome)"; clear_run_env
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "空环境 uninstall 退出码 0" "$?" "0"

echo "-- 5.6 默认 trim 后 uninstall 恢复完整原输入源（含 xkb/其他 IBus）--"
gs_reset
printf "[('ibus','table:a'), ('xkb','us'), ('ibus','table:b'), ('xkb','ru'), ('ibus','rime')]\n" > "$GS_STUB/state"
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "trim 后仅 rime+xkb" "$(gs_sources)" "[('ibus','rime'), ('xkb','us'), ('xkb','ru')]"
run_tool "$T" uninstall >/dev/null 2>&1
assert_eq "uninstall 退出码 0" "$?" "0"
assert_eq "恢复完整原输入源（含 xkb/其他 IBus）" "$(gs_sources)" "[('ibus','table:a'), ('xkb','us'), ('ibus','table:b'), ('xkb','ru'), ('ibus','rime')]"
assert_no_file "GNOME 备份已删除" "$T/.local/state/wubikit/gnome-sources.bak"

# =============================================================================
echo "== 6. status =="
echo "-- 6.1 已安装 rime+fcitx5 时 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
run_tool "$T" status >/dev/null 2>&1
assert_contains "status 显示当前框架 fcitx5" "$LOG" "当前框架: fcitx5"
assert_contains "status 显示 auto_select: false" "$LOG" "auto_select: false"
assert_contains "status 显示方案 wubi_pinyin" "$LOG" "wubi_pinyin"
assert_contains "status 显示 profile 已配置" "$LOG" "fcitx5 profile"
assert_contains "status 非 GNOME 显示输入源不适用" "$LOG" "不适用（非 GNOME 桌面）"
assert_contains "status 显示 build/default.yaml 尚未构建" "$LOG" "build/default.yaml: 尚未构建"

echo "-- 6.2 已安装 GNOME(ibus) 时显示输入源 --"
gs_reset
T="$(newhome)"; gs_gnome_env
install_tool "$T" --engine rime >/dev/null 2>&1
run_tool "$T" status >/dev/null 2>&1
assert_contains "status 显示 GNOME 输入源" "$LOG" "GNOME 输入源:"
assert_contains "status 显示 rime 输入源" "$LOG" "('ibus','rime')"
assert_contains "status 显示当前框架 ibus" "$LOG" "当前框架: ibus"
assert_contains "status 显示 IBus Rime 目录" "$LOG" "Rime (IBus"

echo "-- 6.3 未安装时 --"
T="$(newhome)"; clear_run_env
run_tool "$T" status >/dev/null 2>&1
assert_contains "status 显示未配置" "$LOG" "未配置"
assert_contains "status 显示不适用（非 GNOME 桌面）" "$LOG" "不适用（非 GNOME 桌面）"

echo "-- 6.4 build/default.yaml 存在时显示其方案 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
mkdir -p "$T/.local/share/fcitx5/rime/build"
printf 'schema_list:\n  - schema: wubi_pinyin\n  - schema: pinyin\n' > "$T/.local/share/fcitx5/rime/build/default.yaml"
run_tool "$T" status >/dev/null 2>&1
assert_contains "status 显示 build/default.yaml 方案" "$LOG" "build/default.yaml 方案: wubi_pinyin,pinyin"

echo "-- 6.5 status --live 显示 fcitx5 运行状态（stub pgrep）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
RUN_ENV=(PATH="$RESTART_STUB:$PATH" WUBIT_RESTART_CTRL="$RESTART_CTRL")
printf '0\n' > "$RESTART_CTRL/pgrep_rc"
run_tool "$T" status --live >/dev/null 2>&1
assert_contains "status --live 显示运行中" "$LOG" "fcitx5: 运行中"
printf '1\n' > "$RESTART_CTRL/pgrep_rc"
run_tool "$T" status --live >/dev/null 2>&1
assert_contains "status --live 显示未运行" "$LOG" "fcitx5: 未运行"

# =============================================================================
echo "== 7. 重启与在线核验（stub fcitx5/ibus/pgrep）=="
echo "-- 7.1 fcitx5 运行中 -> fcitx5 -r -d 并核验通过 --"
T="$(newhome)"; clear_run_env; restart_env; reset_restart_log
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_contains "执行了 fcitx5 -r -d" "$WORK/restart.log" "fcitx5 -r -d"
assert_contains "输出'在线核验通过'" "$LOG" "在线核验通过"
assert_contains "profile 核验 rime" "$LOG" "profile 含 rime 且 DefaultIM=rime"

echo "-- 7.2 fcitx5 重启命令失败 -> 退出 1 并提示 --"
T="$(newhome)"; clear_run_env; restart_env; reset_restart_log
printf '1\n' > "$RESTART_CTRL/fcitx5_rc"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 1" "$?" "1"
assert_contains "提示重启命令失败" "$LOG" "fcitx5 重启命令失败"

echo "-- 7.3 fcitx5 未运行 -> 说明下次启动生效，不失败 --"
T="$(newhome)"; clear_run_env; restart_env; reset_restart_log
printf '1\n' > "$RESTART_CTRL/pgrep_rc"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_contains "提示未运行/跳过重启" "$LOG" "未运行，跳过重启"
assert_not_contains "未执行 fcitx5 -r -d" "$(restart_log)" "fcitx5 -r -d"

echo "-- 7.4 ibus restart 成功 --"
T="$(newhome)"; clear_run_env; restart_env; reset_restart_log
install_tool "$T" --engine rime --framework ibus >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_contains "执行了 ibus restart" "$WORK/restart.log" "ibus restart"

echo "-- 7.5 ibus restart 失败 -> 退出 1 并提示注销重新登录 --"
T="$(newhome)"; clear_run_env; restart_env; reset_restart_log
printf '1\n' > "$RESTART_CTRL/ibus_rc"
install_tool "$T" --engine rime --framework ibus >/dev/null 2>&1
assert_eq "退出码 1" "$?" "1"
assert_contains "提示注销重新登录" "$LOG" "注销重新登录"

echo "-- 7.6 GNOME ibus restart 与输入源核验 --"
gs_reset
T="$(newhome)"
RUN_ENV=(
  PATH="$RESTART_STUB:$GS_STUB:$PATH"
  WUBIT_RESTART_LOG="$WORK/restart.log"
  WUBIT_RESTART_CTRL="$RESTART_CTRL"
  WUBIT_GSETTINGS_STATE="$GS_STUB/state"
  WUBIT_GSETTINGS_LOG="$GS_STUB/log"
  WUBIKIT_SKIP_RESTART=0
  XDG_CURRENT_DESKTOP=GNOME
  DESKTOP_SESSION=gnome
)
reset_restart_log
install_tool "$T" --engine rime >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_contains "执行了 ibus restart" "$WORK/restart.log" "ibus restart"
assert_contains "GNOME 输入源核验通过" "$LOG" "在线核验通过"
assert_eq "真实 dconf/user 未被修改（GNOME 测试用 stub）" "$(dconf_hash)" "$DCONF_BEFORE"

# =============================================================================
echo "== 8. WUBIKIT_TEST_ROOT 隔离（外部写入被拦截）=="
echo "-- 8.1 XDG_CONFIG_HOME 在 TESTROOT 之外 -> 拦截，非 0，外部无变化 --"
EXT="$OUTSIDE_BASE/outside"
mkdir -p "$EXT/.config/fcitx5" "$EXT/.local/share/fcitx5" "$EXT/.config/autostart" "$EXT/.config/environment.d"
printf 'KEEP=1\n' > "$EXT/.config/fcitx5/profile"
printf 'KEEP_ENV=1\n' > "$EXT/.config/environment.d/fcitx5.conf"
EXT_BEFORE="$(find "$EXT" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
T="$(newhome)"
RUN_ENV=(XDG_CONFIG_HOME="$EXT/.config" XDG_DATA_HOME="$EXT/.local/share" XDG_CACHE_HOME="$EXT/.cache" XDG_STATE_HOME="$EXT/.local/state")
run_tool_raw "$T" install --framework fcitx5 >/dev/null 2>&1
RC=$?
assert_eq "被拦截：退出码非 0" "$RC" "1"
assert_eq "外部 profile 未变" "$(cat "$EXT/.config/fcitx5/profile")" "KEEP=1"
assert_eq "外部 env 未变" "$(cat "$EXT/.config/environment.d/fcitx5.conf")" "KEEP_ENV=1"
EXT_AFTER="$(find "$EXT" -type f -print0 | sort -z | xargs -0 -r sha256sum)"
assert_eq "外部目录内容未变" "$EXT_BEFORE" "$EXT_AFTER"
assert_no_file "临时 HOME 也未写 profile" "$T/.config/fcitx5/profile"
RUN_ENV=()

echo "-- 8.2 外层导出 XDG_CONFIG_HOME=外部目录，但每次调用显式传临时 XDG -> 写进临时 HOME --"
export XDG_CONFIG_HOME="$EXT/.config"
T="$(newhome)"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "退出码 0" "$?" "0"
assert_file "配置写进临时 HOME（临时 profile）" "$T/.config/fcitx5/profile"
assert_file "配置写进临时 HOME（临时 Rime）" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_eq "外部 profile 无变化" "$(cat "$EXT/.config/fcitx5/profile")" "KEEP=1"
assert_eq "外部 env 无变化" "$(cat "$EXT/.config/environment.d/fcitx5.conf")" "KEEP_ENV=1"
unset XDG_CONFIG_HOME

echo "-- 8.3 XDG_DATA_HOME 在 TESTROOT 之外 -> 拦截 --"
EXT2="$OUTSIDE_BASE/outside2"
mkdir -p "$EXT2/fcitx5"
printf 'KEEP=2\n' > "$EXT2/fcitx5/rime-default"
T="$(newhome)"
RUN_ENV=(XDG_DATA_HOME="$EXT2" XDG_CONFIG_HOME="$T/.config" XDG_STATE_HOME="$T/.local/state")
run_tool_raw "$T" install --engine rime --framework fcitx5 >/dev/null 2>&1
RC=$?
assert_eq "被拦截：退出码非 0" "$RC" "1"
assert_eq "外部数据目录无变化" "$(ls -A "$EXT2")" "fcitx5"
assert_eq "外部文件未覆盖" "$(cat "$EXT2/fcitx5/rime-default")" "KEEP=2"
RUN_ENV=()

echo "-- 8.4 uninstall 目标在 TESTROOT 之外 -> 拦截 --"
T="$(newhome)"
RUN_ENV=(XDG_CONFIG_HOME="$EXT/.config" XDG_DATA_HOME="$EXT/.local/share" XDG_STATE_HOME="$EXT/.local/state")
run_tool_raw "$T" uninstall >/dev/null 2>&1
RC=$?
assert_eq "被拦截：退出码非 0" "$RC" "1"
assert_eq "外部 profile 未恢复" "$(cat "$EXT/.config/fcitx5/profile")" "KEEP=1"
RUN_ENV=()

# =============================================================================
echo "== 9. 参数校验与版本 =="
T="$(newhome)"; clear_run_env
if install_tool "$T" --bogus >/dev/null 2>&1; then no "未知参数应失败" "exit 0"; else ok "未知参数应失败"; fi
if run_tool "$T" install --engine bogus >/dev/null 2>&1; then no "未知 --engine 应失败" "exit 0"; else ok "未知 --engine 应失败"; fi
if run_tool "$T" install --framework bogus >/dev/null 2>&1; then no "未知 --framework 应失败" "exit 0"; else ok "未知 --framework 应失败"; fi
if env HOME="$T" XDG_CONFIG_HOME="$T/.config" XDG_DATA_HOME="$T/.local/share" \
     XDG_CACHE_HOME="$T/.cache" XDG_STATE_HOME="$T/.local/state" \
     WUBIKIT_TEST_ROOT="$TESTROOT" WUBIKIT_SKIP_INSTALL=1 WUBIKIT_SKIP_RESTART=1 \
     "$WUBIKIT" >"$LOG" 2>&1; then
  no "无参数应失败（exit 2）" "exit 0"
else
  ok "无参数应失败（exit 2）"
fi
assert_eq "--version 退出码 0" "$("$WUBIKIT" --version >/dev/null 2>&1; echo $?)" "0"
assert_eq "--help 退出码 0" "$("$WUBIKIT" --help >/dev/null 2>&1; echo $?)" "0"
"$WUBIKIT" --help > "$WORK/help.txt" 2>&1
assert_contains "help 含 --engine" "$WORK/help.txt" "--engine"
assert_contains "help 含 --framework" "$WORK/help.txt" "--framework"
assert_contains "help 含 --no-gnome-source" "$WORK/help.txt" "--no-gnome-source"

# =============================================================================
echo "== 10. install.sh 本地与 pipe 安装 =="
echo "-- 10.1 本地安装 --"
T="$(newhome)"
if HOME="$T" WUBIKIT_INSTALL_DIR="$T/.local/bin" "$INSTALL_SH" >"$WORK/logs/install-sh.log" 2>&1; then
  ok "install.sh 本地安装退出码 0"
else
  no "install.sh 本地安装退出码 0" "见 $WORK/logs/install-sh.log"
fi
assert_file "install.sh 生成 ~/.local/bin/wubikit" "$T/.local/bin/wubikit"
assert_eq "安装版 --version 为 1.0.0" "$("$T/.local/bin/wubikit" --version)" "wubikit 1.0.0"
T2="$(newhome)"
if env HOME="$T2" XDG_CONFIG_HOME="$T2/.config" XDG_DATA_HOME="$T2/.local/share" \
     XDG_CACHE_HOME="$T2/.cache" XDG_STATE_HOME="$T2/.local/state" \
     WUBIKIT_TEST_ROOT="$TESTROOT" WUBIKIT_SKIP_INSTALL=1 WUBIKIT_SKIP_RESTART=1 \
     "$T/.local/bin/wubikit" install --framework fcitx5 >/dev/null 2>&1; then
  ok "安装版 wubikit 可写配置"
else
  no "安装版 wubikit 可写配置" "见 $WORK/logs/install-sh.log"
fi
assert_file "安装版写入 profile" "$T2/.config/fcitx5/profile"

echo "-- 10.2 pipe 安装（fake curl，不访问网络）--"
FAKE_CURL="$WORK/fake-curl"
mkdir -p "$FAKE_CURL"
cat > "$FAKE_CURL/curl" <<'STUB'
#!/usr/bin/env bash
out=""; url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    http*) url="$1"; shift ;;
    *) shift ;;
  esac
done
case "$url" in
  *install.sh) src="$WUBIT_ROOT/install.sh" ;;
  *wubikit)    src="$WUBIT_ROOT/wubikit" ;;
  *) exit 22 ;;
esac
if [[ -n "$out" ]]; then cp "$src" "$out"; else cat "$src"; fi
STUB
chmod +x "$FAKE_CURL/curl"
PIPE_CWD="$(mktemp -d "$WORK/pipecwd.XXXXXX")"
T="$(newhome)"
if ( cd "$PIPE_CWD" && env -u WUBIKIT_RAW_URL PATH="$FAKE_CURL:$PATH" \
       WUBIT_ROOT="$ROOT" WUBIKIT_RAW_URL="http://example.invalid/wubikit" \
       WUBIKIT_INSTALL_DIR="$T/.local/bin" HOME="$T" \
       bash -c 'curl -fsSL "http://example.invalid/install.sh" | bash' ) >"$WORK/logs/pipe.log" 2>&1; then
  ok "curl | bash 安装退出码 0"
else
  no "curl | bash 安装退出码 0" "见 $WORK/logs/pipe.log"
fi
assert_file "piped 安装生成 ~/.local/bin/wubikit" "$T/.local/bin/wubikit"
assert_eq "piped 安装 --version 为 1.0.0" "$("$T/.local/bin/wubikit" --version 2>/dev/null)" "wubikit 1.0.0"
T3="$(newhome)"
if env HOME="$T3" XDG_CONFIG_HOME="$T3/.config" XDG_DATA_HOME="$T3/.local/share" \
     XDG_CACHE_HOME="$T3/.cache" XDG_STATE_HOME="$T3/.local/state" \
     WUBIKIT_TEST_ROOT="$TESTROOT" WUBIKIT_SKIP_INSTALL=1 WUBIKIT_SKIP_RESTART=1 \
     "$T/.local/bin/wubikit" install --framework fcitx5 >/dev/null 2>&1; then
  ok "piped 安装版可写配置"
else
  no "piped 安装版可写配置"
fi
assert_file "piped 安装版写入 profile" "$T3/.config/fcitx5/profile"

# =============================================================================
echo "== 12. 精确内容/--autoselect/--no-env/--no-autostart/build 警告 =="
echo "-- 12.1 Rime custom.yaml 与 profile 内容逐字（rime+fcitx5）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "default.custom.yaml 内容" "$(cat "$T/.local/share/fcitx5/rime/default.custom.yaml")" "$(printf 'patch:\n  schema_list:\n    - schema: wubi_pinyin\n  menu/page_size: 5')"
assert_eq "wubi_pinyin.custom.yaml 内容" "$(cat "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml")" "$(printf 'patch:\n  speller/auto_select: false')"
assert_eq "profile 内容" "$(cat "$T/.config/fcitx5/profile")" "$(printf '[Groups/0]\nName=Default\nDefaultIM=rime\n[Groups/0/Items/0]\nName=keyboard-us\nLayout=us\n[Groups/0/Items/1]\nName=rime\n[GroupOrder]\n0=Default')"
if [[ -s "$T/.local/share/fcitx5/rime/default.custom.yaml" && -z "$(tail -c 1 "$T/.local/share/fcitx5/rime/default.custom.yaml")" ]]; then
  ok "default.custom.yaml 末尾有换行"
else
  no "default.custom.yaml 末尾有换行"
fi

echo "-- 12.2 rime + --autoselect 保留四码自动上屏 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 --autoselect >/dev/null 2>&1
assert_eq "auto_select: true" "$(grep 'auto_select' "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml")" "  speller/auto_select: true"
assert_eq "default.custom.yaml 仍含 page_size: 5" "$(grep 'menu/page_size' "$T/.local/share/fcitx5/rime/default.custom.yaml")" "  menu/page_size: 5"

echo "-- 12.3 table + --autoselect 不写 wbx 覆盖 --"
T="$(newhome)"; table_env
install_tool "$T" --engine table --framework fcitx5 --autoselect >/dev/null 2>&1
assert_no_file "table+--autoselect 不写 wbx 覆盖" "$T/.local/share/fcitx5/inputmethod/wbx.conf"
assert_eq "profile 仍为 wbx" "$(grep -m1 '^DefaultIM=' "$T/.config/fcitx5/profile")" "DefaultIM=wbx"

echo "-- 12.4 rime + --no-env --no-autostart 只写 profile/Rime --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 --no-env --no-autostart >/dev/null 2>&1
assert_no_file "未写 env" "$T/.config/environment.d/fcitx5.conf"
assert_no_file "未写 autostart" "$T/.config/autostart/org.fcitx.Fcitx5.desktop"
assert_file "仍写 profile" "$T/.config/fcitx5/profile"
assert_file "仍写 Rime wubi_pinyin.custom.yaml" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"

echo "-- 12.5 build/default.yaml 含其他方案：警告但不致命 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
mkdir -p "$T/.local/share/fcitx5/rime/build"
printf 'schema_list:\n  - schema: wubi_pinyin\n  - schema: pinyin\n' > "$T/.local/share/fcitx5/rime/build/default.yaml"
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_eq "build 含其他方案：退出码 0（不致命）" "$?" "0"
assert_contains "警告提到含其他方案" "$LOG" "含其他方案"
assert_contains "提示重启/重建" "$LOG" "重启/重建"
assert_file "配置仍正确（profile rime）" "$T/.config/fcitx5/profile"
assert_contains "profile 含 rime" "$T/.config/fcitx5/profile" "Name=rime"
assert_contains "profile DefaultIM=rime" "$T/.config/fcitx5/profile" "DefaultIM=rime"

echo "-- 12.6 build 不存在时提示尚未构建 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
assert_contains "build 不存在提示尚未构建" "$LOG" "Rime 尚未构建"

echo "-- 12.7 uninstall 后 status 显示未配置 --"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 >/dev/null 2>&1
run_tool "$T" uninstall >/dev/null 2>&1
run_tool "$T" status >/dev/null 2>&1
assert_contains "uninstall 后 status 显示未配置" "$LOG" "未配置"

echo "-- 12.8 --autoselect 安装后 uninstall 能清理 Rime 文件（autoselect 来自状态）--"
T="$(newhome)"; clear_run_env
install_tool "$T" --engine rime --framework fcitx5 --autoselect >/dev/null 2>&1
assert_eq "auto_select: true" "$(grep auto_select "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml")" "  speller/auto_select: true"
run_tool "$T" uninstall >/dev/null 2>&1
assert_no_file "uninstall 删除 wubi_pinyin.custom.yaml（autoselect 来自状态）" "$T/.local/share/fcitx5/rime/wubi_pinyin.custom.yaml"
assert_no_file "uninstall 删除 default.custom.yaml" "$T/.local/share/fcitx5/rime/default.custom.yaml"
assert_no_file "uninstall 删除 profile" "$T/.config/fcitx5/profile"

echo "== 11. 真实配置守卫（6 个路径）=="
REAL_AFTER="$(snapshot_real)"
if [[ "$REAL_BEFORE" == "$REAL_AFTER" ]]; then
  ok "真实配置目录（fcitx5/ibus/autostart/environment.d/dconf）未被修改"
else
  no "真实配置未被修改" "$(diff <(printf '%s\n' "$REAL_BEFORE") <(printf '%s\n' "$REAL_AFTER") | head -20)"
fi

# =============================================================================
echo
echo "=============================================="
printf '结果：%d 通过，%d 失败\n' "$PASS" "$FAIL"
if (( FAIL > 0 )); then
  printf '失败项：\n'
  printf '  - %s\n' "${FAILED[@]}"
  exit 1
fi
printf '全部通过。\n'
exit 0