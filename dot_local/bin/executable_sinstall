#!/usr/bin/env bash
#=====================================================================
# sing-box 一键安装脚本 —— 国内网络环境适配
#
# 发布源:
#   refind    reF1nd/sing-box-releases   (默认, 上游构建)
#   michongs  MiChongs/sing-box          (第三方分支, 目标架构更全)
#
# 用法:
#   sudo bash install.sh                          # 交互菜单：安装/升级、卸载、退出
#   sudo bash install.sh --source michongs        # 指定源
#   sudo bash install.sh <版本号> --source michongs
#   sudo bash install.sh --version <tag>          # 指定版本（含 beta/alpha）
#   sudo bash install.sh uninstall                # 卸载（备份配置，删除二进制/单元/工作目录）
#   sudo bash install.sh uninstall --purge        # 卸载并删除配置备份
#=====================================================================

set -o errexit
set -o nounset
set -o pipefail

#---------------------- 可配置项 ----------------------
INSTALL_BIN="/usr/local/bin/sing-box"
CONFIG_DIR="/etc/sing-box"
WORK_DIR="/var/lib/sing-box"
SERVICE_NAME="sing-box"
UNIT_FILE="/etc/systemd/system/${SERVICE_NAME}.service"

DEFAULT_SOURCE="refind"

# 发布源表: 名字 -> GitHub 仓库
declare -A SOURCE_REPO=(
  [refind]="reF1nd/sing-box-releases"
  [michongs]="MiChongs/sing-box"
)
SOURCE_ORDER=(refind michongs)

SOURCE=""
REPO_FULL=""

# GitHub 加速镜像（第一个空串代表先尝试直连；公共镜像易失效请按需增删）
GH_PROXIES=(
  ""
  "https://ghfast.top/"
  "https://gh-proxy.com/"
  "https://github.moeyy.xyz/"
)

# 临时文件（全局声明，EXIT trap 依赖；set -u 下必须有初值）
PKG=""
PKG_PART=""
EXTRACT_DIR=""
NEW_BIN=""
CURL_ERR=""
INSTALL_TMP=""
UNIT_TMP=""
OLD_BIN=""
OLD_UNIT=""
PURGE=0

#---------------------- 基础函数 ----------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
if [[ ! -t 1 ]]; then RED=''; GREEN=''; YELLOW=''; NC=''; fi
log_info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_err()   { echo -e "${RED}[ERROR]${NC} $*"; }
die()       { log_err "$*"; exit 1; }

cleanup() {
  local f
  for f in "${PKG:-}" "${PKG_PART:-}" "${CURL_ERR:-}" "${INSTALL_TMP:-}" "${UNIT_TMP:-}"; do
    [[ -n $f && -f $f ]] && rm -f "$f"
  done
  [[ -n "${EXTRACT_DIR:-}" && -d "${EXTRACT_DIR}" ]] && rm -rf "$EXTRACT_DIR"
  return 0
}
trap cleanup EXIT
# 中断时也要走 EXIT 清理，避免留下 .part 残包
trap 'exit 130' INT
trap 'exit 143' TERM HUP

usage() {
  cat <<EOF
用法:
  sudo bash $0                      交互菜单（安装/升级、卸载、退出）
  sudo bash $0 [选项] [install|uninstall|<版本号>]

  install                         安装或升级（默认动作）
  uninstall [--purge]             卸载：停止并禁用服务，删除二进制、unit 与 ${WORK_DIR}，
                                  配置目录移动到 ${CONFIG_DIR}.bak.<时间>；--purge 连同历史配置备份一起删除
  --source, -s <refind|michongs>  选择发布源（省略时：终端内交互选择，非终端用 ${DEFAULT_SOURCE}）
  --version, -v <tag>             指定版本号，如 v1.15.0-beta.6-reF1nd（省略时：终端内交互选择稳定版/测试版，非终端用最新稳定版）
  -h, --help                      显示本帮助
EOF
}

ensure_systemd() {
  command -v systemctl >/dev/null || die "未找到 systemctl，本脚本依赖 systemd"
  [[ -d /run/systemd/system ]] || die "systemd 未运行（/run/systemd/system 不存在），无法管理服务"
}

