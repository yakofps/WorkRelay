# WorkRelay

[English](README.md)

## İndir

- **[macOS 0.9.2 beta · Apple Silicon](https://github.com/yakofps/WorkRelay/raw/5d2c314391e891fd9dce7277cdcb5e050b8c7e28/WorkRelay-0.9.2-macOS-arm64-beta.zip)** · [SHA-256](https://github.com/yakofps/WorkRelay/raw/5d2c314391e891fd9dce7277cdcb5e050b8c7e28/WorkRelay-0.9.2-macOS-arm64-beta.zip.sha256)
- **[Windows 0.9.4 önizleme · x64](https://github.com/yakofps/WorkRelay/raw/f9b95b00fe8c65a997de2a5f27754839a5a104d3/WorkRelay-0.9.4-Windows-x64-Preview.zip)** · [Windows kaynak kodu ve notlar](Windows/README.md)

Windows önizlemesi oturum sırasında boşta uyumayı önler; kapak davranışını değiştirmez veya uygulamaları duraklatmaz. İmzasız EXE pilde 10 dakika sonra veya şarj %25’e indiğinde uyanık tutmayı bırakır.

## WorkRelay nasıl çalışır?

[![MacBook’ta WorkRelay açılış önizlemesi](docs/workrelay-macbook-preview.webp)](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-TR-1080p.mp4)

**[▶ Türkçe izle](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-TR-1080p.mp4)** · [▶ İngilizce izle](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-EN-1080p.mp4)

[MP4 indir: Türkçe](https://github.com/yakofps/WorkRelay/raw/fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-TR-1080p.mp4) · [İngilizce](https://github.com/yakofps/WorkRelay/raw/fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-EN-1080p.mp4)

MacBook anlatımı macOS betasında araç seçimini, odak oturumunu, uygulamaları duraklatıp uyandırmayı ve ajanın uygulama kontrolünü gösterir.

## macOS

WorkRelay deneysel bir menü çubuğu uygulaması. Mac uyanıkken seçtiğin yapay zekâ araçları çalışır, duraklatılabilen arka plan uygulamaları bekler. Ajan gerektiğinde duraklatılmış bir uygulamayı geçici olarak sürdürebilir.

## Başlangıç

macOS 15 veya üstü ve Xcode Komut Satırı Araçları gerekir.

1. Uygulamayı derlemek ve test etmek için `bash build.sh` çalıştır.
2. `open WorkRelay.app` ile açıp yapay zekâ araçlarını seç. Web aracı kullanıyorsan tarayıcısını da ekle: WorkRelay sekmeleri ayırt etmez.
3. Süreyi seç, oturumu menü çubuğundan başlat. Dil, tema ve Mac bildirimleri Ayarlar’da.

Uyumlu ajanlar için yerel MCP komutunu uygulamadan kopyalayabilirsin. Köprü yalnızca yerelde çalışır, giriş yapmaz ve ağ portu açmaz.

## Beta paketi

Apple Silicon ZIP dosyasını ve sağlama toplamını üretmek için `bash package-macos.sh dist` çalıştır. Pakette MIT lisansı var; uygulama yerel imzalıdır, noter onaylı değildir.

## Sınırlar

- WorkRelay macOS’un uyumasını engellemez. Mac uyursa ajan durur. Mac’i çantada değil, hava alan bir masada kullan.
- Adaptör takılı değilken pil %25’in altına düşerse oturum biter. 24 saat seçeneği pil ömrü garantisi değil, zamanlayıcıdır.
- Bu bir beta. Yerel imza, dağıtım imzası veya Apple noter onayı değildir.

## Ajanın uygulama kontrolü

Ayarlarda **Uygulamaları aç ve kapat → Uygulamaya izin ver…** ile tek tek izin ver. Aktif oturumda tek tek izin gerekmemesi için **Uygun tüm uygulamaları açabilsin** seçeneğini aç. İki izin de varsayılan olarak kapalıdır. Korunan uygulamalar kapsam dışıdır; diğer kurulu uygulamaların imzası açılmadan önce doğrulanır.

- Komut vermeden önce yerel MCP bağlantısını kur ve bir WorkRelay oturumu başlat.
- Zaten açık olan uygulamaya dokunulmaz. Ajan yalnızca aynı bağlantı ve oturumda kendisinin açtığı kopya için normal kapatma isteği gönderebilir. WorkRelay zorla kapatmaz ve kaydetme pencerelerine yanıt vermez.
- Bir uygulamanın iznini kaldırmak, toplu izin kapsamında kalmıyorsa yeni istekleri engeller. Oturumun bitmesi uygulamaları kapatmaz. Ajan yol, bağlantı, kabuk komutu veya başlatma parametresi veremez.

## Güncellemeler

WorkRelay açılışta ve çalışır durumda kaldığı sürece altı saatte bir GitHub’ı kontrol eder. **Güncellemeyi denetle** seçeneği hemen kontrol eder. Uyumlu sürüm uygulamada görünür, istersen Mac bildirimi alır ve GitHub bağlantısından indirirsin. 0.9.2’de kurulum elle yapılır.

## Lisans

[MIT](LICENSE).
