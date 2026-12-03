#!/usr/bin/env bash
# Buat swapfile 2GB otomatis (idempotent, tidak fatal bila gagal).
set -uo pipefail
GREEN="${GREEN:-\033[0;32m}"; YELLOW="${YELLOW:-\033[0;33m}"; NC="${NC:-\033[0m}"

SWAP_FILE="${SWAP_FILE:-/swapfile}"
SWAP_MB="${SWAP_MB:-2048}"
SKIP_MARK="/etc/tunnel/.swap-skipped"

# Catat alasan skip supaya update.sh tidak mencoba ulang tiap kali.
# Hapus file ini untuk memaksa percobaan ulang.
mark_skip() {
    mkdir -p /etc/tunnel 2>/dev/null || return 0
    echo "$1" > "$SKIP_MARK" 2>/dev/null || true
}

echo -e "${YELLOW}[+] Menyiapkan swapfile ${SWAP_MB}MB...${NC}"

# Sudah ada swap aktif (file atau partisi): jangan ditimpa.
if [[ -n "$(swapon --noheadings --show=NAME 2>/dev/null)" ]]; then
    echo -e "${GREEN}[+] Swap sudah aktif, dilewati:${NC}"
    swapon --show 2>/dev/null || true
    exit 0
fi

# Container/OpenVZ/LXC biasanya tidak boleh membuat swap.
virt=$(systemd-detect-virt --container 2>/dev/null || true)
if [[ -n "$virt" && "$virt" != "none" ]]; then
    echo -e "${YELLOW}[!] Terdeteksi container (${virt}), swap dilewati.${NC}"
    mark_skip "container:${virt}"
    exit 0
fi

# Pastikan ruang disk cukup (sisakan minimal 1GB di luar swap).
avail_mb=$(df -Pm "$(dirname "$SWAP_FILE")" 2>/dev/null | awk 'NR==2{print $4}')
if [[ -z "$avail_mb" || ! "$avail_mb" =~ ^[0-9]+$ || "$avail_mb" -lt $((SWAP_MB + 1024)) ]]; then
    echo -e "${YELLOW}[!] Ruang disk tidak cukup untuk swap ${SWAP_MB}MB (sisa ${avail_mb:-?}MB), dilewati.${NC}"
    mark_skip "disk:${avail_mb:-?}MB"
    exit 0
fi

rm -f "$SWAP_FILE" 2>/dev/null || true
fstype=$(stat -f -c %T "$(dirname "$SWAP_FILE")" 2>/dev/null || echo unknown)

if [[ "$fstype" == "btrfs" ]]; then
    # Btrfs: file harus NOCOW dan tidak boleh dialokasi dengan fallocate biasa.
    : > "$SWAP_FILE"
    chattr +C "$SWAP_FILE" 2>/dev/null || true
    dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$SWAP_MB" status=none
elif ! fallocate -l "${SWAP_MB}M" "$SWAP_FILE" 2>/dev/null; then
    dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$SWAP_MB" status=none
fi

chmod 600 "$SWAP_FILE"
if mkswap "$SWAP_FILE" >/dev/null 2>&1 && swapon "$SWAP_FILE" 2>/dev/null; then
    grep -qE "^${SWAP_FILE}[[:space:]]" /etc/fstab 2>/dev/null \
        || echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
    printf 'vm.swappiness=10\nvm.vfs_cache_pressure=50\n' > /etc/sysctl.d/99-swap.conf
    sysctl -p /etc/sysctl.d/99-swap.conf >/dev/null 2>&1 || true
    echo -e "${GREEN}[+] Swapfile ${SWAP_MB}MB aktif di ${SWAP_FILE}${NC}"
    rm -f "$SKIP_MARK" 2>/dev/null || true
else
    rm -f "$SWAP_FILE" 2>/dev/null || true
    echo -e "${YELLOW}[!] Gagal mengaktifkan swap (kernel/filesystem tidak mendukung), dilewati.${NC}"
    mark_skip "mkswap-swapon-gagal"
fi
exit 0
