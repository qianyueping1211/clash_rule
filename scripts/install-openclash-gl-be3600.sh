#!/bin/sh

LOG_FILE="/tmp/install-openclash.log"
OPENCLASH_IPK="/tmp/luci-app-openclash.ipk"
OPENCLASH_URL="https://github.com/vernesong/OpenClash/releases/download/v0.47.156/luci-app-openclash_0.47.156_all.ipk"
UNLOCK_URL="http://glinet.83970255.xyz/glinet-unlock.sh"
MAX_RETRY=5
RETRY_WAIT=20

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

run_retry() {
  desc="$1"
  shift
  count=1

  while [ "$count" -le "$MAX_RETRY" ]; do
    log "开始：$desc，第 $count/$MAX_RETRY 次"
    "$@" >>"$LOG_FILE" 2>&1
    rc=$?

    if [ "$rc" -eq 0 ]; then
      log "成功：$desc"
      return 0
    fi

    log "失败：$desc，返回码 $rc"
    if [ "$count" -lt "$MAX_RETRY" ]; then
      log "等待 ${RETRY_WAIT} 秒后重试..."
      sleep "$RETRY_WAIT"
    fi
    count=$((count + 1))
  done

  log "最终失败：$desc"
  return 1
}

backup_file() {
  file="$1"
  if [ -f "$file" ]; then
    bak="${file}.bak.$(date '+%Y%m%d-%H%M%S')"
    cp "$file" "$bak"
    log "已备份：$file -> $bak"
  fi
}

unlock_glinet() {
  wget -O- "$UNLOCK_URL" | sh
}

add_feeds() {
  backup_file /etc/opkg/customfeeds.conf

  cat >> /etc/opkg/customfeeds.conf <<'EOF'
src/gz custompackages http://glinet.83970255.xyz/?f=/ipq5312-qsdk12-5-64bit/packages
src/gz customluci http://glinet.83970255.xyz/?f=/ipq5312-qsdk12-5-64bit/luci
src/gz custombase http://glinet.83970255.xyz/?f=/ipq5312-qsdk12-5-64bit/base
EOF

  awk '!seen[$0]++' /etc/opkg/customfeeds.conf > /tmp/customfeeds.conf
  mv /tmp/customfeeds.conf /etc/opkg/customfeeds.conf
  log "软件源已添加并去重"
}

ensure_arch() {
  grep -q '^arch all ' /etc/opkg/arch.conf 2>/dev/null || echo 'arch all 1' >> /etc/opkg/arch.conf
  grep -q '^arch noarch ' /etc/opkg/arch.conf 2>/dev/null || echo 'arch noarch 1' >> /etc/opkg/arch.conf
  grep -q '^arch aarch64_cortex-a53_neon-vfpv4 ' /etc/opkg/arch.conf 2>/dev/null || echo 'arch aarch64_cortex-a53_neon-vfpv4 20' >> /etc/opkg/arch.conf
  log "已确认 arch all / noarch / aarch64_cortex-a53_neon-vfpv4"
}

install_deps() {
  opkg install "$1"
}

download_openclash() {
  rm -f "$OPENCLASH_IPK"
  wget -O "$OPENCLASH_IPK" "$OPENCLASH_URL"
}

install_openclash() {
  opkg install "$OPENCLASH_IPK"
}

show_summary() {
  log "安装后检查："
  {
    echo "--- opkg status ---"
    opkg list-installed | grep -E '^(luci-app-openclash|bash|luci-lib-ipkg|luci-compat|ruby|ruby-yaml) ' || true
    echo "--- openclash init ---"
    ls -l /etc/init.d/openclash 2>/dev/null || true
    echo "--- log file ---"
    echo "$LOG_FILE"
    echo "--- next step ---"
    echo "OpenClash 安装成功后，请先启动 OpenClash，并确认 7874 端口存在："
    echo "  /etc/init.d/openclash start"
    echo "  sleep 10"
    echo "  netstat -lntup | grep ':7874'"
    echo "确认 7874 正常监听后，将 AdGuardHome 的上游 DNS 改为："
    echo "  127.0.0.1:7874"
    echo "注意：OpenClash 启动后，如果 AdGuardHome 仍使用 8.8.8.8，可能会无法上网。"
  } | tee -a "$LOG_FILE"
}

main() {
  : > "$LOG_FILE"
  log "开始安装 OpenClash，日志文件：$LOG_FILE"

  run_retry "解锁 GL.iNet 扩展环境" unlock_glinet || exit 1
  add_feeds
  ensure_arch

  run_retry "更新 opkg 软件包列表" opkg update || log "opkg update 有错误，但继续检查依赖包索引是否可用"

  if opkg list | grep -qE '^(bash|ruby|ruby-yaml|luci-compat|luci-lib-ipkg) '; then
    log "依赖包索引可用，继续安装"
  else
    log "依赖包索引不可用，停止安装"
    log "请查看日志：$LOG_FILE"
    exit 1
  fi

  run_retry "安装 bash" install_deps bash || exit 1
  run_retry "安装 ruby" install_deps ruby || exit 1
  run_retry "安装 ruby-yaml" install_deps ruby-yaml || exit 1
  run_retry "安装 luci-compat" install_deps luci-compat || exit 1
  run_retry "安装 luci-lib-ipkg" install_deps luci-lib-ipkg || exit 1
  run_retry "下载 OpenClash ipk" download_openclash || exit 1
  run_retry "安装 OpenClash" install_openclash || exit 1

  show_summary
  log "OpenClash 安装流程完成"
}

main "$@"
