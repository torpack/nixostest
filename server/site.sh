#!/usr/bin/env bash
# kur.sh'den SONRA calistirilir. NixOS konteynerinin icindeki nginx'i one koyar:
#
#   https://<IP-tireli>.sslip.io/            -> docs/ sitesi (Nix tarayicida, WASM)
#   https://<IP-tireli>.sslip.io/terminal/   -> gercek NixOS web terminali (ttyd)
#   http://<IP>/                             -> yukaridaki HTTPS adrese yonlendirir
#
# Sertifika Let's Encrypt'ten NixOS'un kendi ACME modulu ile alinir. HTTPS
# sart: tarayicilar WASM demosunun ihtiyac duydugu SharedArrayBuffer'i sadece
# guvenli baglamda (HTTPS) acar.
#
# Kullanim (root olarak, sunucuda):
#   # bilgisayarda:  tar -C docs -czf site.tar.gz . && scp site.tar.gz server/site.sh root@SUNUCU:/root/
#   SITE_TAR=/root/site.tar.gz bash /root/site.sh
#
# Tekrar calistirmak guvenlidir.
set -euo pipefail

CONTAINER=nixos
SITE_TAR=${SITE_TAR:-/root/site.tar.gz}
PASS_FILE=/root/nixos-web-parola.txt
USER_FILE=/root/nixos-web-kullanici.txt
WEB_USER="$(cat "$USER_FILE" 2>/dev/null || echo nix)"
IP="$(hostname -I | awk '{print $1}')"
DOMAIN="${DOMAIN:-${IP//./-}.sslip.io}"
BRIDGE_IP="$(ip -4 -o addr show incusbr0 | awk '{print $4}' | cut -d/ -f1)"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
cx() { incus exec "$CONTAINER" --env PATH=/run/wrappers/bin:/run/current-system/sw/bin -- "$@"; }

[ -s "$PASS_FILE" ] || { echo "Once kur.sh calistirilmali ($PASS_FILE yok)." >&2; exit 1; }
WEB_PASS="$(cat "$PASS_FILE")"

log "1/5 Site dosyalari NixOS icine kopyalaniyor"
if [ -f "$SITE_TAR" ]; then
  cx mkdir -p /srv/site
  incus file push "$SITE_TAR" "$CONTAINER/root/site.tar.gz"
  cx sh -c 'rm -rf /srv/site/* && tar -C /srv/site -xzf /root/site.tar.gz && chmod -R a+rX /srv/site && rm /root/site.tar.gz'
else
  echo "$SITE_TAR yok, mevcut /srv/site korunuyor."
fi

log "2/5 Web terminali (ttyd) sadece konteyner koprusune ($BRIDGE_IP:7681) aliniyor"
# Parola kontrolu NixOS'taki nginx'te yapilir. Tarayicilar websocket baglantisinda
# Basic Auth basligini gondermedigi icin ttyd'nin kendi -c secenegi calismiyor:
# nginx sayfada parolayi sorar, gizli bir cerez verir, websocket'i cerezle dogrular.
COOKIE_FILE=/root/nixos-web-cerez.txt
[ -s "$COOKIE_FILE" ] || { openssl rand -hex 24 > "$COOKIE_FILE"; chmod 600 "$COOKIE_FILE"; }
COOKIE="$(cat "$COOKIE_FILE")"
HTPASS="$(openssl passwd -apr1 "$WEB_PASS")"
cx mkdir -p /var/lib/nixos-web
printf '%s:%s\n' "$WEB_USER" "$HTPASS" | cx sh -c 'cat > /var/lib/nixos-web/htpasswd'
cat <<EOF | cx sh -c 'cat > /var/lib/nixos-web/sayfa.conf'
auth_basic "NixOS terminali";
auth_basic_user_file /var/lib/nixos-web/htpasswd;
add_header Set-Cookie "nixos_terminal=${COOKIE}; Path=/terminal/; Secure; HttpOnly; SameSite=Strict" always;
EOF
cat <<EOF | cx sh -c 'cat > /var/lib/nixos-web/ws.conf'
if (\$cookie_nixos_terminal != "${COOKIE}") { return 403; }
EOF
cx sh -c 'chmod 755 /var/lib/nixos-web && chmod 644 /var/lib/nixos-web/*'
cat > /etc/systemd/system/nixos-web.service <<EOF
[Unit]
Description=NixOS web terminali (ttyd), NixOS icindeki nginx /terminal/ uzerinden yayinlar
After=network-online.target incus.service
Wants=network-online.target

