#!/usr/bin/env bash
# =====================================================================
# PLUS ADDON: SSH UDP CUSTOM (:36712/UDP)
#   udp-custom.sh <install|uninstall|status|restart|info>
# =====================================================================
set -euo pipefail

BIN_PATH="/usr/local/bin/udp-custom"
CONF_DIR="/etc/udp-custom"
CONF_FILE="${CONF_DIR}/config.json"
UNIT_FILE="/etc/systemd/system/udp-custom.service"
EXCLUDE_PORTS="53,68,1194,5300,5301,7100,7200,7300,8388,36712"

is_installed() {
    [[ -x "$BIN_PATH" && -f "$UNIT_FILE" ]]
}

get_iface() {
    local iface
    iface="${DEFAULT_IFACE:-$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1 || true)}"
    [[ -z "$iface" ]] && iface="eth0"
    printf '%s' "$iface"
}

cleanup_iptables() {
    command -v iptables >/dev/null 2>&1 || return 0
    local iface
    iface=$(get_iface)
    while iptables -t nat -C PREROUTING -i "$iface" -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null; do
        iptables -t nat -D PREROUTING -i "$iface" -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null || break
    done
    while iptables -t nat -C PREROUTING -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null; do
        iptables -t nat -D PREROUTING -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null || break
    done
    if iptables -t nat -L TUNNEL_UDP_REDIRECT -n >/dev/null 2>&1; then
        iptables -t nat -F TUNNEL_UDP_REDIRECT 2>/dev/null || true
        iptables -t nat -X TUNNEL_UDP_REDIRECT 2>/dev/null || true
    fi
    netfilter-persistent save >/dev/null 2>&1 || true
}

apply_iptables() {
    command -v iptables >/dev/null 2>&1 || return 0
    local iface port
    iface=$(get_iface)
    iptables -t nat -N TUNNEL_UDP_REDIRECT 2>/dev/null || true
    iptables -t nat -F TUNNEL_UDP_REDIRECT
    for port in 53 68 1194 5300 5301 7100 7200 7300 8388 36712; do
        iptables -t nat -A TUNNEL_UDP_REDIRECT -p udp --dport "$port" -j RETURN
    done
    iptables -t nat -A TUNNEL_UDP_REDIRECT -p udp --dport 1:65535 -j REDIRECT --to-ports 36712
    iptables -t nat -C PREROUTING -i "$iface" -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null || \
        iptables -t nat -A PREROUTING -i "$iface" -p udp -j TUNNEL_UDP_REDIRECT
    netfilter-persistent save >/dev/null 2>&1 || true
}

cmd_install() {
    local arch="" tmp_bin downloaded=0 url
    local -a urls=()
    case "$(uname -m)" in
        x86_64|amd64)  arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        *)
            echo "[-] Arsitektur $(uname -m) tidak didukung untuk UDP Custom."
            return 1
            ;;
    esac

    echo "[*] Menginstall SSH UDP Custom (${arch})..."
    mkdir -p "$CONF_DIR"

    if [[ ! -x "$BIN_PATH" ]]; then
        tmp_bin=$(mktemp /tmp/udp-custom.XXXXXX)
        if [[ "$arch" == "amd64" ]]; then
            urls=(
                "https://raw.githubusercontent.com/http-custom/udp-custom/main/bin/udp-custom-linux-amd64"
                "https://github.com/Haris131/UDP-Custom/raw/main/udp-custom-linux-amd64"
            )
        else
            urls=(
                "https://raw.githubusercontent.com/powermx/udp-custom-arm64/main/udp-custom-linux-arm64"
                "https://raw.githubusercontent.com/http-custom/udp-custom/main/bin/udp-custom-linux-arm64"
            )
        fi
        for url in "${urls[@]}"; do
            if curl -fsSL --max-time 30 "$url" -o "$tmp_bin" 2>/dev/null; then
                if [[ -s "$tmp_bin" && "$(od -An -tx1 -N4 "$tmp_bin" 2>/dev/null | tr -d ' \n')" == "7f454c46" ]]; then
                    mv "$tmp_bin" "$BIN_PATH"
                    chmod 755 "$BIN_PATH"
                    downloaded=1
                    break
                fi
            fi
        done
        rm -f "$tmp_bin"
        if [[ "$downloaded" -ne 1 ]]; then
            echo "[-] Gagal mengunduh binary udp-custom (${arch}). Cek koneksi internet."
            return 1
        fi
    fi

    cat <<'EOF' > "$CONF_FILE"
{
  "listen": ":36712",
  "stream_buffer": 33554432,
  "receive_buffer": 83886080,
  "auth": {
    "mode": "passwords"
  }
}
EOF
    chmod 644 "$CONF_FILE"

    cat <<EOF > "$UNIT_FILE"
[Unit]
Description=UDP Custom Server (SSH UDP :36712)
After=network.target

[Service]
User=root
Type=simple
ExecStart=${BIN_PATH} server -exclude ${EXCLUDE_PORTS}
WorkingDirectory=${CONF_DIR}/
Restart=always
RestartSec=2s

[Install]
WantedBy=multi-user.target
EOF

    apply_iptables
    systemctl daemon-reload
    systemctl enable --now udp-custom >/dev/null 2>&1 || systemctl restart udp-custom >/dev/null 2>&1 || true

    if systemctl is-active udp-custom >/dev/null 2>&1; then
        echo "[+] SSH UDP Custom berhasil diinstall & aktif di port 36712/UDP (redirect 1-65535)."
    else
        echo "[!] SSH UDP Custom terpasang namun service belum aktif. Cek: systemctl status udp-custom"
    fi
}

cmd_uninstall() {
    echo "[*] Menghapus SSH UDP Custom..."
    systemctl stop udp-custom >/dev/null 2>&1 || true
    systemctl disable udp-custom >/dev/null 2>&1 || true
    rm -f "$UNIT_FILE" "$BIN_PATH"
    rm -rf "$CONF_DIR"
    cleanup_iptables
    systemctl daemon-reload 2>/dev/null || true
    systemctl reset-failed udp-custom >/dev/null 2>&1 || true
    echo "[+] SSH UDP Custom berhasil di-uninstall."
}

cmd_restart() {
    if ! is_installed; then
        echo "[-] SSH UDP Custom belum terinstall."
        return 1
    fi
    apply_iptables
    systemctl restart udp-custom
    echo "[+] SSH UDP Custom direstart."
}

cmd_status() {
    if ! is_installed; then
        echo "NOT_INSTALLED"
        return 1
    fi
    if systemctl is-active udp-custom >/dev/null 2>&1; then
        echo "ACTIVE"
        return 0
    fi
    echo "INACTIVE"
    return 2
}

cmd_info() {
    echo "Service : SSH UDP Custom"
    echo "Port    : 36712/UDP (Redirect 1-65535, exclude ${EXCLUDE_PORTS})"
    echo "Status  : $(cmd_status || true)"
}

case "${1:-status}" in
    install)   cmd_install ;;
    uninstall) cmd_uninstall ;;
    restart)   cmd_restart ;;
    status)    cmd_status ;;
    info)      cmd_info ;;
    *)
        echo "Usage: $(basename "$0") <install|uninstall|restart|status|info>"
        exit 1
        ;;
esac
