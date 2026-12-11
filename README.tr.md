# WorkRelay

[English](README.md)

## Windows x64 önizlemesi

**[WorkRelay 0.9.4 Windows paketini indir](https://github.com/yakofps/WorkRelay/raw/f9b95b00fe8c65a997de2a5f27754839a5a104d3/WorkRelay-0.9.4-Windows-x64-Preview.zip)** · [Windows kaynak kodu ve notlar](Windows/README.md)

Windows önizlemesi oturum sırasında boşta uyumayı önler. Kapak davranışını değiştirmez veya diğer uygulamaları duraklatmaz. EXE imzasızdır.

Pilde uyanık tutma süresi en fazla 10 dakikadır; pil %25’e gelirse daha erken bırakır.

## macOS


WorkRelay deneysel bir menü çubuğu uygulaması. Mac uyanıkken seçtiğin yapay zekâ araçları çalışır, duraklatılabilen arka plan uygulamaları bekler. Ajan gerektiğinde duraklatılmış bir uygulamayı geçici olarak sürdürebilir.

## Başlangıç

macOS 15 veya üstü ve Xcode Komut Satırı Araçları gerekir.

1. Uygulamayı derlemek ve test etmek için `bash build.sh` çalıştır.
2. `open WorkRelay.app` ile açıp yapay zekâ araçlarını seç. Web aracı kullanıyorsan tarayıcısını da ekle: WorkRelay sekmeleri ayırt etmez.
3. Süreyi seç, oturumu menü çubuğundan başlat. Dil, tema ve Mac bildirimleri Ayarlar’da.

Uyumlu ajanlar için yerel MCP komutunu uygulamadan kopyalayabilirsin. Köprü yalnızca yerelde çalışır, giriş yapmaz ve ağ portu açmaz.

## Beta paketi

**[Apple Silicon için WorkRelay 0.9.0 beta’yı indir](https://github.com/yakofps/WorkRelay/raw/1809c80f5ea166df524a76997427a41cfdf99baa/WorkRelay-0.9.0-macOS-arm64-beta.zip)**

Apple Silicon ZIP dosyasını ve sağlama toplamını üretmek için `bash package-macos.sh dist` çalıştır. Pakette MIT lisansı var; uygulama yerel imzalıdır, noter onaylı değildir.

## Sınırlar

- WorkRelay macOS’un uyumasını engellemez. Mac uyursa ajan durur. Mac’i çantada değil, hava alan bir masada kullan.
- Adaptör takılı değilken pil %25’in altına düşerse oturum biter. 24 saat seçeneği pil ömrü garantisi değil, zamanlayıcıdır.
- Bu bir beta. Yerel imza, dağıtım imzası veya Apple noter onayı değildir.

## Lisans

[MIT](LICENSE).