ensure_deps() {
  local pkg mgr=""
  if command -v apt-get >/dev/null; then mgr="apt-get";
  elif command -v dnf >/dev/null;    then mgr="dnf";
  elif command -v yum >/dev/null;    then mgr="yum";
  elif command -v pacman >/dev/null; then mgr="pacman";
  elif command -v apk >/dev/null;    then mgr="apk"; fi
  for pkg in curl tar; do
    command -v "$pkg" >/dev/null || {
      [[ -n $mgr ]] || die "缺少 $pkg 且未识别包管理器，请手动安装"
      log_info "正在安装依赖: $pkg ..."
      case $mgr in
        apt-get) DEBIAN_FRONTEND=noninteractive apt-get update -qq && apt-get install -y -qq "$pkg" ;;
        pacman)  pacman -Sy --noconfirm "$pkg" ;;
        apk)     apk add --no-cache "$pkg" ;;
        *)       "$mgr" install -y "$pkg" ;;
      esac || die "安装依赖 $pkg 失败，请手动安装后重试"
    }
  done
}

# 走代理列表抓取 github.com 页面/API 内容（元数据用途，stderr 静音）
raw_fetch_github() {
  local p out
  for p in "${GH_PROXIES[@]}"; do
    out="$(curl -fsSL --connect-timeout 6 --retry 1 -m 25 \
      "${p}https://github.com/$1" 2>/dev/null || true)"
    [[ -n $out ]] && { printf '%s' "$out"; return 0; }
  done
  return 1
}

#--------- 发布源选择 ---------
use_source() {
  local name="$1"
  [[ -n "${SOURCE_REPO[$name]:-}" ]] || die "未知发布源: $name（可选: ${SOURCE_ORDER[*]}）"
  SOURCE="$name"
  REPO_FULL="${SOURCE_REPO[$name]}"
  log_info "发布源: ${SOURCE} (${REPO_FULL})"
}

choose_source() {
  local explicit="${1:-}" i=1 ans s
  if [[ -n $explicit ]]; then
    use_source "$explicit"
    return 0
  fi
  if [[ ! -t 0 ]]; then
    use_source "$DEFAULT_SOURCE"
    return 0
  fi
  echo "可用发布源:"
  for s in "${SOURCE_ORDER[@]}"; do
    printf '  %d) %-9s %s\n' "$i" "$s" "${SOURCE_REPO[$s]}"
    i=$((i+1))
  done
  read -r -p "请输入序号 [1]: " ans || ans=""
  ans="${ans:-1}"
  if [[ ! $ans =~ ^[0-9]+$ ]] || (( ans < 1 || ans > ${#SOURCE_ORDER[@]} )); then
    die "无效的序号: $ans"
  fi
  use_source "${SOURCE_ORDER[$((ans-1))]}"
}

# 拉取最近 releases 的 tag（含预发布版），API 失败时回退到 releases.atom
release_tags() {
  local p body tags
  for p in "${GH_PROXIES[@]}"; do
    body="$(curl -fsSL --connect-timeout 6 --retry 1 -m 25 \
      "${p}https://api.github.com/repos/${REPO_FULL}/releases?per_page=20" 2>/dev/null || true)"
    tags="$(printf '%s' "$body" | grep -o '"tag_name":[[:space:]]*"[^"]*"' | cut -d'"' -f4 || true)"
    [[ -n $tags ]] && { printf '%s\n' "$tags"; return 0; }
  done
  tags="$(raw_fetch_github "${REPO_FULL}/releases.atom" \
    | grep -oE 'releases/tag/[^"<]+' \
    | sed 's#^releases/tag/##' || true)"
  [[ -n $tags ]] && { printf '%s\n' "$tags"; return 0; }
  return 1
}

choose_version() {
  local explicit="${1:-}" ans tag
  if [[ -n $explicit ]]; then
    VERSION_ARG="$explicit"
    return 0
  fi
  if [[ ! -t 0 ]]; then
    VERSION_ARG="latest"
    return 0
  fi
  echo "选择版本:"
  printf '  1) 稳定版（最新正式版）\n'
  printf '  2) 测试版（最新预发布版）\n'
  read -r -p "请输入序号 [1]: " ans || ans=""
  ans="${ans:-1}"
  case "$ans" in
    1)
      VERSION_ARG="latest"
      log_info "选择版本: 稳定版（latest）"
      ;;
    2)
      log_info "获取最新测试版..."
      tag="$(release_tags | grep -iE 'alpha|beta|rc' | head -n1 || true)"
      [[ -n $tag ]] || die "未找到测试版（alpha/beta/rc）"
      VERSION_ARG="$tag"
      log_info "选择版本: 测试版 ${VERSION_ARG}"
      ;;
    *)
      die "无效的序号: $ans"
      ;;
  esac
}

