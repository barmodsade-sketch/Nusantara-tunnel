#!/usr/bin/env bash
# =====================================================================
# UPDATE — perbarui menu/manager TANPA install ulang (akun & config aman)
#   bash update.sh            (VERBOSE=1 bash update.sh = output mentah)
# =====================================================================
set -euo pipefail
[[ $EUID -ne 0 ]] && echo "Wajib root!" && exit 1
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

export GREEN='\033[0;32m' CYAN='\033[0;36m' YELLOW='\033[0;33m' RED='\033[0;31m' NC='\033[0m'
export DEBIAN_FRONTEND=noninteractive
IS_TTY=0; [[ -t 1 ]] && IS_TTY=1
INSTALL_LOG="/var/log/tunnel-update.log"; : > "$INSTALL_LOG" 2>/dev/null || INSTALL_LOG="/tmp/tunnel-update.log"
TOTAL_STEPS=1
# shellcheck disable=SC1091
source "$D/install/ui.sh"

# ---------------------------------------------------------------------
# STEP 2: Persiapan sistem & dependensi
# ---------------------------------------------------------------------
step_prepare() {
    # Self-heal darurat bila /var/log/syslog membengkak (>200MB) dan memenuhi disk
    if [[ -f /var/log/syslog ]]; then
        local _sys_sz
        _sys_sz=$(stat -c %s /var/log/syslog 2>/dev/null || echo 0)
        if [[ "$_sys_sz" =~ ^[0-9]+$ && "$_sys_sz" -gt 209715200 ]]; then
            truncate -s 0 /var/log/syslog 2>/dev/null || true
            systemctl restart rsyslog >/dev/null 2>&1 || true
            echo "[+] /var/log/syslog (>200MB) dikosongkan untuk memulihkan ruang disk."
        fi
    fi
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y jq socat cron util-linux procps iproute2 iptables ethtool >/dev/null 2>&1 || true
    return 0
}

