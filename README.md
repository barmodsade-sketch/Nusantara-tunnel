# Doctor Barmods — Multi-Protocol Tunneling Suite (100% Pure Bash)

Autoscript tunneling server **Doctor Barmods** — **100% pure Bash (tanpa Python)** untuk Ubuntu 20.04/22.04/24.04/26.04 & Debian 11/12/13.

## Struktur Folder
```text
.
├── setup.sh                  # Installer utama
├── versi                     # Versi script
├── update.sh                 # Update menu/manager tanpa install ulang (akun aman)
├── config/
│   ├── banner.txt            # Banner OpenSSH (/etc/issue.net)
│   ├── haproxy.cfg           # HAProxy ALPN (:443 h2/http1.1/SSH-SSL) & OpenVPN SSL (:990)
│   ├── nginx-tunneling.conf  # Nginx reverse proxy (:80, :8443, :8444)
│   └── sshd-tunnel.conf      # OpenSSH multi-port & legacy KEX
├── install/
│   ├── ui.sh                 # Pustaka tampilan step-by-step installer
│   ├── swap.sh               # Swapfile 2GB otomatis (idempotent)
│   ├── system.sh             # BBR, dependencies, vnstat, OpenSSH
│   ├── gotop.sh              # Monitor sistem ringan (TUI)
│   ├── badvpn.sh             # BadVPN UDPGW (7100, 7200, 7300)
│   ├── nginx-haproxy.sh      # ssh-ws, acme.sh, Nginx, HAProxy
│   ├── vpn.sh                # OpenVPN (UDP/TCP/SSL/WS-SSL PAM)
│   ├── ohp.sh                # OpenVPN-WS (:2083) & OHP Server (SSH :8181, OpenVPN :8383)
│   ├── udp-custom.sh         # Wrapper add-on SSH UDP Custom (:36712)
│   └── xray.sh               # Xray-Core, managers, limit-guard, menu
├── plus/
│   ├── udp-custom.sh         # Add-on SSH UDP Custom (:36712)
│   └── slowdns.sh            # Add-on SlowDNS / DNSTT (:53 -> :5300)
├── sshws/
│   ├── ssh-ws                # Pure-Bash Enhanced SSH-WS proxy
│   ├── ssh-ws.service        # Systemd unit ssh-ws (:2082)
│   ├── ovpn-ws               # Pure-Bash OpenVPN WebSocket proxy
│   ├── ovpn-ws.service       # Systemd unit ovpn-ws (:2083)
│   ├── ohp-handler           # Pure-Bash Open HTTP Puncher handler
│   ├── ohp-ssh.service       # Systemd unit OHP SSH (:8181 -> OpenSSH :22)
│   └── ohp-openvpn.service   # Systemd unit OHP OpenVPN (:8383 -> OpenVPN TCP :1194)
└── menu/
    ├── tunnel-lib            # Fungsi bersama (warna, tabel Check Users, helper kuota)
    ├── menu                  # Panel kontrol interaktif
    ├── ssh-mgr               # Pengelola akun SSH/OVPN + Limit IP & Kuota
    ├── xray-mgr              # Pengelola akun Xray per-UUID + Limit IP & Kuota
    ├── limit-guard           # Penegak Limit IP & Kuota otomatis (cron 1m)
    └── tunnel-clean          # Pembersih log & cache otomatis (cron)
```

## Fitur Utama
- **OpenSSH Multi-Port (`22`, `109`, `143`, `442`)**: Banner + algoritma legacy (`diffie-hellman-group14-sha1`, `ssh-rsa`, `aes128-cbc`) untuk client Android.
- **Universal `ssh-ws` (`80` & `443`)**: Mendukung semua variasi payload (`/`, `/ssh-ws`, `/trace`, `/cdn-cgi/trace`, double/split payload CDN, `Upgrade: ws` maupun `websocket`).
- **SSH UDP Custom (`36712/UDP`)**: Autentikasi password sistem + iptables redirect aman mengecualikan port UDP aktif (`53`, `68`, `1194`, `7100-7300`, `8388`, `36712`).
- **OHP Server (Open HTTP Puncher)**: OHP OpenSSH (`8181`) & OHP OpenVPN (`8383`), pure Bash + `socat`.
- **HAProxy (`:443`, `:990`) ALPN `h2,http/1.1` + Nginx (`:80`, `:8443`, `:8444` proxy_protocol)**: Real-IP forwarding untuk SSH-SSL Direct, OpenVPN SSL (`:990`), OpenVPN WS-SSL (`/ovpn`), HTTP/1.1, dan HTTP/2.
- **Xray Core (`WS`, `gRPC`, `HTTPUpgrade`, `XHTTP`, `Shadowsocks`)**:
  - WS (`80`/`443`): `/vless`, `/vmess`, `/trojan`, `/ss-ws`
  - gRPC (`443` H2): `vless-grpc`, `vmess-grpc`, `trojan-grpc`, `ss-grpc`
  - HTTPUpgrade (`80`/`443`): `/vless-hu`, `/vmess-hu`, `/trojan-hu`
  - XHTTP (`80`/`443`): `/vless-xhttp`, `/vmess-xhttp`, `/trojan-xhttp`
  - Shadowsocks Non-WS (`8388` `chacha20-ietf-poly1305`) + WS (`/ss-ws`) + gRPC (`ss-grpc`)