detect_arch() {
  case "$(uname -m)" in
    x86_64)          SB_ARCH="amd64" ;;
    aarch64|arm64)   SB_ARCH="arm64" ;;
    armv7l|armhf)    SB_ARCH="armv7" ;;
    i386|i486|i586|i686) SB_ARCH="386" ;;
    *) die "暂不支持的架构: $(uname -m)" ;;
  esac
  log_info "检测系统架构: $(uname -m) -> $SB_ARCH"
}

resolve_latest_tag() {
  local p tag="" body tags first
  for p in "${GH_PROXIES[@]}"; do
    body="$(curl -fsSL --connect-timeout 6 --retry 1 -m 25 \
      "${p}https://api.github.com/repos/${REPO_FULL}/releases/latest" 2>/dev/null || true)"
    tag="$(printf '%s' "$body" | grep -o '"tag_name":[[:space:]]*"[^"]*"' | cut -d'"' -f4 || true)"
    [[ -n $tag ]] && break
  done
  if [[ -z $tag ]]; then
    log_warn "API 不可达，改用 releases.atom 兜底解析..."
    # atom 里的链接形如 .../releases/tag/v1.2.3，必须先剥掉 "releases/tag/" 前缀
    tags="$(raw_fetch_github "${REPO_FULL}/releases.atom" \
      | grep -oE 'releases/tag/[^"<]+' \
      | sed 's#^releases/tag/##' || true)"
    first="$(printf '%s\n' "$tags" | head -n1)"
    # atom 会列出预发布版，优先取第一个非 alpha/beta/rc 的 tag
    tag="$(printf '%s\n' "$tags" | grep -viE 'alpha|beta|rc' | head -n1 || true)"
    [[ -n $tag ]] || tag="$first"
  fi
  [[ -n $tag ]] || die "无法获取最新版本号，请检查网络或手动传入版本号参数"
  LATEST_TAG="$tag"
  if [[ $LATEST_TAG =~ alpha|beta|rc ]]; then
    log_warn "解析到的是预发布版本 ${LATEST_TAG}（atom 里只有预发布时无法回退到稳定版）"
  fi
  log_info "最新版本: ${LATEST_TAG}"
}

# 按优先级输出资产名片段；不同源的架构写法不同（michongs 的 armv7 是 arm-v7）
asset_fragments() {
  local arch="$1" a
  case "$arch" in
    amd64) a="amd64" ;;
    arm64) a="arm64" ;;
    armv7) if [[ $SOURCE == "michongs" ]]; then a="arm-v7"; else a="armv7"; fi ;;
    386)   a="386" ;;
    *)     a="$arch" ;;
  esac
  printf '%s\n' \
    "-linux-${a}.tar.gz" \
    "-linux-${a}-glibc.tar.gz" \
    "-linux-${a}-musl.tar.gz" \
    "-linux-${a}-purego.tar.gz"
}

resolve_asset_url() {
  local tag="$1" p urls="" html cand frag
  for p in "${GH_PROXIES[@]}"; do
    urls="$(curl -fsSL --connect-timeout 6 --retry 1 -m 30 \
      "${p}https://api.github.com/repos/${REPO_FULL}/releases/tags/${tag}" 2>/dev/null \
      | grep -o '"browser_download_url":[[:space:]]*"[^"]*"' | cut -d'"' -f4 || true)"
    [[ -n $urls ]] && break
  done
  if [[ -z $urls ]]; then
    log_warn "资产列表 API 失败，改用 expanded_assets 页面兜底..."
    for p in "${GH_PROXIES[@]}"; do
      html="$(curl -fsSL --connect-timeout 6 --retry 1 -m 25 \
        "${p}https://github.com/${REPO_FULL}/releases/expanded_assets/${tag}" 2>/dev/null || true)"
      urls="$(printf '%s' "$html" \
        | grep -oE 'href="[^"]+/download/[^"]+"' \
        | sed -E 's/^href="//; s/"$//' \
        | sed 's#^/#https://github.com/#' || true)"
      [[ -n $urls ]] && break
    done
  fi
  [[ -n $urls ]] || die "无法列出发布资产，请手动核对"

  # 只留 linux 的 tar.gz，排除 ebpf/android/darwin/windows/freebsd 等干扰项
  cand="$(printf '%s\n' "$urls" \
    | grep -E '\.tar\.gz$' \
    | grep -F -- '-linux-' \
    | grep -viE 'ebpf|android|darwin|windows|freebsd|softfloat' || true)"
  [[ -n $cand ]] || die "该版本没有 linux 的 .tar.gz 资产"

  while IFS= read -r frag; do
    # 注意：set -e + pipefail 下 grep 无匹配会让赋值返回 1 导致脚本静默退出，必须 || true
    ASSET_URL="$(printf '%s\n' "$cand" | grep -F -- "$frag" | head -n1 || true)"
    [[ -n $ASSET_URL ]] && break
  done < <(asset_fragments "$SB_ARCH")

  if [[ -z ${ASSET_URL:-} ]]; then
    die "该版本没有匹配 [linux + ${SB_ARCH}] 的 tar.gz 包（可试 --source michongs），可用资产: $(printf '%s\n' "$cand" | sed 's#.*/##' | tr '\n' ' ')"
  fi
  log_info "选择资产: $ASSET_URL"
}

