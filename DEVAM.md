# Durum notu: VDS'te NixOS (TAMAMLANDI, 2026-12-11)

> Kullanıcıyla **Türkçe** konuş. Parolaları bu dosyaya ya da commit'lere yazma.

## Şu an çalışan

| Adres | Ne |
|---|---|
| https://212-16-94-232.sslip.io/ | NixOS tanıtım sayfası (`docs/index.html`, sunumdan). Canlı bölümler: `/config/*.nix` (gerçek config), `/durum.json` (generation'lar, /nix/store; NixOS'taki `nixos-durum` servisi 5 dk'da bir yazar) |
| https://212-16-94-232.sslip.io/deneme.html | Nix tarayıcıda (WASM demosu) |
| https://212-16-94-232.sslip.io/terminal/ | Gerçek NixOS'un web terminali (ttyd, parolalı) |
| http://212.16.94.232/ | Yukarıdaki HTTPS adrese yönlendirir |

- **Sağlayıcı:** sunucum.net.tr (panel: https://my.sunucum.net.tr). `sunucum.net` diye bir alan adı yok.
- **Sunucu:** Ubuntu 24.04, IP `212.16.94.232`. Bilgisayardan SSH: `ssh -i ~/.ssh/nixostest_ed25519 root@212.16.94.232`
- **NixOS:** Ubuntu içinde Incus konteyneri `nixos` (images:nixos/unstable). Yapılandırma: `/etc/nixos/configuration.nix` + `/etc/nixos/site.nix`.
- **Web terminali giriş bilgileri:** sunucuda `/root/nixos-web-kullanici.txt` ve `/root/nixos-web-parola.txt`.
- **TLS:** Let's Encrypt, NixOS'un ACME modülü ile otomatik yenilenir.

## Kurulum sırası (sıfırdan)

1. Panelden Ubuntu 24 kur, SSH anahtarını `authorized_keys`'e ekle.
2. `server/kur.sh` → Incus + NixOS konteyneri + ttyd.
3. `tar -C docs -czf site.tar.gz .` ve `server/site.sh` → siteyi NixOS'a koyar, nginx + HTTPS, ttyd'yi `/terminal/` altına alır.

## Öğrenilenler

- **nixos-infect bu VDS'te çalışmaz.** Ubuntu kalıbı kök diski LVM üzerinde (`/dev/mapper/ubuntu--vg-ubuntu--lv`). nixos-infect'in ürettiği initrd LVM'i açamıyor ve açılışın ilk aşamasında takılıyor. Daha önceki "kernel panic" ve "sunucuya erişemiyorum" durumlarının sebebi buydu.
- **WASM demosu HTTPS ister.** SharedArrayBuffer sadece güvenli bağlamda açılır, düz `http://IP` adresinde açılmaz.
- **"Failed to fetch" hatası:** `new Response(stream).blob()` 248 MB'lık açılmış kalıpta Chrome'da düşüyordu. `docs/index.html` artık akışı parça parça okuyor. GitHub Pages'teki hata da buydu.
