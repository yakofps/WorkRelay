# WorkRelay 0.9.4 for Windows (x64 Preview)

## Türkçe
ZIP'i bir klasöre çıkar, WorkRelay.exe'yi aç. Yönetici izni veya Python gerekmez. Siyah/beyaz tema, Türkçe/İngilizce, araç seçimi, canlı uygulama durumu ve zamanlı oturum bulunur. Uygulama imzalı değildir; Windows bir güvenlik uyarısı gösterebilir.

Windows uyursa ajan da durur. Dolayısıyla uygulama kapak veya güç düğmesi politikasını değiştirmez. Uygulama arka plan uygulamalarını duraklatmaz ve Mac'e özel MCP uyandırma aracı bu önizlemede yoktur. Seçili araçlar çalışıp çalışmadıklarına göre listelenir; web sekmeleri tek tek algılanmaz.

## English
Extract the ZIP and open WorkRelay.exe. No admin access or Python is needed. Black/white themes, Turkish/English, tool selection, live app status and timed sessions are included. This build is unsigned; Windows may show a security warning.

WorkRelay asks Windows to prevent idle sleep only during an active session. It does not override the lid or power button, pause other apps, or include macOS-specific MCP wake leases. Browser tabs are not observed individually.

Build from source with build-windows.ps1. The tested package targets Windows x64 and uses Windows Forms (.NET Framework 4.x).

Interface glyphs are drawn in code; no Apple symbol files are included.

Pilde her oturum en fazla 10 dakika çalışır. Adaptörü çıkarıp takmak sınırı yenilemez. Pil %25’e geldiğinde WorkRelay uyanık tutma isteğini kaldırır.

Battery sessions have a cumulative 10-minute cap. At 25%, WorkRelay releases its idle-sleep request and the normal Windows power policy applies.

This build uses the logo rendered from the public WorkRelay source.