- **OpenVPN Lengkap (PAM Auth)** terpadu dengan akun SSH:
  - UDP `1194` (`10.9.0.0/24`)
  - TCP `1194` (`10.9.1.0/24`)
  - SSL `990` (via HAProxy)
  - WS-SSL `443 /ovpn` (via `ovpn-ws` `:2083`)
- **Extra Packages (`plus/`)**: Add-on opsional install/uninstall langsung dari menu `[09] Extra Packages` (SSH UDP Custom `:36712` & SlowDNS/DNSTT untuk HTTP Custom & 1ftTunnel).
- **BadVPN (`7100/7200/7300`)** + panel status live `[ RUNNING SERVICE MONITOR ]` (32+ layanan).
- **SSL Otomatis via `acme.sh`** (Let's Encrypt, pure shell) + verifikasi DNS 1–30x.
- **Limit IP & Limit Kuota GB (`0 = unlimited`)** + **Trial per Menit** untuk SSH/WS/OVPN dan Xray (VMess, VLESS, Trojan, Shadowsocks per-user).
- **Check Users**: tabel `Username | Kuota (pakai/limit) | Limit IP | Login IP` di menu SSH & Xray.
- **Limit IP**: melebihi batas => akun di-**lock `LOCK_HOURS` jam** (atur di menu *Auto Lock*), lalu dibuka otomatis.
- **Kuota habis**: akun **tidak di-lock**; koneksi tetap hidup tetapi internetnya diblokir (timeout).
  SSH = iptables per-UID (sesi SSH dibiarkan), OpenVPN = iptables per IP virtual, Xray = routing user -> blackhole.
- **Change Limit IP / Change Limit Kuota** (`50` = set 50GB, `+50` = tambah 50GB tanpa reset pemakaian), **Lock / Unlock**, **Renew** (kuota baru + reset 0 + masa aktif hari).

## Update dari versi lama
```bash
git clone --depth 1 https://github.com/barmodsade-sketch/Nusantara-tunnel.git /tmp/tun && bash /tmp/tun/update.sh && rm -rf /tmp/tun
```
Atau langsung lewat panel: `menu` → `[06] Update Script`.

Catatan Login IP: Xray dihitung dari IP unik di access log (3 menit terakhir); SSH-WS/SSH-SSL terlihat dari `127.0.0.1` sehingga dihitung per koneksi.

## Instalasi
Jalankan sebagai `root` (cukup install `wget` & `screen`; sisa paket akan otomatis diinstall oleh `handler-install.sh`):

**Opsi 1 — 1 Perintah Langsung dari GitHub (otomatis masuk `screen`):**
```bash
apt update -y && apt install -y wget screen && wget -O handler-install.sh https://raw.githubusercontent.com/barmodsade-sketch/Nusantara-tunnel/main/setup.sh && chmod +x handler-install.sh && screen -S install ./handler-install.sh
```

**Opsi 2 — Masuk `screen` dulu secara manual:**
```bash
apt update -y && apt install -y wget screen && screen -S install
```
Lalu di dalam `screen`, jalankan:
```bash
wget -O handler-install.sh https://raw.githubusercontent.com/barmodsade-sketch/Nusantara-tunnel/main/setup.sh && chmod +x handler-install.sh && ./handler-install.sh
```

**Opsi 3 — Instalasi lokal dari paket `tunnel.zip`:**
```bash
apt update -y && apt install -y unzip screen && unzip -o tunnel.zip && cd tun-main && chmod +x setup.sh && screen -S install ./setup.sh
```

Jika SSH terputus di tengah jalan, login ulang lalu sambung lagi ke proses instalasi dengan:
```bash
screen -r install
```
Setelah selesai, ketik `menu` untuk membuka panel kontrol **Doctor Barmods**.
