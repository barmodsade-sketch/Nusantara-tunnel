#!/usr/bin/env bash
set -euo pipefail

if [[ ! -f /usr/local/bin/badvpn-udpgw ]]; then
    cd /tmp
    rm -rf /tmp/badvpn 2>/dev/null || true
    git clone --depth 1 https://github.com/ambrop72/badvpn.git
    cd badvpn && mkdir -p build && cd build
    cmake .. -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 > /dev/null
    make install > /dev/null
    cd /tmp && find /tmp/badvpn -depth -delete 2>/dev/null || true
fi

for PORT in 7100 7200 7300; do
cat <<EOF > /etc/systemd/system/badvpn-${PORT}.service
[Unit]
Description=BadVPN UDP Gateway Port ${PORT}
After=network.target

[Service]
LimitNOFILE=65536
LogRateLimitIntervalSec=30s
LogRateLimitBurst=100
ExecStart=/usr/local/bin/badvpn-udpgw --listen-addr 127.0.0.1:${PORT} --max-clients 1000 --max-connections-for-client 100
Restart=always

[Install]
WantedBy=multi-user.target
EOF
done
systemctl daemon-reload
for PORT in 7100 7200 7300; do
    systemctl enable --now "badvpn-${PORT}" > /dev/null 2>&1
done
