# MacStatus

**MacStatus**, macOS için Swift 6 ve SwiftUI/AppKit ile geliştirilmiş, Dock'ta yer kaplamadan yalnızca durum çubuğunda (menu bar) çalışan hafif bir sistem izleme uygulamasıdır. Sıcaklık, CPU, bellek, fan hızı, pil durumu ve en çok kaynak tüketen süreçleri gerçek zamanlı izlemenize; 7 günlük sıcaklık geçmişini kaydedip tek tıkla dışa aktarmanıza olanak tanır.

## Özellikler

- **Durum Çubuğu ve Arka Plan Çalışması:** `LSUIElement` ve `.accessory` aktivasyon politikası ile Dock simgesi olmadan menü çubuğunda sessizce çalışır; anlık sıcaklık bilgisini durum çubuğunda gösterir ve açılır pencere (popover) üzerinden tüm metriklere erişim sunar.
- **Sıcaklık ve Sistem Metrikleri:**
  - **Sıcaklık:** SMC (`CSMC` / IOKit) ve IOHID sensörlerinden ortalama ve tepe sıcaklık değerleri ile açılabilir sensör detayı.
  - **CPU ve Bellek (RAM):** Anlık CPU kullanım yüzdesi, kullanılan/toplam bellek, sıkıştırılmış bellek ve bellek baskı seviyesi (*Normal*, *Yüksek*, *Kritik*).
  - **Fan Hızı:** Donanımda mevcut fanların anlık RPM değerleri.
  - **Pil Durumu:** Şarj yüzdesi, adaptör/pil durumu, kalan süre, güç tüketimi (W), döngü sayısı, pil sağlığı ve pil sıcaklığı.
- **Pil / RAM Süreç Listesi ve Süreç Kapatma:**
  - Çalışan süreçleri **Pil / Enerji** veya **RAM** tüketimine göre sıralar (en çok tüketen ilk 12 süreç).
  - Her süreç için PID, bellek, CPU ve enerji etkisi bilgilerini gösterir.
  - Onay adımıyla normal kapatma (`Süreci Kapat`) veya zorla kapatma (`Zorla Kapat`) desteği sunar; korunan sistem süreçlerinin kapatılmasını engeller.
- **7 Günlük Sıcaklık Geçmişi ve Tek Butonla Dışa Aktarım:**
  - Ölçümler son 7 günlük kayan pencere olarak `~/Library/Application Support/MacStatus/temperature-history.jsonl` dosyasında saklanır.
  - Açılır penceredeki tek butonla (`7 Günlük Sıcaklığı Dışa Aktar`) kayıtlar kaydedilebilir; çekirdek dışa aktarım katmanı (`TemperatureHistoryExporter`) hem **CSV** hem **JSON** formatlarını destekler ve tamamlandığında dosyayı Finder'da gösterme kısayolu sunar.
- **Özel Uygulama İkonu:** `scripts/generate_icon.swift` betiği ile tüm macOS boyutlarında (16×16'dan 1024×1024'e) özel uygulama ikonu ve `AppIcon.icns` paketi derleme sırasında otomatik oluşturulur.

## Gereksinimler

- **İşletim Sistemi:** macOS 15 (Sequoia) veya üzeri
- **Derleyici / Araçlar:** Swift 6.2 veya üzeri (Xcode veya Xcode Command Line Tools)

## Kurulum ve Çalıştırma

Uygulama paketini (`build/MacStatus.app`) derlemek, özel ikonu üretmek, ad-hoc imzalamak ve paket doğrulama testlerini çalıştırmak için:

```bash
./scripts/build_app.sh
```

Derlenen uygulamayı başlatmak için:

```bash
open build/MacStatus.app
```

> Uygulama Dock'ta görünmez; başlatıldığında ekranın üst kısmındaki macOS durum çubuğunda termometre simgesiyle belirir.

## Testler

Birim ve kabul testlerini çalıştırmak için:

```bash
swift test
```

Üretilmiş `build/MacStatus.app` paketinin imza, `Info.plist`, ikon ve başlangıç duman (smoke) testlerini zorunlu olarak dahil etmek için:

```bash
MACSTATUS_REQUIRE_BUNDLE=1 swift test
```

## Proje Yapısı

```text
mac-status/
├── Package.swift                      # Swift 6.2 paket tanımı ve hedefler
├── scripts/
│   ├── build_app.sh                   # Release derleme, .app paketleme, imzalama ve test betiği
│   └── generate_icon.swift            # Programatik AppIcon.iconset ve AppIcon.icns üretici
├── Sources/
│   ├── CSMC/                          # IOKit üzerinden Apple SMC erişimi sağlayan C modülü
│   │   ├── SMC.c
│   │   └── include/SMC.h
│   ├── MacStatusCore/                 # Platform sensörleri, süreç yönetimi ve geçmiş/dışa aktarım
│   │   ├── History/                   # 7 günlük JSONL kayıt deposu ve CSV/JSON dışa aktarıcı
│   │   ├── Models/                    # Metrik, sıcaklık, süreç ve sonlandırma modelleri
│   │   ├── Protocols/                 # Test edilebilir servis protokolleri
│   │   ├── Readers/                   # SMC, IOHID, CPU/RAM, pil, libproc ve POSIX okuyucuları
│   │   └── State/                     # Gözlemlenebilir uygulama durumu (MonitorStore)
│   └── MacStatusApp/                  # macOS menü çubuğu uygulaması (AppKit + SwiftUI)
│       ├── AppDelegate.swift
│       ├── ExportDestinationPicker.swift
│       ├── MacStatusAppMain.swift
│       ├── StatusBarController.swift
│       └── Views/                     # Popover, sistem metrikleri, süreç listesi ve geçmiş görünümleri
└── Tests/
    └── MacStatusTests/                # Birim, entegrasyon, kabul ve bundle smoke testleri
```
