#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
RED="${RED:-\033[0;31m}"
NC="${NC:-\033[0m}"

command -v unzip >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y unzip >/dev/null 2>&1 || true
XRAY_INST_LOG=$(mktemp /tmp/xray-inst.XXXXXX)
if ! bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install >"$XRAY_INST_LOG" 2>&1; then
    echo -e "${RED}[-] Gagal install Xray-Core:${NC}"
    tail -n 20 "$XRAY_INST_LOG" || true
    rm -f "$XRAY_INST_LOG"
    exit 1
fi
rm -f "$XRAY_INST_LOG"

mkdir -p /var/log/xray
touch /var/log/xray/access.log
XRAY_U=$(systemctl show -p User --value xray 2>/dev/null || true)
[[ -z "$XRAY_U" ]] && { id xray >/dev/null 2>&1 && XRAY_U=xray || XRAY_U=nobody; }
XRAY_G=$(systemctl show -p Group --value xray 2>/dev/null || true)
[[ -z "$XRAY_G" ]] && XRAY_G=$(id -gn "$XRAY_U" 2>/dev/null || echo nogroup)
chmod 755 /var/log/xray
chmod 644 /var/log/xray/access.log
chown -R "${XRAY_U}:${XRAY_G}" /var/log/xray 2>/dev/null || true