[Service]
ExecStart=/usr/bin/ttyd -W -i incusbr0 -p 7681 -b /terminal -t titleFixed=NixOS -t fontSize=15 /usr/bin/incus exec ${CONTAINER} --env TERM=xterm-256color -- /run/current-system/sw/bin/bash -l
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
chmod 600 /etc/systemd/system/nixos-web.service
systemctl daemon-reload
systemctl enable nixos-web.service
systemctl restart nixos-web.service

log "3/5 NixOS yapilandirmasi: nginx + Let's Encrypt + durum servisi (/etc/nixos/site.nix)"
sed -e "s/@DOMAIN@/${DOMAIN}/g" -e "s/@BRIDGE_IP@/${BRIDGE_IP}/g" <<'EOF' | cx sh -c 'cat > /etc/nixos/site.nix'
# NixOS tanitim sitesi: nginx + HTTPS + web terminali + canli durum servisi.
# Ubuntu sunucusundaki server/site.sh tarafindan yazildi.
{ pkgs, lib, ... }:
let
  domain = "@DOMAIN@";

  # WebAssembly + SharedArrayBuffer icin cross-origin isolation basliklari
  coi = ''
    add_header Cross-Origin-Opener-Policy same-origin always;
    add_header Cross-Origin-Embedder-Policy require-corp always;
    add_header Cross-Origin-Resource-Policy same-origin always;
  '';

  # Sitedeki canli bolumler icin sistem durumunu /srv/site/durum.json'a yazar
  durum = pkgs.writeShellScript "nixos-durum" ''
    set -eu
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.gawk pkgs.gnugrep pkgs.jq pkgs.nix ]}
    gens=$(nix-env --list-generations -p /nix/var/nix/profiles/system \
      | awk '{ printf "{\"no\":%s,\"tarih\":\"%s %s\",\"aktif\":%s}\n", $1, $2, substr($3, 1, 5), ($4 == "(current)") ? "true" : "false" }' \
      | jq -s .)
    ornekler=$(ls /nix/store \
      | grep -E -- '^[a-z0-9]{32}-(nginx|bash|python3|systemd|openssl|nix|coreutils|glibc|curl|git)-[0-9]' \
      | grep -v -E -- '\.(drv|patch|sh|tar\.gz)$|-(man|doc|dev|lib|bin|info|debug)$' \
      | sort -t- -k2,2 -u | head -n 8 | jq -R . | jq -s .)
    jq -n \
      --arg surum "$(/run/current-system/sw/bin/nixos-version)" \
      --arg sistem "$(readlink -f /run/current-system)" \
      --arg boyut "$(du -sh /nix/store | cut -f1)B" \
      --argjson yol "$(ls /nix/store | wc -l)" \
      --argjson gens "$gens" \
      --argjson ornekler "$ornekler" \
      --arg zaman "$(date '+%d.%m.%Y %H:%M')" \
      '{surum: $surum, sistem: $sistem, generations: $gens,
        store: {yol_sayisi: $yol, boyut: $boyut, ornekler: $ornekler},
        guncellendi: $zaman}' > /srv/site/durum.json.tmp
    mv /srv/site/durum.json.tmp /srv/site/durum.json
  '';