# ---------------------------------------------------------------------
# STEP 4: Perbarui menu, manager & service
# ---------------------------------------------------------------------
step_files() {
    local pair src dst n=0
    mkdir -p /usr/local/lib /usr/local/lib/tunnel-plus /etc/tunnel/usage /var/log/xray /var/www/backup
    chmod 711 /var/www/backup
    for pair in "${FILE_MAP[@]}"; do
        src="$D/${pair%%|*}"; dst="${pair##*|}"
        if ! cmp -s "$src" "$dst"; then
            cp "$src" "$dst"
            n=$((n + 1))
            echo "[+] diperbarui: ${dst}"
        fi
    done
    chmod +x /usr/local/lib/tunnel-plus/*.sh /usr/local/bin/ssh-mgr /usr/local/bin/xray-mgr /usr/local/bin/limit-guard /usr/local/bin/tunnel-clean /usr/local/bin/ssh-ws /usr/local/bin/ovpn-ws /usr/local/bin/ohp-handler /usr/bin/menu
    echo "[+] ${n} file diperbarui ke versi $(cat "$D/versi" 2>/dev/null || echo ?)"
    return 0
}

# ---------------------------------------------------------------------
# STEP 5: Sinkron HAProxy & Nginx
# ---------------------------------------------------------------------
step_proxy() {
    # Tambahkan frontend OpenVPN SSL (:990) ke HAProxy bila belum ada
    local HAP_CFG=/etc/haproxy/haproxy.cfg
    if [[ -f "$HAP_CFG" ]] && ! grep -q 'ft_ovpn_ssl' "$HAP_CFG"; then
        cp "$HAP_CFG" "${HAP_CFG}.bak"
        cat <<'HAPEOF' >> "$HAP_CFG"

frontend ft_ovpn_ssl
    bind 0.0.0.0:990 ssl crt /etc/haproxy/hap.pem
    bind [::]:990 ssl crt /etc/haproxy/hap.pem
    mode tcp
    default_backend bk_ovpn_tcp

backend bk_ovpn_tcp
    mode tcp
    server ovpn_tcp_local 127.0.0.1:1194
HAPEOF
        if haproxy -c -f "$HAP_CFG" >/dev/null 2>&1; then
            systemctl reload haproxy 2>/dev/null || systemctl restart haproxy 2>/dev/null || true
            echo "[+] HAProxy diperbarui (OpenVPN SSL :990)."
        else
            mv "${HAP_CFG}.bak" "$HAP_CFG"
            echo "[!] Gagal validasi HAProxy; config lama dipertahankan."
        fi
    fi

    # Perbarui Nginx tunneling untuk /ovpn, /ss-ws, /ss-grpc, /backup/ tanpa menimpa domain custom
    local NGX_CFG=/etc/nginx/sites-available/tunneling BAK_LOC_CNT=0 CUR_DOMAIN NGX_ERR
    [[ -f "$NGX_CFG" ]] && BAK_LOC_CNT=$(grep -c 'location \^~ /backup/' "$NGX_CFG" 2>/dev/null || true)
    [[ "$BAK_LOC_CNT" =~ ^[0-9]+$ ]] || BAK_LOC_CNT=0
    if [[ -f "$NGX_CFG" ]] && { ! grep -q 'location /ovpn' "$NGX_CFG" || ! grep -q 'location = /ss-ws' "$NGX_CFG" || ! grep -q '/ss-grpc' "$NGX_CFG" || [[ "$BAK_LOC_CNT" -lt 3 ]]; }; then
        CUR_DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' "$NGX_CFG" 2>/dev/null | head -n1 || true)
        [[ -z "$CUR_DOMAIN" ]] && CUR_DOMAIN="yourdomain.com"
        cp "$NGX_CFG" "${NGX_CFG}.bak"
        sed "s/__DOMAIN__/${CUR_DOMAIN}/g" "$D/config/nginx-tunneling.conf" > "$NGX_CFG"
        NGX_ERR=$(nginx -t 2>&1 || true)
        if grep -qi 'unknown directive "http2"' <<< "$NGX_ERR"; then
            sed -i 's|listen 127\.0\.0\.1:8444 proxy_protocol;|listen 127.0.0.1:8444 http2 proxy_protocol;|; /^[[:space:]]*http2 on;/d' "$NGX_CFG"
        fi
        if nginx -t >/dev/null 2>&1; then
            systemctl reload nginx 2>/dev/null || systemctl restart nginx 2>/dev/null || true
            echo "[+] Nginx diperbarui (/ovpn, /ss-ws, /ss-grpc, /backup/) dengan domain: ${CUR_DOMAIN}"
        else
            mv "${NGX_CFG}.bak" "$NGX_CFG"
            echo "[!] Gagal validasi Nginx; config lama dipertahankan."
        fi
    fi
    return 0
}

# ---------------------------------------------------------------------
# STEP 6: Config & hardening
# ---------------------------------------------------------------------
step_config() {
    # Pulihkan config.conf jika terpotong 0 byte (misal akibat disk penuh sebelumnya)
    local CONF=/etc/tunnel/config.conf _tmp_conf CUR_CLIENT
    if [[ ! -s "$CONF" ]]; then
        _tmp_conf=$(mktemp /etc/tunnel/.config.conf.XXXXXX)
        cat > "$_tmp_conf" << 'CONFEOF'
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
ISP_CACHE=""
CONFEOF
        chmod 644 "$_tmp_conf"
        mv -f "$_tmp_conf" "$CONF"
        echo "[+] /etc/tunnel/config.conf kosong/hilang dipulihkan ke default aman."
    fi

    # Tambahkan setting baru ke config lama (tanpa menimpa isinya)
    if [[ -f "$CONF" ]]; then
        CUR_CLIENT=$(awk -F= '/^CLIENT_NAME=/{gsub(/^"|"$/,"",$2); print $2; exit}' "$CONF")
        CUR_CLIENT="${CUR_CLIENT:-Doctor Barmods}"
        grep -q '^SCRIPT_NAME=' "$CONF" || echo "SCRIPT_NAME=\"${CUR_CLIENT}\"" >> "$CONF"
        grep -q '^BUG_HOST=' "$CONF" || echo 'BUG_HOST="Masukan_Bug"' >> "$CONF"
        grep -q '^WS_RESPONSE=' "$CONF" || echo 'WS_RESPONSE="Switching Protocols"' >> "$CONF"
        grep -q '^WS_RESPONSE_COLOR=' "$CONF" || echo 'WS_RESPONSE_COLOR=""' >> "$CONF"
        grep -q '^BACKEND_URL=' "$CONF" || echo 'BACKEND_URL=""' >> "$CONF"
        if ! grep -q '^REPO_URL=' "$CONF"; then
            echo 'REPO_URL="https://github.com/barmodsade-sketch/Nusantara-tunnel.git"' >> "$CONF"
        elif grep -q '^REPO_URL=""$' "$CONF"; then
            sed -i 's|^REPO_URL=""$|REPO_URL="https://github.com/barmodsade-sketch/Nusantara-tunnel.git"|' "$CONF"
        fi
        grep -q '^LOCK_HOURS=' "$CONF" || echo 'LOCK_HOURS=3' >> "$CONF"
        grep -q '^EXPIRED_PURGE_DAYS=' "$CONF" || echo 'EXPIRED_PURGE_DAYS=5' >> "$CONF"
        grep -q '^IDLE_DISCONNECT_ENABLED=' "$CONF" || echo 'IDLE_DISCONNECT_ENABLED=0' >> "$CONF"
        grep -q '^IDLE_KICK_MINS=' "$CONF" || echo 'IDLE_KICK_MINS=5' >> "$CONF"
        grep -q '^AUTO_CLEAN_LOGS=' "$CONF" || echo 'AUTO_CLEAN_LOGS=1' >> "$CONF"
        grep -q '^AUTO_CLEAN_HOURS=' "$CONF" || echo 'AUTO_CLEAN_HOURS=6' >> "$CONF"
        grep -q '^LOW_RAM_MODE=' "$CONF" || echo 'LOW_RAM_MODE=0' >> "$CONF"
        echo "[+] Auto Lock saat ini: $(grep '^AUTO_KILL_LOCK=' "$CONF" || echo 'AUTO_KILL_LOCK=0') (1 = lock akun saat lewat Limit IP)."
    fi

    # Hardening BadVPN (cegah EMFILE 1024 FD spam 21GB syslog) & journald guard
    local PORT _bf _bp
    for PORT in 7100 7200 7300; do
        _bf="/etc/systemd/system/badvpn-${PORT}.service"
        if [[ -f "$_bf" ]] && ! grep -q '^LimitNOFILE=' "$_bf"; then
            sed -i '/^\[Service\]/a LimitNOFILE=65536\nLogRateLimitIntervalSec=30s\nLogRateLimitBurst=100' "$_bf"
        fi
    done
    for _bp in $(pgrep -x badvpn-udpgw 2>/dev/null || true); do
        prlimit --pid "$_bp" --nofile=65536:524288 >/dev/null 2>&1 || true
    done

    mkdir -p /etc/systemd/journald.conf.d
    cat > /etc/systemd/journald.conf.d/90-tunnel-guard.conf << 'JEOF'
[Journal]
SystemMaxUse=100M
RuntimeMaxUse=50M
RateLimitIntervalSec=30s
RateLimitBurst=1000
JEOF
    [[ -f /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf && ! -s /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf ]] && rm -f /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf
    systemctl restart systemd-journald >/dev/null 2>&1 || true
    journalctl --vacuum-size=100M >/dev/null 2>&1 || true
    return 0
}

# ---------------------------------------------------------------------
# STEP 7: Aktifkan layanan
# ---------------------------------------------------------------------
step_services() {
    # Self-heal ssh-accounts.db bila terpotong 0 byte
    [[ ! -s /etc/tunnel/ssh-accounts.db ]] && /usr/local/bin/ssh-mgr rebuild-db || true

    /usr/local/bin/xray-mgr ensure-config      # access log + ss-ws + ss-grpc + outbound 'blocked'
    /usr/local/bin/ssh-mgr ensure-openvpn      # OpenVPN UDP & TCP + status-version 2 + management socket
    /usr/local/bin/ssh-mgr sync-iptables || true

    cat > /etc/cron.d/tunnel-limit-guard << 'CRON'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
* * * * * root flock -n /run/tunnel-guard.lock /usr/local/bin/limit-guard >/dev/null 2>&1
@reboot root /usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1
CRON

    cat > /etc/cron.d/tunnel-auto-clean << 'CRON'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 */6 * * * root /usr/local/bin/tunnel-clean >/dev/null 2>&1
CRON
    systemctl daemon-reload
    systemctl enable --now ssh-ws ovpn-ws ohp-ssh ohp-openvpn >/dev/null 2>&1 || true
    systemctl restart ssh-ws ovpn-ws ohp-ssh ohp-openvpn >/dev/null 2>&1 || true
    [[ -f /etc/openvpn/tcp.conf ]] && systemctl enable --now openvpn@tcp >/dev/null 2>&1 || true
    [[ -f /etc/systemd/system/udp-custom.service ]] && systemctl enable --now udp-custom >/dev/null 2>&1 || true
    [[ -f /etc/systemd/system/slowdns.service ]] && systemctl enable --now slowdns >/dev/null 2>&1 || true
    netfilter-persistent save >/dev/null 2>&1 || true
    echo "[+] Layanan tunnel diaktifkan ulang."
    return 0
}