DEFAULT_UUID=$(xray uuid 2>/dev/null || cat /proc/sys/kernel/random/uuid)
SS_PASS=$(tr -d '-' < /proc/sys/kernel/random/uuid)
SS_PASS="${SS_PASS:0:16}"
cat <<EOF > /usr/local/etc/xray/config.json
{
  "log": { "loglevel": "warning", "access": "/var/log/xray/access.log" },
  "stats": {},
  "api": { "tag": "api", "services": ["StatsService", "HandlerService"] },
  "policy": {
    "levels": { "0": { "handshake": 4, "connIdle": 3600, "uplinkOnly": 2, "downlinkOnly": 5, "statsUserUplink": true, "statsUserDownlink": true, "statsUserOnline": true } },
    "system": { "statsInboundUplink": true, "statsInboundDownlink": true }
  },
  "routing": { "rules": [{ "type": "field", "inboundTag": ["api"], "outboundTag": "api" }] },
  "inbounds": [
    { "port": 10086, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vless-ws" },
    { "port": 10087, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "level": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vmess-ws" },
    { "port": 10088, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "trojan-ws" },
    { "port": 10090, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "vless-grpc" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vless-grpc" },
    { "port": 10091, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "level": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "vmess-grpc" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vmess-grpc" },
    { "port": 10092, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "trojan-grpc" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "trojan-grpc" },
    { "port": 10093, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vless-hu" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vless-hu" },
    { "port": 10094, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "level": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vmess-hu" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vmess-hu" },
    { "port": 10095, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/trojan-hu" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "trojan-hu" },
    { "port": 10096, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/vless-xhttp", "mode": "auto" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vless-xhttp" },
    { "port": 10097, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "level": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/vmess-xhttp", "mode": "auto" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "vmess-xhttp" },
    { "port": 10098, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/trojan-xhttp", "mode": "auto" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "trojan-xhttp" },
    { "port": 8388, "listen": "0.0.0.0", "protocol": "shadowsocks", "settings": { "clients": [{ "password": "$SS_PASS", "method": "chacha20-ietf-poly1305", "level": 0, "email": "ss_default" }], "network": "tcp,udp" }, "tag": "shadowsocks" },
    { "port": 10099, "listen": "127.0.0.1", "protocol": "shadowsocks", "settings": { "clients": [{ "password": "$SS_PASS", "method": "chacha20-ietf-poly1305", "level": 0, "email": "ss_default" }], "network": "tcp,udp" }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/ss-ws" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "ss-ws" },
    { "port": 10100, "listen": "127.0.0.1", "protocol": "shadowsocks", "settings": { "clients": [{ "password": "$SS_PASS", "method": "chacha20-ietf-poly1305", "level": 0, "email": "ss_default" }], "network": "tcp,udp" }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "ss-grpc" }, "sockopt": { "trustedXForwardedFor": ["X-Real-IP", "X-Forwarded-For"] } }, "tag": "ss-grpc" },
    { "listen": "127.0.0.1", "port": 10085, "protocol": "dokodemo-door", "settings": { "address": "127.0.0.1" }, "tag": "api" }
  ],
  "outbounds": [{ "protocol": "freedom", "tag": "direct" }, { "protocol": "blackhole", "tag": "blocked" }]
}
EOF

mkdir -p /etc/systemd/system/xray.service.d
cat <<'EOF' > /etc/systemd/system/xray.service.d/20-ratelimit.conf
[Unit]
StartLimitIntervalSec=0
EOF
systemctl daemon-reload
systemctl enable xray >/dev/null 2>&1 || true
systemctl reset-failed xray 2>/dev/null || true
systemctl restart xray

mkdir -p /etc/tunnel/usage
if [[ ! -f /etc/tunnel/config.conf ]]; then
    ISP_VAL=$(curl -s4 --max-time 4 https://ipinfo.io/org 2>/dev/null | sed 's/^AS[0-9]* //' | tr -d '"\\$`\r\n' || true)
    cat <<CONFEOF > /etc/tunnel/config.conf
CLIENT_NAME="Doctor Barmods"
SCRIPT_NAME="Doctor Barmods"
THEME="blue"
BUG_HOST="Masukan_Bug"
WS_RESPONSE="Switching Protocols"
WS_RESPONSE_COLOR=""
BACKEND_URL=""
REPO_URL="https://github.com/barmodsade-sketch/Nusantara-tunnel.git"
LIMIT_IP_ENABLED=1
LIMIT_QUOTA_ENABLED=1
AUTO_KILL_LOCK=1
LOCK_HOURS=3
EXPIRED_PURGE_DAYS=5
IDLE_DISCONNECT_ENABLED=0
IDLE_KICK_MINS=5
AUTO_CLEAN_LOGS=1
AUTO_CLEAN_HOURS=6
LOW_RAM_MODE=0
ISP_CACHE="${ISP_VAL}"
CONFEOF
fi
touch /etc/tunnel/ssh-accounts.db /usr/local/etc/xray/accounts.db

mkdir -p /usr/local/lib /usr/local/lib/tunnel-plus
cp "${REPO_DIR}/versi" /etc/tunnel/versi 2>/dev/null || true
cp "${REPO_DIR}/menu/tunnel-lib" /usr/local/lib/tunnel-lib
cp "${REPO_DIR}/plus/udp-custom.sh" /usr/local/lib/tunnel-plus/udp-custom.sh
cp "${REPO_DIR}/plus/slowdns.sh" /usr/local/lib/tunnel-plus/slowdns.sh
cp "${REPO_DIR}/menu/ssh-mgr" /usr/local/bin/ssh-mgr
cp "${REPO_DIR}/menu/xray-mgr" /usr/local/bin/xray-mgr
cp "${REPO_DIR}/menu/limit-guard" /usr/local/bin/limit-guard
cp "${REPO_DIR}/menu/tunnel-clean" /usr/local/bin/tunnel-clean
cp "${REPO_DIR}/menu/menu" /usr/bin/menu
chmod +x /usr/local/lib/tunnel-plus/*.sh /usr/local/bin/ssh-mgr /usr/local/bin/xray-mgr /usr/local/bin/limit-guard /usr/local/bin/tunnel-clean /usr/bin/menu

/usr/local/bin/xray-mgr ensure-config >/dev/null 2>&1 || true
/usr/local/bin/ssh-mgr ensure-openvpn >/dev/null 2>&1 || true
/usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1 || true

cat <<'CRON' > /etc/cron.d/tunnel-limit-guard
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
* * * * * root flock -n /run/tunnel-guard.lock /usr/local/bin/limit-guard >/dev/null 2>&1
@reboot root /usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1
CRON

cat <<'CRON' > /etc/cron.d/tunnel-auto-clean
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 */6 * * * root /usr/local/bin/tunnel-clean >/dev/null 2>&1
CRON
