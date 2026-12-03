#!/usr/bin/env bash
set -euo pipefail
DEFAULT_IFACE="${DEFAULT_IFACE:-$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1 || true)}"
[[ -z "$DEFAULT_IFACE" ]] && DEFAULT_IFACE="eth0"

mkdir -p /etc/openvpn/easy-rsa /var/log/openvpn /etc/openvpn/server
if [[ ! -f /etc/openvpn/server/ca.crt || ! -f /etc/openvpn/server/ta.key ]]; then
    rm -rf /etc/openvpn/easy-rsa/pki /etc/openvpn/easy-rsa/vars
    cp -rf /usr/share/easy-rsa/* /etc/openvpn/easy-rsa/
    cd /etc/openvpn/easy-rsa
    rm -f vars
    EASYRSA_BATCH=1 ./easyrsa --batch init-pki >/dev/null
    EASYRSA_BATCH=1 EASYRSA_REQ_CN=vpnserver ./easyrsa --batch build-ca nopass >/dev/null
    EASYRSA_BATCH=1 ./easyrsa --batch build-server-full server nopass >/dev/null
    EASYRSA_BATCH=1 ./easyrsa --batch gen-dh >/dev/null
    openvpn --genkey --secret /etc/openvpn/ta.key 2>/dev/null || openvpn --genkey secret /etc/openvpn/ta.key
    cp pki/ca.crt pki/issued/server.crt pki/private/server.key pki/dh.pem /etc/openvpn/server/
    cp /etc/openvpn/ta.key /etc/openvpn/server/
fi

OVPN_PAM="/usr/lib/openvpn/openvpn-plugin-auth-pam.so"
if [[ ! -f "$OVPN_PAM" ]]; then
    OVPN_PAM=$(find /usr/lib /usr/lib64 -name 'openvpn-plugin-auth-pam.so' 2>/dev/null | head -n1 || true)
    [[ -z "$OVPN_PAM" ]] && OVPN_PAM="/usr/lib/openvpn/openvpn-plugin-auth-pam.so"
fi

# OpenVPN 2.5/2.6 (Ubuntu 22/24/26, Debian 12/13) membutuhkan data-ciphers agar AES-256-CBC tetap kompatibel
OVPN_CIPHER_EXTRA=""
OVPN_VER=$( (openvpn --version 2>/dev/null || true) | awk 'NR==1{print $2}' )
[[ -z "$OVPN_VER" ]] && OVPN_VER="2.4"
if [[ "$(printf '%s\n2.5\n' "$OVPN_VER" | sort -V | head -n1)" == "2.5" ]]; then
    OVPN_CIPHER_EXTRA=$'data-ciphers AES-256-GCM:AES-128-GCM:AES-256-CBC\ndata-ciphers-fallback AES-256-CBC'
fi

cat <<EOF > /etc/openvpn/server.conf
port 1194
proto udp
dev tun
ca   /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key  /etc/openvpn/server/server.key
dh   /etc/openvpn/server/dh.pem
tls-auth /etc/openvpn/server/ta.key 0
server 10.9.0.0 255.255.255.0
ifconfig-pool-persist /var/log/openvpn/ipp.txt
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
cipher AES-256-CBC
${OVPN_CIPHER_EXTRA}
user nobody
group nogroup
persist-key
persist-tun
status /var/log/openvpn/openvpn-status.log 10
status-version 2
management /run/openvpn-server.sock unix
verb 3
plugin ${OVPN_PAM} login
verify-client-cert none
username-as-common-name
EOF

cat <<EOF > /etc/openvpn/tcp.conf
port 1194
proto tcp
dev tun
ca   /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key  /etc/openvpn/server/server.key
dh   /etc/openvpn/server/dh.pem
tls-auth /etc/openvpn/server/ta.key 0
server 10.9.1.0 255.255.255.0
ifconfig-pool-persist /var/log/openvpn/ipp-tcp.txt
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
cipher AES-256-CBC
${OVPN_CIPHER_EXTRA}
user nobody
group nogroup
persist-key
persist-tun
status /var/log/openvpn/openvpn-tcp-status.log 10
status-version 2
management /run/openvpn-tcp.sock unix
verb 3
plugin ${OVPN_PAM} login
verify-client-cert none
username-as-common-name
EOF

iptables -t nat -C POSTROUTING -s 10.9.0.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || \
    iptables -t nat -A POSTROUTING -s 10.9.0.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || true
iptables -t nat -C POSTROUTING -s 10.9.1.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || \
    iptables -t nat -A POSTROUTING -s 10.9.1.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || true
systemctl enable --now openvpn@server >/dev/null 2>&1 || true
systemctl enable --now openvpn@tcp >/dev/null 2>&1 || true

DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' /etc/nginx/sites-available/tunneling 2>/dev/null | head -n1 || true)
[[ "$DOMAIN" == "yourdomain.com" || -z "$DOMAIN" ]] && DOMAIN="${MY_IP:-127.0.0.1}"

write_ovpn_client() {
    local out="$1" proto="$2" port="$3" extra="${4:-}"
    cat > "$out" << OVPNEOF
client
dev tun
proto ${proto}
remote ${DOMAIN} ${port}
${extra}resolv-retry infinite
nobind
persist-key
persist-tun
auth-user-pass
cipher AES-256-CBC
remote-cert-tls server
key-direction 1
verb 3
<ca>
$(cat /etc/openvpn/server/ca.crt)
</ca>
<tls-auth>
$(cat /etc/openvpn/server/ta.key)
</tls-auth>
OVPNEOF
}

mkdir -p /etc/openvpn/client
write_ovpn_client /etc/openvpn/client/client-udp-1194.ovpn udp 1194
write_ovpn_client /etc/openvpn/client/client-tcp-1194.ovpn tcp 1194
write_ovpn_client /etc/openvpn/client/client-ssl-990.ovpn  tcp 990  "# OpenVPN SSL via HAProxy (:990)"$'\n'
write_ovpn_client /etc/openvpn/client/client-ws-ssl.ovpn   tcp 443  "# OpenVPN WebSocket SSL via Nginx/HAProxy (:443 path /ovpn)"$'\n'