in
{
  # Saat dilimi: durum.json'daki zamanlar Turkiye saatiyle yazilsin
  time.timeZone = "Europe/Istanbul";

  security.acme.acceptTerms = true;

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;

    virtualHosts.${domain} = {
      enableACME = true;
      forceSSL = true;
      root = "/srv/site";
      locations."/".extraConfig = coi;

      # Sitedeki "Bu sunucunun config'i" bolumu bu dosyalari okur
      locations."~ ^/config/([a-z0-9-]+\.nix)$" = {
        alias = "/etc/nixos/$1";
        extraConfig = ''
          default_type text/plain;
          charset utf-8;
          add_header Cache-Control no-store;
        '';
      };
      locations."= /durum.json".extraConfig = "add_header Cache-Control no-store;";

      # Gercek NixOS web terminali (Ubuntu'daki ttyd)
      locations."= /terminal".return = "301 /terminal/";
      # Parola ve cerez degeri /var/lib/nixos-web/ altinda; bu dosyada degil.
      locations."/terminal/" = {
        proxyPass = "http://@BRIDGE_IP@:7681";
        # coi: gercek.html bu sayfayi iframe icinde acabilsin diye
        extraConfig = coi + "include /var/lib/nixos-web/sayfa.conf;";
      };
      # Komut panelli terminal sayfasi da ayni parolayi sorar; tarayici parolayi
      # bir kez alir, sayfadaki terminal cercevesi de onu kullanir.
      locations."= /gercek.html".extraConfig = coi + "include /var/lib/nixos-web/sayfa.conf;";
      locations."= /terminal/ws" = {
        proxyPass = "http://@BRIDGE_IP@:7681";
        proxyWebsockets = true;
        extraConfig = "include /var/lib/nixos-web/ws.conf;";
      };
    };

    # IP ile gelenleri alan adina yonlendir
    virtualHosts."ip-yonlendirme" = {
      default = true;
      locations."/".return = "301 https://${domain}$request_uri";
    };
  };

  systemd.services.nixos-durum = {
    description = "Site icin NixOS durum bilgisi (durum.json)";
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = durum;
    wantedBy = [ "multi-user.target" ];
  };
  systemd.timers.nixos-durum = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "1min"; OnUnitActiveSec = "5min"; };
  };

  networking.firewall.allowedTCPPorts = [ 80 443 ];
}
EOF
if ! cx grep -q 'site.nix' /etc/nixos/configuration.nix; then
  cx sed -i '0,/imports = \[/s//imports = [ .\/site.nix/' /etc/nixos/configuration.nix
fi

log "4/5 Sunucunun 80/443 portlari NixOS'a baglaniyor"
# Eski 8080 denemesini kaldir
incus config device remove "$CONTAINER" site >/dev/null 2>&1 || true
for p in 80 443; do
  if ! incus config device show "$CONTAINER" | grep -q "^web$p:"; then
    incus config device add "$CONTAINER" "web$p" proxy listen=tcp:0.0.0.0:$p connect=tcp:127.0.0.1:$p
  fi
done
if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
  ufw allow 80/tcp; ufw allow 443/tcp
fi

log "5/5 nixos-rebuild switch (sertifika alinir, birkac dakika surebilir)"
cx sh -lc 'nixos-rebuild switch'
# ACME bitene kadar bekle
for _ in $(seq 1 60); do
  if curl -fsS -o /dev/null "https://${DOMAIN}/" 2>/dev/null; then break; fi
  sleep 5
done

curl -fsS -o /dev/null -w "Site HTTPS %{http_code}\n" "https://${DOMAIN}/"
curl -sS -o /dev/null -w "Terminal (parolasiz, 401 beklenir) %{http_code}\n" "https://${DOMAIN}/terminal/"
cat <<EOF

=====================================================
  HAZIR!
  Site (Nix tarayicida):  https://${DOMAIN}/
  Gercek NixOS terminali: https://${DOMAIN}/terminal/
    Kullanici adi: ${WEB_USER}
    Parola:        ${WEB_PASS}   (${PASS_FILE})
=====================================================
EOF
