#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
YELLOW="${YELLOW:-\033[0;33m}"
NC="${NC:-\033[0m}"


cp "${REPO_DIR}/sshws/ohp-handler" /usr/local/bin/ohp-handler
cp "${REPO_DIR}/sshws/ovpn-ws" /usr/local/bin/ovpn-ws
chmod +x /usr/local/bin/ohp-handler /usr/local/bin/ovpn-ws

cp "${REPO_DIR}/sshws/ovpn-ws.service" /etc/systemd/system/ovpn-ws.service
cp "${REPO_DIR}/sshws/ohp-ssh.service" /etc/systemd/system/ohp-ssh.service
cp "${REPO_DIR}/sshws/ohp-openvpn.service" /etc/systemd/system/ohp-openvpn.service

systemctl daemon-reload
systemctl enable --now ovpn-ws ohp-ssh ohp-openvpn > /dev/null 2>&1 || true