echo ""
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}   UPDATE DOCTOR BARMODS TUNNELING SERVER           ${NC}"
echo -e "${CYAN}====================================================${NC}"

# =====================================================================
# Daftar file yang disalin (sumber di repo | tujuan di server)
# =====================================================================
FILE_MAP=(
    "menu/tunnel-lib|/usr/local/lib/tunnel-lib"
    "plus/udp-custom.sh|/usr/local/lib/tunnel-plus/udp-custom.sh"
    "plus/slowdns.sh|/usr/local/lib/tunnel-plus/slowdns.sh"
    "menu/ssh-mgr|/usr/local/bin/ssh-mgr"
    "menu/xray-mgr|/usr/local/bin/xray-mgr"
    "menu/limit-guard|/usr/local/bin/limit-guard"
    "menu/tunnel-clean|/usr/local/bin/tunnel-clean"
    "sshws/ssh-ws|/usr/local/bin/ssh-ws"
    "sshws/ovpn-ws|/usr/local/bin/ovpn-ws"
    "sshws/ohp-handler|/usr/local/bin/ohp-handler"
    "menu/menu|/usr/bin/menu"
    "versi|/etc/tunnel/versi"
    "sshws/ssh-ws.service|/etc/systemd/system/ssh-ws.service"
    "sshws/ovpn-ws.service|/etc/systemd/system/ovpn-ws.service"
    "sshws/ohp-ssh.service|/etc/systemd/system/ohp-ssh.service"
    "sshws/ohp-openvpn.service|/etc/systemd/system/ohp-openvpn.service"
)

