#!/usr/bin/env bash
# =========================================================================
# DOCTOR BARMODS — MULTI-PROTOCOL TUNNELING SUITE (100% PURE BASH)
# Target: Ubuntu 20.04/22.04/24.04/26.04 | Debian 11/12/13
# =========================================================================
set -euo pipefail

export GREEN='\033[0;32m'
export CYAN='\033[0;36m'
export YELLOW='\033[0;33m'
export RED='\033[0;31m'
export NC='\033[0m'

[[ $EUID -ne 0 ]] && echo -e "${RED}Wajib dijalankan sebagai root!${NC}" && exit 1

# Deteksi OS & validasi target (Ubuntu 20/22/24/26 | Debian 11/12/13)
OS_ID=""; OS_VERSION=""; OS_MAJOR=""; OS_PRETTY="Unknown"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    OS_ID="${ID,,}"
    OS_VERSION="${VERSION_ID:-}"
    OS_MAJOR="${OS_VERSION%%.*}"
    OS_PRETTY="${PRETTY_NAME:-${OS_ID} ${OS_VERSION}}"
fi

OS_SUPPORTED=0
case "${OS_ID}:${OS_MAJOR}" in
    ubuntu:20|ubuntu:22|ubuntu:24|ubuntu:26) OS_SUPPORTED=1 ;;
    debian:11|debian:12|debian:13)           OS_SUPPORTED=1 ;;
esac

if [[ "$OS_SUPPORTED" -ne 1 && "${FORCE_OS:-0}" != "1" ]]; then
    echo -e "${RED}[-] OS tidak didukung: ${OS_PRETTY}${NC}"
    echo -e "${YELLOW}[!] Target OS yang didukung: Ubuntu 20/22/24/26 | Debian 11/12/13${NC}"
    echo -e "    (Jika tetap ingin memaksa: FORCE_OS=1 bash $0)"
    exit 1
fi
export OS_ID OS_VERSION OS_MAJOR OS_PRETTY

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

IS_TTY=0; [[ -t 1 ]] && IS_TTY=1
INSTALL_LOG="/var/log/tunnel-install.log"
: > "$INSTALL_LOG" 2>/dev/null || INSTALL_LOG="/tmp/tunnel-install.log"
exec > >(tee -a "$INSTALL_LOG") 2>&1

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
CLONED_TMP=0
on_exit() {
    local rc=$?
    [[ "$CLONED_TMP" -eq 1 && -d "${REPO_DIR:-}" ]] && rm -rf "$REPO_DIR" 2>/dev/null || true
    if [[ $rc -eq 0 && "$CLONED_TMP" -eq 1 && "$(basename "$SCRIPT_PATH")" == "handler-install.sh" && -f "$SCRIPT_PATH" ]]; then
        rm -f "$SCRIPT_PATH" 2>/dev/null || true
    fi
    if [[ $rc -ne 0 ]]; then
        echo ""
        echo -e "${RED}[!] Instalasi gagal (exit code ${rc}). Cek log: ${INSTALL_LOG}${NC}"
    fi
    if [[ -n "${STY:-}" && -t 0 ]]; then
        echo ""
        read -rp "Tekan Enter untuk menutup screen..." _ || true
    fi
}
trap on_exit EXIT

if [[ -f "${SCRIPT_DIR}/install/system.sh" ]]; then
    export REPO_DIR="$SCRIPT_DIR"
else
    if [[ -z "${REPO_URL:-}" ]]; then
        echo -e "${RED}[-] Folder installer lokal tidak ditemukan dan REPO_URL belum diatur.${NC}"
        echo -e "${YELLOW}[!] Ekstrak seluruh paket tunnel.zip lalu jalankan 'bash setup.sh' dari dalam folder tun-main,${NC}"
        echo -e "${YELLOW}    atau jalankan dengan: REPO_URL=\"https://github.com/<user>/<repo>.git\" bash $0${NC}"
        exit 1
    fi
    export REPO_DIR="/tmp/tun-install"
    CLONED_TMP=1
    rm -rf "$REPO_DIR" 2>/dev/null || find "$REPO_DIR" -depth -delete 2>/dev/null || true
    echo -e "${YELLOW}[0/8] Menyiapkan paket awal & mengunduh installer...${NC}"
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
        git curl ca-certificates iproute2 >/dev/null 2>&1
    git clone --depth 1 "$REPO_URL" "$REPO_DIR"
fi

