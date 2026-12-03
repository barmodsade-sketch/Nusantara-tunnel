#!/usr/bin/env bash
# Pasang gotop (monitor sistem TUI, binary tunggal Go, ringan) dari rilis resmi.
# Tidak fatal: kalau gagal, menu Monitoring System memakai tampilan bawaan.
set -uo pipefail

GOTOP_VERSION="${GOTOP_VERSION:-4.2.0}"
GREEN="${GREEN:-\033[0;32m}"; YELLOW="${YELLOW:-\033[0;33m}"; NC="${NC:-\033[0m}"

echo -e "${YELLOW}[+] Memasang gotop v${GOTOP_VERSION} (monitor sistem ringan)...${NC}"

if command -v gotop >/dev/null 2>&1; then
    echo -e "${GREEN}[+] gotop sudah terpasang, dilewati.${NC}"
    exit 0
fi

case "$(uname -m)" in
    x86_64|amd64)  g_arch="amd64" ;;
    aarch64|arm64) g_arch="arm64" ;;
    armv7l)        g_arch="arm7" ;;
    i386|i686)     g_arch="386" ;;
    *) echo -e "${YELLOW}[!] Arsitektur $(uname -m) tidak didukung gotop, dilewati.${NC}"; exit 0 ;;
esac

tmpd=$(mktemp -d)
url="https://github.com/xxxserxxx/gotop/releases/download/v${GOTOP_VERSION}/gotop_v${GOTOP_VERSION}_linux_${g_arch}.tgz"

if curl -fsSL --retry 2 --max-time 60 "$url" -o "${tmpd}/gotop.tgz" \
   && tar -xzf "${tmpd}/gotop.tgz" -C "$tmpd" gotop \
   && install -m 755 "${tmpd}/gotop" /usr/local/bin/gotop \
   && /usr/local/bin/gotop --version >/dev/null 2>&1; then
    echo -e "${GREEN}[+] gotop terpasang di /usr/local/bin/gotop${NC}"
else
    rm -f /usr/local/bin/gotop 2>/dev/null || true
    echo -e "${YELLOW}[!] Gagal memasang gotop, menu memakai tampilan bawaan.${NC}"
fi
rm -rf "$tmpd"
exit 0