# =====================================================================
# Pengecekan: return 0 = perlu dijalankan, 1 = sudah beres (dilewati)
# =====================================================================
need_swap() {
    # Pernah dilewati (container/disk kurang/gagal): jangan dicoba ulang otomatis.
    # Hapus /etc/tunnel/.swap-skipped untuk mencoba lagi.
    [[ ! -f /etc/tunnel/.swap-skipped ]] || return 1
    [[ -z "$(swapon --noheadings --show=NAME 2>/dev/null)" ]] || return 1
    local virt
    virt=$(systemd-detect-virt --container 2>/dev/null || true)
    [[ -z "$virt" || "$virt" == "none" ]]
}

need_prepare() {
    local b
    for b in jq socat cron ip iptables ethtool flock prlimit pgrep; do
        command -v "$b" >/dev/null 2>&1 || return 0
    done
    if [[ -f /var/log/syslog ]]; then
        local sz
        sz=$(stat -c %s /var/log/syslog 2>/dev/null || echo 0)
        [[ "$sz" =~ ^[0-9]+$ && "$sz" -gt 209715200 ]] && return 0
    fi
    return 1
}

need_gotop() {
    ! command -v gotop >/dev/null 2>&1
}

need_files() {
    local pair
    for pair in "${FILE_MAP[@]}"; do
        cmp -s "$D/${pair%%|*}" "${pair##*|}" || return 0
    done
    return 1
}

need_proxy() {
    local HAP_CFG=/etc/haproxy/haproxy.cfg NGX_CFG=/etc/nginx/sites-available/tunneling cnt=0
    if [[ -f "$HAP_CFG" ]] && ! grep -q 'ft_ovpn_ssl' "$HAP_CFG"; then return 0; fi
    if [[ -f "$NGX_CFG" ]]; then
        cnt=$(grep -c 'location \^~ /backup/' "$NGX_CFG" 2>/dev/null || true)
        [[ "$cnt" =~ ^[0-9]+$ ]] || cnt=0
        if ! grep -q 'location /ovpn' "$NGX_CFG" || ! grep -q 'location = /ss-ws' "$NGX_CFG" \
           || ! grep -q '/ss-grpc' "$NGX_CFG" || [[ "$cnt" -lt 3 ]]; then
            return 0
        fi
    fi
    return 1
}

