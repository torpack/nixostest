#!/usr/bin/env bash
# Ubuntu 24.04 sunucuda, Incus konteyneri icinde gercek bir NixOS calistirir
# ve ona tarayicidan (http://SUNUCU_IP) parolali bir web terminali acar.
#
# Kullanim (root olarak):
#   curl -fsSL https://raw.githubusercontent.com/torpack/nixostest/claude/gifted-thompson-d950eh/server/kur.sh | bash
#
# Tekrar calistirmak guvenlidir: var olan kurulumu bozmaz.
set -euo pipefail

CONTAINER=nixos
WEB_USER=nix
PASS_FILE=/root/nixos-web-parola.txt

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

if [ "$(id -u)" -ne 0 ]; then
  echo "Bu betik root olarak calismali." >&2
  exit 1
fi

log "1/5 Paketler kuruluyor (incus, ttyd)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y incus ttyd openssl
# Paketin kendi ttyd servisi (localhost:7681, login) gereksiz; kapat.
systemctl disable --now ttyd.service 2>/dev/null || true

log "2/5 Incus hazirlaniyor"
if ! incus storage list --format csv 2>/dev/null | grep -q .; then
  incus admin init --minimal
fi

log "3/5 NixOS konteyneri olusturuluyor"
if ! incus info "$CONTAINER" >/dev/null 2>&1; then
  IMAGE=""
  for candidate in nixos/25.11 nixos/25.05 nixos/unstable; do
    if incus image info "images:$candidate" >/dev/null 2>&1; then
      IMAGE="images:$candidate"
      break
    fi
  done
  if [ -z "$IMAGE" ]; then
    echo "NixOS kalibi bulunamadi. Mevcut kaliplar:" >&2
    incus image list images: nixos >&2 || true
    exit 1
  fi
  echo "Kullanilan kalip: $IMAGE"
  incus launch "$IMAGE" "$CONTAINER" -c security.nesting=true
fi

echo "NixOS'un acilmasi ve internete baglanmasi bekleniyor..."
for _ in $(seq 1 60); do
  if incus exec "$CONTAINER" --env PATH=/run/wrappers/bin:/run/current-system/sw/bin -- /run/current-system/sw/bin/sh -c 'ping -c1 -W2 cache.nixos.org >/dev/null 2>&1'; then
    break
  fi
  sleep 3
done

log "4/5 NixOS icine karsilama yazisi ekleniyor"
incus exec "$CONTAINER" -- /run/current-system/sw/bin/sh -c 'cat > /root/.bash_profile' <<'EOF'
cat <<'MOTD'

  Bu, Ubuntu sunucusu icinde calisan GERCEK bir NixOS (Incus konteyneri).
  Internet var, paketler cache.nixos.org'dan iner.

  Denemeler:
    nixos-version
    cat /etc/nixos/configuration.nix
    nix-shell -p python3 --run "python3 -c 'print(2 ** 100)'"
    nix-shell -p cowsay --run "cowsay Merhaba NixOS"
    nix-shell -p figlet --run "figlet NixOS"
    nix-env -iA nixos.htop && htop

MOTD
export PS1='\[\e[1;34m\][\u@nixos:\w]\$\[\e[0m\] '
EOF

log "5/5 Web terminali (ttyd) port 80'de aciliyor"
if [ ! -s "$PASS_FILE" ]; then
  openssl rand -base64 18 | tr -dc 'A-Za-z0-9' | head -c 16 > "$PASS_FILE"
  chmod 600 "$PASS_FILE"
fi
WEB_PASS="$(cat "$PASS_FILE")"

cat > /etc/systemd/system/nixos-web.service <<EOF
[Unit]
Description=NixOS web terminali (ttyd)
After=network-online.target incus.service
Wants=network-online.target

[Service]
ExecStart=/usr/bin/ttyd -W -p 80 -t titleFixed=NixOS -t fontSize=15 -c ${WEB_USER}:${WEB_PASS} /usr/bin/incus exec ${CONTAINER} --env TERM=xterm-256color -- /run/current-system/sw/bin/bash -l
Restart=always

[Install]
WantedBy=multi-user.target
EOF
chmod 600 /etc/systemd/system/nixos-web.service
systemctl daemon-reload
systemctl enable --now nixos-web.service
systemctl restart nixos-web.service

if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
  ufw allow 80/tcp
fi

IP="$(hostname -I | awk '{print $1}')"
cat <<EOF

=====================================================
  HAZIR!
  Tarayicida acin:  http://${IP}
  Kullanici adi:    ${WEB_USER}
  Parola:           ${WEB_PASS}
  (Parola ${PASS_FILE} dosyasinda da duruyor.)
=====================================================
EOF
