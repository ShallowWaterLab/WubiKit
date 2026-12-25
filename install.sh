#!/usr/bin/env bash
#
# WubiKit 安装脚本
#   本地运行： ./install.sh
#   远程安装： curl -fsSL https://raw.githubusercontent.com/ShallowWaterLab/WubiKit/main/install.sh | bash
#
# 把 wubikit 安装到 ~/.local/bin/wubikit（不改系统文件，不需要管理员权限）。
#
set -euo pipefail

PROG="wubikit"
INSTALL_DIR="${HOME}/.local/bin"
DEFAULT_RAW_URL="https://raw.githubusercontent.com/ShallowWaterLab/WubiKit/main/wubikit"
RAW_URL="${WUBIKIT_RAW_URL:-$DEFAULT_RAW_URL}"

TMP_FILE=""

cleanup() {
  if [[ -n "$TMP_FILE" ]]; then
    rm -f -- "$TMP_FILE"
  fi
}
trap cleanup EXIT

info() { printf 'install.sh: %s\n' "$*"; }
die()  { printf 'install.sh: 错误: %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
  case "$arg" in
    -h|--help)
      cat <<'EOF'
WubiKit 安装脚本

用法:
  ./install.sh                                  安装本目录的 wubikit 到 ~/.local/bin
  curl -fsSL .../install.sh | bash              远程安装（从 GitHub raw 下载 wubikit）
  WUBIKIT_RAW_URL=<url> ./install.sh            指定 wubikit 下载地址（测试用）

环境变量:
  WUBIKIT_RAW_URL   wubikit 的下载地址
  WUBIKIT_INSTALL_DIR   安装目录（默认 ~/.local/bin）
EOF
      exit 0
      ;;
    *)
      die "不认识的参数：$arg（使用 --help 查看用法）"
      ;;
  esac
done

# 本地副本优先（源码运行 / 开发测试）；通过管道安装时取不到，改为远程下载。
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)" || SCRIPT_DIR=""
fi

SRC=""
if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/wubikit" ]]; then
  SRC="${SCRIPT_DIR}/wubikit"
  info "使用本地 wubikit：$SRC"
else
  command -v curl >/dev/null 2>&1 || die "需要 curl 来下载 ${PROG}"
  TMP_FILE="$(mktemp)" || die "无法创建临时文件"
  info "正在下载：$RAW_URL"
  curl -fsSL "$RAW_URL" -o "$TMP_FILE" || die "下载失败：$RAW_URL"
  SRC="$TMP_FILE"
fi

[[ -f "$SRC" ]] || die "找不到 wubikit 源文件：$SRC"
bash -n "$SRC" || die "源文件语法检查失败：$SRC"

INSTALL_DIR="${WUBIKIT_INSTALL_DIR:-$INSTALL_DIR}"
mkdir -p -- "$INSTALL_DIR" || die "无法创建目录：$INSTALL_DIR"
install -m 755 -- "$SRC" "${INSTALL_DIR}/${PROG}" || die "安装失败：${INSTALL_DIR}/${PROG}"

info "已安装到 ${INSTALL_DIR}/${PROG}"
"${INSTALL_DIR}/${PROG}" --version || true

case ":${PATH}:" in
  *":${INSTALL_DIR}:"*) ;;
  *)
    info "提示：${INSTALL_DIR} 不在 PATH，请添加（写进 ~/.profile 或 ~/.bashrc）："
    info "  export PATH=\"${INSTALL_DIR}:\$PATH\""
    ;;
esac

info "完成。现在运行：wubikit install"