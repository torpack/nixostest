# Devam notu: VDS'e NixOS kurulumu

> Yeni Claude Code oturumu için: Bu dosyayı oku ve **"Yapılacaklar"** bölümünü uygula.
> Kullanıcıyla **Türkçe** konuş. Kullanıcı her şeyi senin yapmanı istiyor.
> Bu oturum kullanıcının **kendi bilgisayarında (Windows)** çalışmalı. Bulut oturumları sunucunun 22. portuna ulaşamıyor.

## Durum özeti

- **Sunucu:** sunucum.net VDS, IP `212.16.94.232`, kullanıcı `root`.
- **İşletim sistemi:** Şu an **Ubuntu 24.04**, panelden temiz kuruldu.
- **Root parolası:** Kullanıcının sunucum.net panelinde, "Giriş Bilgileri" kartında. Kullanıcıdan sohbete yapıştırmasını iste. **Hiçbir dosyaya, commit'e ya da betiğe yazma.**
- **Hedef:** Sunucuda gerçek bir NixOS çalışsın ve tarayıcıdan açılsın.

## Bugüne kadar olanlar

1. **Windows Server 2022'den başlandı.** Windows'tan NixOS'a uzaktan geçiş mümkün olmadığı için panelden Ubuntu 24 kuruldu.
2. **İlk nixos-infect denemesi:** Ubuntu üzerinde çalıştırıldı ama SSH bağlantısı koparken kesildi. Sunucu elle yeniden başlatılınca açılışta **kernel panic** oldu.
3. **İkinci deneme:** Ubuntu yeniden kuruldu. Termius'un ürettiği anahtar `authorized_keys`'e eklendi ve nixos-infect `nohup` ile tekrar çalıştırıldı.
   - Kullanıcı, kurulum yine bitmeden sunucuya erişemediğini bildirdi.
   - Sonra sunucu **tekrar Ubuntu 24** ile kuruldu.
4. **Tarayıcı demosu:** Nix'i tarayıcıda çalıştıran bir WebAssembly demosu yapıldı. Yöntem container2wasm; dosyalar `docs/` ve `image/image.nix` altında, yayın adresi GitHub Pages: https://torpack.github.io/nixostest/
   - Kullanıcı orada **"failed to fetch"** hatası alıyor. Bu iş şimdilik bırakıldı.
5. **Yeni plan:** Ubuntu'yu bozmadan içinde **Incus konteyneri olarak gerçek NixOS** çalıştırmak, `ttyd` ile **http://212.16.94.232** adresinde parolalı bir web terminali açmak.
   - Bunun için betik yazıldı: `server/kur.sh`.
   - Betik **hiç çalıştırılmadı**; ilk çalıştırmada düzeltme gerekebilir.

## Neden bulut oturumu yapamadı

- Bulut sandbox'ı dışarıya sadece HTTPS ile çıkabiliyor, sunucunun 22. portu oradan kapalı.
- Kullanıcının bilgisayarı da Remote Control ile bağlanamadı (paylaşılan klasör listesi boş geldi).

## Yapılacaklar

1. **22. portu kontrol et.** PowerShell'de:
   ```powershell
   Test-NetConnection 212.16.94.232 -Port 22
   ```
   Zaman aşımı olursa kullanıcının bulunduğu ağ (okul/iş) SSH'yi engelliyordur. Kullanıcıdan bilgisayarı **telefonun kişisel erişim noktasına** bağlamasını iste; telefonun 5G'si üzerinden SSH daha önce çalışıyordu. Sonra tekrar kontrol et.
2. **Parolayı al ve etkileşimsiz bağlan.** Windows `ssh` komutu parolayı betikten alamaz. Python + `paramiko` kullan (`pip install paramiko`), ya da PuTTY varsa `plink -pw`.
   - Sunucu yeniden kurulduğu için yeni host anahtarını kabul et.
   - Eski anahtar kayıtlıysa önce: `ssh-keygen -R 212.16.94.232`
3. **Betiği sunucuda çalıştır**, çıktıyı canlı göster:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/torpack/nixostest/refs/heads/claude/gifted-thompson-d950eh/server/kur.sh | bash
   ```
   3-5 dakika sürer. Sonunda adresi, web kullanıcısını (`nix`) ve rastgele üretilmiş parolayı yazar. Parola ayrıca sunucuda `/root/nixos-web-parola.txt` dosyasına kaydedilir.
4. **Hata çıkarsa düzelt.** Olası sorunlu yerler:
   - Hangi NixOS kalıp adının var olduğu: `incus image list images: nixos`
   - `incus admin init --minimal`
   - Ağın hazır olmasını bekleyen döngü
   - ttyd seçenekleri (Ubuntu'daki ttyd 1.7.x'te klavye girişi için `-W` gerekir)
   
   `server/kur.sh` dosyasını düzelt, `claude/gifted-thompson-d950eh` dalına commit ve push yap, sonra tekrar çalıştır. Betik tekrar çalıştırılmaya uygun yazıldı.
5. **Doğrula:**
   - `systemctl status nixos-web` → active
   - Sunucuda `curl -u nix:<parola> http://127.0.0.1/` → ttyd HTML'i döner
   - `incus exec nixos -- /run/current-system/sw/bin/nixos-version` → bir sürüm numarası yazar
6. **Kullanıcıya şunları ver:**
   - Adres: **http://212.16.94.232**
   - Kullanıcı adı ve parola
   - İçeride denenecek komutlar:
     - `nixos-version`
     - `cat /etc/nixos/configuration.nix`
     - `nix-shell -p python3 --run "python3 -c 'print(2 ** 100)'"`
     - `nix-shell -p cowsay --run "cowsay Merhaba NixOS"`
7. **Güvenlik hatırlatması yap:** Root parolası ekran görüntülerinde göründü. Kullanıcı iş bitince panelden değiştirmeli.

## Repodaki dosyalar

| Dosya | Ne işe yarar |
|---|---|
| `server/kur.sh` | Ubuntu'da Incus + NixOS konteyneri + ttyd web terminalini kurar |
| `image/image.nix` | Tarayıcı demosunun Nix kalıbı: static nix, busybox, bash, hello, figlet; Python yüklü ama PATH'te değil, `nix-env` ile kurulur |
| `docs/` | GitHub Pages sitesi: xterm.js arayüzü, hazır örnekler paneli, 8 MB'lık parçalara bölünmüş sıkıştırılmış WASM kalıbı |