curl_err_file() {
  [[ -n $CURL_ERR && -f $CURL_ERR ]] || CURL_ERR="$(mktemp /tmp/singbox-curl.XXXXXX)"
  printf '%s' "$CURL_ERR"
}

download_file() {
  local url="$1" dest="$2" p err
  err="$(curl_err_file)"
  PKG_PART="${dest}.part"
  for p in "${GH_PROXIES[@]}"; do
    log_info "下载中 (${p:-直连}) ..."
    rm -f "$PKG_PART"
    if curl -fL --connect-timeout 8 --retry 2 -o "$PKG_PART" "${p}${url}" 2>"$err" \
       && mv "$PKG_PART" "$dest"; then
      return 0
    fi
    grep -q "SSL" "$err" 2>/dev/null \
      && log_warn "TLS 校验失败（通常是 DNS 污染），切换下一通道..."
  done
  rm -f "$PKG_PART"
  return 1
}

# 只解压到临时目录，得到待安装二进制；此时不碰旧二进制
# 注意：reF1nd 包里叫 sing-box，michongs 包里叫 sing-box-<版本>-<os>-<arch>，两种都要认
extract_binary() {
  local f="$1" pick
  EXTRACT_DIR="$(mktemp -d)"
  tar -xzf "$f" -C "$EXTRACT_DIR"

  NEW_BIN="$(find "$EXTRACT_DIR" -type f -name sing-box -perm -u+x | head -n1 || true)"
  if [[ -z $NEW_BIN ]]; then
    while IFS= read -r pick; do
      NEW_BIN="$pick"; break
    done < <(find "$EXTRACT_DIR" -type f -name 'sing-box*' -perm -u+x \
               ! -name '*.json' ! -name '*.txt' ! -name '*.md' | sort | head -n5 || true)
  fi
  if [[ -z $NEW_BIN ]]; then
    NEW_BIN="$(find "$EXTRACT_DIR" -type f -name 'sing-box*' | head -n1 || true)"
  fi
  [[ -n $NEW_BIN ]] || die "解压后未找到 sing-box 二进制"
  chmod 755 "$NEW_BIN"
  "$NEW_BIN" version >/dev/null 2>&1 \
    || die "解压出的二进制无法运行（架构不符或包损坏）: $NEW_BIN"
  log_info "已解压待安装二进制: $NEW_BIN"
}

install_binary() {
  INSTALL_TMP="${INSTALL_BIN}.new"
  install -Dm755 "$NEW_BIN" "$INSTALL_TMP" || return 1
  mv -f "$INSTALL_TMP" "$INSTALL_BIN" || return 1
  INSTALL_TMP=""
  log_info "已安装二进制: $INSTALL_BIN"
  "$INSTALL_BIN" version || true
}

# 目录准备：强制修正属主与权限
prepare_dirs() {
  mkdir -p "$CONFIG_DIR" "$WORK_DIR"
  chown root:root "$CONFIG_DIR" "$WORK_DIR"
  chmod 755 "$CONFIG_DIR" "$WORK_DIR"
}

create_sample_config() {
  [[ -s "$CONFIG_DIR/config.json" ]] && return 0
  cat > "$CONFIG_DIR/config.json" <<'EOF'
{
  "log": { "level": "info" },
  "inbounds": [
    {
      "type": "mixed",
      "tag": "mixed-in",
      "listen": "127.0.0.1",
      "listen_port": 2080
    }
  ],
  "outbounds": [
    { "type": "direct", "tag": "direct" }
  ]
}
EOF
  log_warn "已生成最小示例配置 ${CONFIG_DIR}/config.json，请替换为实际节点配置"
}

