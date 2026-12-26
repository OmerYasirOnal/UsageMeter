<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="UsageMeter uygulama simgesi">
</p>

<h1 align="center">UsageMeter</h1>

<p align="center"><strong>Ne kaldı, nereye gitti?</strong></p>

**Claude Code ve Codex token kullanımınızı** güne, projeye ve modele göre gösteren,
limitlerinize ne kadar yaklaştığınızı söyleyen ücretsiz, açık kaynak bir **macOS menü
çubuğu uygulaması**. Mac'inizde zaten duran kayıtları okur, mesajlarınızı asla saklamaz.
Uygulamanın arayüzü İngilizcedir.

[Web sitesi](https://omeryasironal.github.io/UsageMeter/tr/) ·
[English](README.md) ·
[İndir](https://github.com/OmerYasirOnal/UsageMeter/releases/latest) ·
[Mac App Store](https://apps.apple.com/app/id6786227263) ·
[Destek](https://omeryasironal.github.io/UsageMeter/support.html)

| | Limitler | Token geçmişi |
|---|---|---|
| **Claude** | 5 saatlik ve haftalık, Claude Code'dan | Claude Code kayıtları |
| **ChatGPT** | 5 saatlik ve haftalık, Codex'ten | Codex kayıtları |
| **AGY** | 5 saatlik ve haftalık, `agy` komutundan | yok |

> **Gizlilik katı bir kuraldır.** UsageMeter yalnız **token sayılarını, model adlarını, proje
> klasör yollarını, zamanları, mesaj kimliklerini ve limit sayılarını** saklar; mesajlarınızı
> asla. Kullanım verileriniz Mac'inizde kalır.

## Ekran görüntüleri

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="780" alt="Örnek verilerle UsageMeter panosu: projeye göre günlük token">
</p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="340" alt="Örnek verilerle UsageMeter menü penceresi">
</p>

## İndirme

**[Son sürümü indirin](https://github.com/OmerYasirOnal/UsageMeter/releases/latest)**:
`UsageMeter-macOS.zip` dosyasını açın, **UsageMeter.app**'i Uygulamalar klasörüne sürükleyin.
Menü çubuğunda küçük, yuvarlak bir gösterge arayın.

**Homebrew** ile:

```bash
brew install --cask omeryasironal/tap/usagemeter
```

İndirilen sürüm Developer ID ile imzalı ve Apple noter onaylıdır. Daha az özellikli bir
[Mac App Store](https://apps.apple.com/app/id6786227263) sürümü de vardır.
**macOS 15 (Sequoia) ve üzeri** gerekir.

## Özellikler

- **Menü çubuğu:** en dolu limitiniz kadar dolan küçük bir gösterge. %75'ten itibaren
  üçgenli sarı, %90'dan itibaren ünlemli kırmızı olur. İsterseniz ayarlardan yazılı
  görünüm ya da bugünkü token seçilebilir.
- **Menü penceresi:** 5 saatlik ya da haftalık, dolmaya en yakın limitten ne kadar kaldığı büyük bir
  göstergede sıfırlanma zamanıyla, Ayarlar'dan seçtiğiniz diğer limitler kart olarak, 5 saatlik ve haftalık pencerede bu Mac'in harcadığı token,
  bugünkü token ve bu hızla limit erken dolacaksa uyarı.
- **Daily Log:** günlük token, projeye ya da tam modele göre.
- **Live:** şu anda hangi proje ve modelin, ne hızla token harcadığı.
- **İsterseniz daha fazlası:** Heatmap, Compare, MCP & Skills ve Team başta kapalıdır;
  *More* altından ya da ayarlardan açılır.
- **Insights:** limiti neyin doldurduğu, neyin değiştiği, sıra dışı günler. Model çağrısı
  olmadan, Mac'inizde hesaplanır.
- **Bildirimler:** %75 ve %90'da, hız fazla yüksekse ve günlük Claude Code token bütçesi
  aşılınca.
- **Dışa aktarma:** CSV, PNG ve ekipler için yalnız istatistik içeren `.umteam` dosyaları.

## Hesap bağlama

Araçları zaten kullanıyorsanız bağlanacak bir şey yoktur: UsageMeter limitleri `claude`,
`codex` ve `agy` araçlarına sorar; terminalde, editörde ya da masaüstü uygulamasında
çalışıyor olmanız fark etmez. Oturum kapalıysa uygulama o aracın kendi tarayıcı girişini
önerir.

Claude limitleri ücretli plan ve Claude Code 2.1.355 ya da üzerini ister. Daha eski sürümde
**Connect Claude Code**, bunun yerine
[durum satırını](https://code.claude.com/docs/en/statusline) kullanır: `~/.claude/settings.json`
dosyasına küçük bir komut ekler, mevcut durum satırınızı korur ve Settings › Accounts'tan
kaldırılabilir.

## Hangi sürüm?

| | GitHub / Homebrew | Mac App Store |
|---|:---:|:---:|
| Claude Code ve Codex token geçmişi | ✅ | ✅ klasör izni verince |
| ChatGPT limitleri | ✅ | ✅ klasör izni verince |
| Claude limitleri | ✅ | alınmaz, yalnız durum satırı zaten kaydediyorsa gösterilir |
| AGY limitleri, MCP ve skill özeti | ✅ | korumalı alanda mümkün değil |

Sürüm değişiklikleri [`CHANGELOG.md`](CHANGELOG.md) dosyasında.

## Derleme

```bash
make test        # testler; ağ ya da gerçek veri gerekmez
make run         # UsageMeter.app'i derler ve açar
make dev         # kurulu sürümün yanında çalışan "UsageMeter Dev.app"
make install     # derler ve /Applications'a kopyalar
make screenshots # bütün görselleri örnek verilerle yeniden üretir (cwebp gerekir)
```

Swift 6 araç zinciri (Xcode 26) yeterlidir; üçüncü taraf bağımlılık yoktur.

## Gizlilik

UsageMeter ağa yalnız şunlar için bağlanır: `status.claude.com` (herkese açık durum sayfası)
ve `api.github.com` (günde bir güncelleme kontrolü, mağaza sürümünde yok). `claude`, `codex`
ve `agy`, limit sorulduğunda kendi bağlantılarını kurar; UsageMeter oturum bilgilerini asla
okumaz. Tam metin (İngilizce): [`PRIVACY.md`](PRIVACY.md).

## Katkı ve lisans

[`CONTRIBUTING.md`](CONTRIBUTING.md). Gizlilik kuralı korunur: mesaj içeriği asla okunup
saklanmaz. [MIT](LICENSE) © Omer Yasir Onal.

*Anthropic, OpenAI ya da Google ile bağlantılı değildir; ürün adları sahiplerinin
markalarıdır.*