need_config() {
    local CONF=/etc/tunnel/config.conf k PORT _bf
    [[ -s "$CONF" ]] || return 0
    for k in SCRIPT_NAME BUG_HOST WS_RESPONSE WS_RESPONSE_COLOR BACKEND_URL REPO_URL LOCK_HOURS EXPIRED_PURGE_DAYS \
             IDLE_DISCONNECT_ENABLED IDLE_KICK_MINS AUTO_CLEAN_LOGS AUTO_CLEAN_HOURS LOW_RAM_MODE; do
        grep -q "^${k}=" "$CONF" || return 0
    done
    grep -q '^REPO_URL=""$' "$CONF" && return 0
    for PORT in 7100 7200 7300; do
        _bf="/etc/systemd/system/badvpn-${PORT}.service"
        if [[ -f "$_bf" ]] && ! grep -q '^LimitNOFILE=' "$_bf"; then return 0; fi
    done
    [[ -f /etc/systemd/journald.conf.d/90-tunnel-guard.conf ]] || return 0
    [[ -f /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf && ! -s /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf ]] && return 0
    return 1
}

# Layanan diaktifkan ulang hanya bila ada step lain yang berjalan, atau
# DB/cron hilang. PLAN_COUNT = jumlah step yang sudah masuk rencana.
need_services() {
    [[ "$PLAN_COUNT" -gt 0 ]] && return 0
    [[ -s /etc/tunnel/ssh-accounts.db ]] || return 0
    [[ -f /etc/cron.d/tunnel-limit-guard && -f /etc/cron.d/tunnel-auto-clean ]] || return 0
    return 1
}

# =====================================================================
# Susun rencana: hanya step yang benar-benar dibutuhkan
# =====================================================================
PLAN=()          # "judul|runner|fatal"
PLAN_COUNT=0
add_plan() {     # add_plan <needfn> <judul> <runner> [fatal]
    if "$1"; then
        PLAN+=("$2|$3|${4:-1}")
        PLAN_COUNT=${#PLAN[@]}
    else
        echo -e "  ${DIM}• sudah beres, dilewati: $2${NC}"
    fi
}

echo ""
echo -e "${DIM}Memeriksa apa yang perlu diperbarui...${NC}"
add_plan need_swap      "Swapfile 2GB"                      "$D/install/swap.sh"  0
add_plan need_prepare   "Persiapan sistem & dependensi"     step_prepare
add_plan need_gotop     "gotop (monitor sistem ringan)"     "$D/install/gotop.sh" 0
add_plan need_files     "Perbarui menu, manager & service"  step_files
add_plan need_proxy     "Sinkron HAProxy & Nginx"           step_proxy
add_plan need_config    "Config & hardening"                step_config
add_plan need_services  "Aktifkan layanan"                  step_services

if [[ ${#PLAN[@]} -eq 0 ]]; then
    echo ""
    echo -e "${GREEN}${BAR_HEAVY}${NC}"
    echo -e "  ${GREEN}${BOLD}✔ SUDAH TERBARU${NC}  versi $(cat "$D/versi" 2>/dev/null || echo ?)  ${DIM}— tidak ada yang perlu diperbarui${NC}"
    echo -e "${GREEN}${BAR_HEAVY}${NC}"
    exit 0
fi

TOTAL_STEPS=${#PLAN[@]}
for entry in "${PLAN[@]}"; do
    IFS='|' read -r _title _runner _fatal <<< "$entry"
    run_step "$_title" "$_runner" "$_fatal"
done

echo ""
echo -e "${GREEN}${BAR_HEAVY}${NC}"
echo -e "  ${GREEN}${BOLD}✔ UPDATE SELESAI${NC}  versi $(cat "$D/versi" 2>/dev/null || echo ?)  ${DIM}— ketik: menu${NC}"
echo -e "${GREEN}${BAR_HEAVY}${NC}"