write_service() {
  local sysd_ver state_dir_line=""
  sysd_ver="$(systemctl --version 2>/dev/null | awk 'NR==1{print $2}' || true)"
  if [[ ${sysd_ver:-} =~ ^[0-9]+$ ]] && (( sysd_ver >= 235 )); then
    state_dir_line="StateDirectory=sing-box"
  else
    log_warn "systemd 版本较低（${sysd_ver:-未知}），不写 StateDirectory；${WORK_DIR} 权限已由脚本保证"
  fi
  UNIT_TMP="${UNIT_FILE}.tmp"
  cat > "$UNIT_TMP" <<EOF || { rm -f "$UNIT_TMP"; UNIT_TMP=""; return 1; }
[Unit]
Description=sing-box service (${SOURCE} build)
Documentation=https://sing-box.sagernet.org
After=network.target nss-lookup.target network-online.target

[Service]
Type=simple
# 不使用 CapabilityBoundingSet 裁剪能力：以 root 运行天然持有全部能力（含 TUN 所需 NET_ADMIN），
# 避免 CAP_DAC_OVERRIDE 被裁掉后写 state 目录报 permission denied。
WorkingDirectory=${WORK_DIR}
${state_dir_line}
ExecStart=${INSTALL_BIN} -c ${CONFIG_DIR}/config.json run
Restart=on-failure
RestartSec=10s
LimitNOFILE=infinity

[Install]
WantedBy=multi-user.target
EOF
  chmod 644 "$UNIT_TMP" || return 1
  mv -f "$UNIT_TMP" "$UNIT_FILE" || return 1
  UNIT_TMP=""
  systemctl daemon-reload || return 1
  if ! systemctl enable "${SERVICE_NAME}" >/dev/null 2>&1; then
    log_err "systemctl enable ${SERVICE_NAME} 失败"
    return 1
  fi
  log_info "已写入并启用 systemd 服务: ${UNIT_FILE}"
}

# 安装阶段失败时恢复到变更前的二进制、unit 与服务状态
rollback_install() {
  local was_active="$1"
  if [[ -n ${OLD_BIN:-} && -f $OLD_BIN ]]; then
    install -Dm755 "$OLD_BIN" "$INSTALL_BIN" \
      || log_err "回滚旧二进制失败，请手动重装：${INSTALL_BIN}"
    log_warn "已恢复旧二进制"
  else
    rm -f "$INSTALL_BIN"
    log_warn "已删除新安装的二进制"
  fi
  if [[ -n ${OLD_UNIT:-} && -f $OLD_UNIT ]]; then
    cp -a "$OLD_UNIT" "$UNIT_FILE" || log_err "恢复旧 unit 文件失败"
  else
    rm -f "$UNIT_FILE"
  fi
  systemctl daemon-reload 2>/dev/null || true
  if (( was_active )); then
    if systemctl restart "${SERVICE_NAME}" 2>/dev/null; then
      log_warn "已恢复旧服务运行"
    else
      log_err "旧服务也未能启动，请检查: journalctl -u ${SERVICE_NAME} -ef"
    fi
  else
    systemctl stop "${SERVICE_NAME}" 2>/dev/null || true
    systemctl disable "${SERVICE_NAME}" >/dev/null 2>&1 || true
  fi
}