export MY_IP
MY_IP=$(curl -s4 --max-time 5 icanhazip.com 2>/dev/null || curl -s4 --max-time 5 ifconfig.me 2>/dev/null || ip -4 addr show scope global 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1 || true)
[[ -z "$MY_IP" ]] && MY_IP="127.0.0.1"
export DEFAULT_IFACE
DEFAULT_IFACE=$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1 || true)
[[ -z "$DEFAULT_IFACE" ]] && DEFAULT_IFACE="eth0"

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}   DOCTOR BARMODS — TUNNELING SERVER INSTALLER      ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo -e "  OS        : ${YELLOW}${OS_PRETTY}${NC}"
echo -e "  IP Server : ${YELLOW}${MY_IP}${NC}"
echo -e "  Versi     : ${YELLOW}$(cat "${REPO_DIR}/versi" 2>/dev/null || echo 1.0.0)${NC}"
echo ""

TOTAL_STEPS=8
# shellcheck disable=SC1091
source "${REPO_DIR}/install/ui.sh"

run_step "Swapfile 2GB"                         "${REPO_DIR}/install/swap.sh"          0
run_step "Sistem, BBR, Dependencies & OpenSSH"  "${REPO_DIR}/install/system.sh"
run_step "gotop (monitor sistem ringan)"        "${REPO_DIR}/install/gotop.sh"         0
run_step "BadVPN UDPGW (7100/7200/7300)"        "${REPO_DIR}/install/badvpn.sh"
run_step "SSH-WS, acme.sh, Nginx & HAProxy"     "${REPO_DIR}/install/nginx-haproxy.sh"
run_step "OpenVPN (UDP/TCP/SSL/WS-SSL)"         "${REPO_DIR}/install/vpn.sh"
run_step "OpenVPN-WS & OHP Server"              "${REPO_DIR}/install/ohp.sh"
run_step "Xray-Core, Managers & Menu"           "${REPO_DIR}/install/xray.sh"

netfilter-persistent save > /dev/null 2>&1 || true

DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' /etc/nginx/sites-available/tunneling 2>/dev/null | head -n1 || true)
[[ -z "$DOMAIN" || "$DOMAIN" == "yourdomain.com" ]] && DOMAIN="$MY_IP"
DEFAULT_UUID=$(jq -r '.inbounds[0].settings.clients[0].id // "-"' /usr/local/etc/xray/config.json 2>/dev/null || echo "-")

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}[V] INSTALASI BERHASIL! SEMUA SERVICE AKTIF!        ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo -e "  IP Server    : ${YELLOW}${MY_IP}${NC}"
echo -e "  Domain       : ${YELLOW}${DOMAIN}${NC} (ganti via menu -> Features -> Change Domain)"
echo ""
echo -e "  OpenSSH      : ${CYAN}22 | 109 | 143 | 442${NC}"
echo -e "  SSH SSL      : ${CYAN}443 (Direct SSL/TLS -> OpenSSH)${NC}"
echo -e "  SSH-WS       : ${CYAN}80 / 443 (/, /ssh-ws, /trace, split CDN)${NC}"
echo -e "  OHP SSH      : ${CYAN}8181 (Open HTTP Puncher -> OpenSSH)${NC}"
echo -e "  OHP OpenVPN  : ${CYAN}8383 (Open HTTP Puncher -> OpenVPN TCP)${NC}"
echo -e "  BadVPN UDP   : ${CYAN}7100 | 7200 | 7300${NC}"
echo -e "  OpenVPN      : ${CYAN}1194 UDP/TCP | 990 SSL | 443 /ovpn WS-SSL${NC}"
echo -e "  Extra Addon  : ${CYAN}UDP Custom & SlowDNS (via menu -> [09] Extra Packages)${NC}"
echo ""
echo -e "  Xray WS      : ${CYAN}80/443 (/vless, /vmess, /trojan, /ss-ws)${NC}"
echo -e "  Xray gRPC    : ${CYAN}443 H2 (vless-grpc, vmess-grpc, trojan-grpc, ss-grpc)${NC}"
echo -e "  Xray HU      : ${CYAN}80/443 (/vless-hu, /vmess-hu, /trojan-hu)${NC}"
echo -e "  Xray XHTTP   : ${CYAN}80/443 (/vless-xhttp, /vmess-xhttp, /trojan-xhttp)${NC}"
echo -e "  Shadowsocks  : ${CYAN}8388 (Non-WS) | 80/443 (/ss-ws) | 443 H2 (ss-grpc)${NC}"
echo ""
echo -e "  UUID Default : ${YELLOW}${DEFAULT_UUID}${NC}"
echo -e "  Ketik ${GREEN}'menu'${NC} di terminal untuk panel kontrol!"
echo -e "${CYAN}====================================================${NC}"
