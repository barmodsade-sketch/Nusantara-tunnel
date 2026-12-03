#!/usr/bin/env bash
set -euo pipefail
REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

cat <<'EOF' > /etc/sysctl.d/99-tunnel.conf
net.ipv4.ip_forward=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sysctl --system > /dev/null 2>&1

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

# iptables-persistent: jawab otomatis supaya tidak muncul dialog
echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections 2>/dev/null || true
echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections 2>/dev/null || true

apt-get update -y
apt-get upgrade "${APT_OPTS[@]}"

# Semua paket yang dipakai script (installer, menu, ssh-mgr, xray-mgr, limit-guard)
apt-get install "${APT_OPTS[@]}" \
    curl wget git ca-certificates openssl unzip \
    jq socat cron util-linux procps iproute2 iptables ethtool \
    netfilter-persistent iptables-persistent \
    openvpn easy-rsa vnstat \
    nginx haproxy cmake build-essential
systemctl enable --now cron > /dev/null 2>&1 || true
systemctl enable --now vnstat > /dev/null 2>&1 || true

grep -qx '/bin/false' /etc/shells || echo '/bin/false' >> /etc/shells
cp "${REPO_DIR}/config/banner.txt" /etc/issue.net
mkdir -p /etc/ssh/sshd_config.d
cp "${REPO_DIR}/config/sshd-tunnel.conf" /etc/ssh/sshd_config.d/99-tunnel.conf

# Filter algoritma legacy sesuai versi OpenSSH pada OS (Ubuntu 20/22/24/26, Debian 11/12/13)
filter_ssh_algos() {
    local qtype="$1" list="$2" supported="" item out=""
    supported=$(ssh -Q "$qtype" 2>/dev/null || true)
    [[ -z "$supported" ]] && { printf '%s' "$list"; return 0; }
    local IFS=','
    for item in $list; do
        if grep -qx "$item" <<< "$supported"; then
            out+="${out:+,}${item}"
        fi
    done
    printf '%s' "$out"
}

_kex=$(filter_ssh_algos kex "diffie-hellman-group14-sha1,diffie-hellman-group1-sha1,diffie-hellman-group-exchange-sha1,diffie-hellman-group-exchange-sha256")
_key=$(filter_ssh_algos key "ssh-rsa")
_ciph=$(filter_ssh_algos cipher "aes128-cbc,aes192-cbc,aes256-cbc,3des-cbc")
_mac=$(filter_ssh_algos mac "hmac-sha1,hmac-sha1-96")

sed -i '/^\(KexAlgorithms\|HostKeyAlgorithms\|PubkeyAcceptedAlgorithms\|PubkeyAcceptedKeyTypes\|Ciphers\|MACs\) /d' /etc/ssh/sshd_config.d/99-tunnel.conf
if [[ -n "$_kex" ]];  then echo "KexAlgorithms +${_kex}" >> /etc/ssh/sshd_config.d/99-tunnel.conf; fi
if [[ -n "$_key" ]];  then echo "HostKeyAlgorithms +${_key}" >> /etc/ssh/sshd_config.d/99-tunnel.conf; fi
if [[ -n "$_key" ]];  then echo "PubkeyAcceptedAlgorithms +${_key}" >> /etc/ssh/sshd_config.d/99-tunnel.conf; fi
if [[ -n "$_ciph" ]]; then echo "Ciphers +${_ciph}" >> /etc/ssh/sshd_config.d/99-tunnel.conf; fi
if [[ -n "$_mac" ]];  then echo "MACs +${_mac}" >> /etc/ssh/sshd_config.d/99-tunnel.conf; fi

# Kompatibilitas OpenSSH < 8.5 (Ubuntu 20.04 / Debian 11): PubkeyAcceptedAlgorithms -> PubkeyAcceptedKeyTypes
if ! sshd -t >/dev/null 2>&1; then
    sed -i 's/^PubkeyAcceptedAlgorithms /PubkeyAcceptedKeyTypes /' /etc/ssh/sshd_config.d/99-tunnel.conf
fi
for _dir in PubkeyAcceptedAlgorithms PubkeyAcceptedKeyTypes HostKeyAlgorithms KexAlgorithms Ciphers MACs; do
    sshd -t >/dev/null 2>&1 && break
    _sshd_err=$(sshd -t 2>&1 || true)
    if grep -qi "$_dir" <<< "$_sshd_err"; then
        sed -i "/^${_dir} /d" /etc/ssh/sshd_config.d/99-tunnel.conf
    fi
done
# Pastikan sshd_config menyertakan sshd_config.d di bagian atas agar tidak terjebak di dalam blok Match
if [[ -f /etc/ssh/sshd_config ]] && ! grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config; then
    _sshd_tmp=$(mktemp)
    { printf 'Include /etc/ssh/sshd_config.d/*.conf\n\n'; cat /etc/ssh/sshd_config; } > "$_sshd_tmp"
    chmod --reference=/etc/ssh/sshd_config "$_sshd_tmp" 2>/dev/null || chmod 644 "$_sshd_tmp"
    mv -f "$_sshd_tmp" /etc/ssh/sshd_config
fi

# Ubuntu 24.04 / 26.04: matikan ssh.socket agar multi-port (22, 109, 143, 442) langsung aktif
if systemctl list-unit-files ssh.socket >/dev/null 2>&1; then
    if systemctl is-enabled ssh.socket >/dev/null 2>&1 || systemctl is-active ssh.socket >/dev/null 2>&1; then
        systemctl disable --now ssh.socket >/dev/null 2>&1 || true
        systemctl enable ssh.service >/dev/null 2>&1 || true
    fi
fi

sshd -t && (systemctl restart ssh 2>/dev/null || systemctl restart sshd)

# Batasi ukuran & rate-limit systemd-journald agar spam log tidak pernah memenuhi disk / CPU 100%
mkdir -p /etc/systemd/journald.conf.d
cat <<'EOF' > /etc/systemd/journald.conf.d/90-tunnel-guard.conf
[Journal]
SystemMaxUse=100M
RuntimeMaxUse=50M
RateLimitIntervalSec=30s
RateLimitBurst=1000
EOF
systemctl restart systemd-journald >/dev/null 2>&1 || true