do_uninstall() {
  local backup="" ts old_bak found=0

  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
    if systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
      log_warn "服务 ${SERVICE_NAME} 仍在运行，请手动检查: systemctl status ${SERVICE_NAME}"
    fi
  else
    log_warn "systemd 未运行，跳过停止服务"
  fi

  if [[ -d $CONFIG_DIR ]]; then
    ts="$(date +%Y%m%d%H%M%S)"
    backup="${CONFIG_DIR}.bak.${ts}"
    while [[ -e $backup ]]; do
      backup="${CONFIG_DIR}.bak.${ts}.$RANDOM"
    done
    mv "$CONFIG_DIR" "$backup" || die "备份配置目录失败，请手动检查 ${CONFIG_DIR}"
    log_info "配置已备份: ${backup}"
    found=1
  fi

  if [[ -f $UNIT_FILE ]]; then
    rm -f "$UNIT_FILE"
    found=1
  fi
  if [[ -f $INSTALL_BIN ]]; then
    rm -f "$INSTALL_BIN"
    found=1
  fi
  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    systemctl daemon-reload 2>/dev/null || true
    systemctl reset-failed "${SERVICE_NAME}" 2>/dev/null || true
  fi

  if [[ -d $WORK_DIR ]]; then
    rm -rf "$WORK_DIR"
    log_info "已删除工作目录: ${WORK_DIR}"
    found=1
  fi

  if (( PURGE )); then
    if [[ -n $backup ]]; then
      rm -rf "$backup"
      log_info "已删除本次配置备份: ${backup}"
    fi
    shopt -s nullglob
    for old_bak in "${CONFIG_DIR}.bak."*; do
      rm -rf "$old_bak"
      log_info "已删除历史配置备份: ${old_bak}"
    done
    shopt -u nullglob
  fi

  if (( found == 0 )); then
    log_info "未检测到已安装的 sing-box，无需清理"
    return 0
  fi

  log_info "卸载完成"
  if [[ -n $backup && ! -d $backup ]]; then
    echo "配置备份已删除。"
  elif [[ -n $backup ]]; then
    cat <<TIP

配置已保留在: ${backup}
如需恢复: sudo mv "${backup}" ${CONFIG_DIR}
TIP
  fi
}

main_install() {
  local target_tag="${1:-latest}"
  local old_ver="" check_out="" was_active=0

  ensure_systemd
  ensure_deps
  detect_arch
  prepare_dirs

  if [[ -x $INSTALL_BIN ]]; then
    old_ver="$("$INSTALL_BIN" version 2>/dev/null | head -n1 || true)"
    [[ -n $old_ver ]] && log_info "当前已安装: ${old_ver}"
  fi

  if [[ "$target_tag" == "latest" ]]; then
    resolve_latest_tag
  else
    LATEST_TAG="$target_tag"
    log_info "指定版本: ${LATEST_TAG}"
  fi
  resolve_asset_url "$LATEST_TAG"

  PKG="$(mktemp /tmp/singbox.XXXXXX.pkg)"
  download_file "$ASSET_URL" "$PKG" || die "所有下载通道均失败，请更换 GH_PROXIES 镜像列表"

  extract_binary "$PKG"
  create_sample_config

  # 关键顺序：先用新二进制校验配置。不通过就原样退出，旧二进制与旧服务都不动。
  if ! check_out="$("$NEW_BIN" check -c "$CONFIG_DIR/config.json" 2>&1)"; then
    log_err "新二进制对现有配置校验未通过，已放弃安装：旧版本与服务均未改动"
    [[ -n $check_out ]] && log_err "$check_out"
    log_err "请先修正 ${CONFIG_DIR}/config.json 后重新运行本脚本"
    return 1
  fi

  # 备份当前二进制与 unit 到临时目录，失败时用于回滚
  if [[ -f $INSTALL_BIN ]]; then
    OLD_BIN="${EXTRACT_DIR}/sing-box.old"
    cp -a "$INSTALL_BIN" "$OLD_BIN" || die "备份旧二进制失败，安装中止"
  fi
  if [[ -f $UNIT_FILE ]]; then
    OLD_UNIT="${EXTRACT_DIR}/unit.old"
    cp -a "$UNIT_FILE" "$OLD_UNIT" || die "备份旧 unit 文件失败，安装中止"
  fi

  if systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
    was_active=1
    log_info "停止运行中的旧服务..."
    systemctl stop "${SERVICE_NAME}" || die "无法停止旧服务，安装中止（二进制未改动）"
  fi

  if ! install_binary || ! write_service; then
    log_err "安装二进制或写入服务失败，正在回滚..."
    rollback_install "$was_active"
    return 1
  fi

  if ! systemctl restart "${SERVICE_NAME}"; then
    log_err "服务启动失败，正在回滚..."
    journalctl -u "${SERVICE_NAME}" -n 20 --no-pager 2>/dev/null || true
    rollback_install "$was_active"
    return 1
  fi
  sleep 1
  if ! systemctl is-active --quiet "${SERVICE_NAME}"; then
    log_err "服务启动后未保持运行，正在回滚..."
    systemctl --no-pager --lines 20 status "${SERVICE_NAME}" || true
    journalctl -u "${SERVICE_NAME}" -n 20 --no-pager 2>/dev/null || true
    rollback_install "$was_active"
    return 1
  fi
  systemctl --no-pager --lines 5 status "${SERVICE_NAME}" || true

  cat <<TIP

==================== 完成 ====================
发布源:      ${SOURCE} (${REPO_FULL})
二进制:      ${INSTALL_BIN}
工作目录:    ${WORK_DIR}/            (缓存文件落在这里)
配置目录:    ${CONFIG_DIR}/          (编辑后: systemctl restart ${SERVICE_NAME})
查看状态:    systemctl status ${SERVICE_NAME}
查看日志:    journalctl -u ${SERVICE_NAME} -ef
升级时切换源: sudo bash $0 --source michongs
==============================================
TIP
}

interactive_uninstall() {
  local ans
  echo "将执行以下操作:"
  echo "  - 停止并禁用服务 ${SERVICE_NAME}"
  echo "  - 删除 unit 文件: ${UNIT_FILE}"
  echo "  - 删除二进制: ${INSTALL_BIN}"
  echo "  - 备份配置目录: ${CONFIG_DIR} -> ${CONFIG_DIR}.bak.<时间>"
  echo "  - 删除工作目录: ${WORK_DIR}"
  read -r -p "确认卸载? [y/N]: " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) ;;
    *) log_info "已取消卸载"; return 0 ;;
  esac
  read -r -p "是否同时删除配置备份（含历史备份）? [y/N]: " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) PURGE=1 ;;
    *) PURGE=0 ;;
  esac
  do_uninstall
}

interactive_main() {
  local choice
  while true; do
    echo
    echo "========== sing-box 安装管理 =========="
    printf '  1) 安装 / 升级\n'
    printf '  2) 卸载\n'
    printf '  3) 退出\n'
    read -r -p "请输入序号 [1]: " choice || choice=""
    choice="${choice:-1}"
    case "$choice" in
      1)
        SOURCE=""; REPO_FULL=""; VERSION_ARG=""
        choose_source ""
        choose_version "$VERSION_ARG"
        main_install "$VERSION_ARG" || log_err "安装失败，返回主菜单"
        ;;
      2)
        interactive_uninstall
        ;;
      3|q|quit|exit)
        log_info "已退出"
        break
        ;;
      *)
        log_warn "无效的序号: $choice"
        ;;
    esac
  done
}

SOURCE_ARG=""
VERSION_ARG=""
POSITIONAL=()
while (( $# )); do
  case "$1" in
    --source|-s)
      [[ $# -ge 2 ]] || die "$1 需要一个参数（refind 或 michongs）"
      SOURCE_ARG="$2"; shift 2 ;;
    --source=*) SOURCE_ARG="${1#*=}"; shift ;;
    --version|-v)
      [[ $# -ge 2 ]] || die "$1 需要一个版本号参数"
      VERSION_ARG="$2"; shift 2 ;;
    --version=*) VERSION_ARG="${1#*=}"; shift ;;
    --purge) PURGE=1; shift ;;
    -h|--help)  usage; exit 0 ;;
    *)          POSITIONAL+=("$1"); shift ;;
  esac
done

[[ $EUID -eq 0 ]] || die "请以 root 运行：sudo bash $0 $*"

(( ${#POSITIONAL[@]} <= 1 )) || die "多余的位置参数: ${POSITIONAL[*]}"
ACTION="${POSITIONAL[0]:-}"
case "$ACTION" in
  uninstall)
    [[ -z $SOURCE_ARG && -z $VERSION_ARG ]] || die "uninstall 不支持 --source/--version 参数"
    do_uninstall
    ;;
  install|"")
    (( PURGE == 0 )) || die "--purge 仅用于 uninstall"
    if [[ -z $ACTION && -z $SOURCE_ARG && -z $VERSION_ARG && -t 0 ]]; then
      interactive_main
      exit 0
    fi
    choose_source "$SOURCE_ARG"
    choose_version "$VERSION_ARG"
    main_install "$VERSION_ARG"
    ;;
  -*)
    die "未知选项: $ACTION（使用 --help 查看用法）"
    ;;
  *)
    (( PURGE == 0 )) || die "--purge 仅用于 uninstall"
    [[ -z $VERSION_ARG ]] || die "版本号参数冲突：位置参数 $ACTION 与 --version $VERSION_ARG"
    choose_source "$SOURCE_ARG"
    main_install "$ACTION"
    ;;
esac
