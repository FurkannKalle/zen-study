# Play Console Hazırlığı

Bu dosya Play Console formlarına girilecek cevapları ve mağaza metinlerini toplar. Cevaplar 8 Aralık 2026'daki koda (1.0.0+1) göre hazırlandı; uygulamaya yeni bir veri akışı eklenirse (ör. Drive yedekleme) Veri Güvenliği bölümü yeniden gözden geçirilmeli.

Dayanak (release derlemesinin birleşik manifest'i): izinler yalnızca INTERNET, POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED, VIBRATE, WAKE_LOCK, ACCESS_NETWORK_STATE, FOREGROUND_SERVICE (WorkManager'dan; tür bildirilmiş ön plan hizmeti yok). CAMERA, READ_MEDIA_IMAGES, READ_EXTERNAL_STORAGE, SCHEDULE_EXACT_ALARM ve AD_ID yok. targetSdk 36, minSdk 24.

## Veri Güvenliği (Data safety)

### Veri toplama ve güvenlik

| Soru | Cevap |
| --- | --- |
| Uygulaman gerekli kullanıcı verisi türlerinden herhangi birini topluyor ya da paylaşıyor mu? | Evet |
| Toplanan tüm kullanıcı verileri aktarım sırasında şifreleniyor mu? | Evet (Sentry'ye yalnızca HTTPS) |
| Hesap oluşturma yöntemleri | Uygulamam kullanıcıların hesap oluşturmasına izin vermiyor |
| Kullanıcıların verilerinin silinmesini istemesi için bir yol sunuyor musun? | Hayır (açıklama aşağıda) |

Silme sorusu: hata raporları ad ya da e-postaya bağlı değil ve kullanıcı Sentry'nin kurulum kimliğini göremiyor, bu yüzden belirli bir kişinin raporunu bulup silmek pratikte mümkün değil. Raporlar Sentry'de en fazla 90 gün sonra kendiliğinden siliniyor ve Ayarlar'dan kapatılabiliyor; gizlilik politikası bunu böyle anlatıyor.

### Veri türleri

İşaretlenecekler:

| Kategori | Veri türü | Toplanıyor | Paylaşılıyor | Geçici işleme | Zorunlu / isteğe bağlı | Amaç |
| --- | --- | --- | --- | --- | --- | --- |
| Uygulama bilgileri ve performans | Kilitlenme günlükleri | Evet | Hayır | Hayır | Zorunlu | Analiz |
| Uygulama bilgileri ve performans | Teşhis | Evet | Hayır | Hayır | Zorunlu | Analiz |
| Cihaz veya diğer kimlikler | Cihaz veya diğer kimlikler | Evet | Hayır | Hayır | Zorunlu | Analiz |

- **Paylaşılıyor: Hayır**, çünkü Sentry verileri geliştirici adına işleyen bir hizmet sağlayıcı; Google bu aktarımı "paylaşım" saymıyor.
- **Amaç: Analiz**, çünkü Google'ın tanımında "uygulamanın sağlığını izlemek, hataları ve kilitlenmeleri teşhis edip düzeltmek" bu başlığın altında. Reklam ya da kişiselleştirme yok.
- **Zorunlu**: Ayarlar'dan kapatılabiliyor ama varsayılan olarak açık ve ilk açılışta rapor gönderilebiliyor. "Zorunlu" en temkinli cevap; "isteğe bağlı" da savunulabilir.
- **Cihaz veya diğer kimlikler**: Sentry Android SDK'sı (`Installation` sınıfı) her kuruluma rastgele bir UUID üretip raporlara kullanıcı kimliği olarak ekliyor. Google'ın örneklerindeki "Firebase kurulum kimliği"ne denk geldiği için beyan ediliyor.
- **Teşhis**: cihaz modeli, işletim sistemi, bellek gibi bilgiler, oturumların hatasız kapanıp kapanmadığı ve performans ölçümleri (`tracesSampleRate` 0.2).

İşaretlenmeyecekler (cihazdan çıkmıyor ya da kullanıcının kendi başlattığı paylaşım):

- **Fotoğraflar:** yalnızca cihazda saklanıyor.
- **Dosyalar ve belgeler:** yedek zip'i ve PDF, kullanıcının seçtiği uygulamaya kendi isteğiyle gönderiliyor. Google, kullanıcının başlattığı ve beklediği aktarımı "paylaşım" saymıyor; dosya geliştiriciye de ulaşmıyor.
- **Uygulama etkinliği, kişisel bilgiler, konum, kişiler:** hiçbiri yok.
- **Geri bildirim e-postası:** kullanıcının kendi e-posta uygulamasından gidiyor, uygulama bir şey göndermiyor.

### Sentry tarafında yapılacak ayar

Uygulama IP adresini rapora eklemiyor (`sendDefaultPii` varsayılan olarak kapalı), ama sunucu bağlantının IP'sini görüyor. Sentry projesinde **Settings > Security & Privacy > Prevent Storing of IP Addresses** açılmalı; böylece politika metnindeki "IP adresi eklenmez" ifadesi sunucu tarafında da garanti olur. Aynı sayfada **Data Scrubber** açık kalmalı.

## Diğer Beyanlar (Uygulama içeriği)

| Bölüm | Cevap |
| --- | --- |
| Gizlilik politikası | https://incredible-houseboat-c4a.notion.site/Zen-Studyo-Gizlilik-Politikas-3e5942423f778001b958ff9ff77f7254 (metni `docs/gizlilik-politikasi.md`) |
| Reklamlar | Hayır, uygulamada reklam yok |
| Uygulama erişimi | Tüm işlevler özel erişim olmadan kullanılabilir (hesap/giriş yok) |
| Reklam kimliği | Hayır (manifest'te AD_ID yok) |
| Hedef kitle | 13-15, 16-17, 18 ve üzeri. 13 yaş altı seçilmemeli: seçilirse Aileler politikası devreye girer ve Sentry gibi SDK'lar ek şartlara tabi olur. LGS öğrencileri 8. sınıf (13-14 yaş) olduğu için 13-15 dahil |
| Çocukların ilgisini çekebilir mi? | Hayır |
| Haber uygulaması | Hayır |
| Sağlık uygulaması | Hayır |
| Finansal özellikler | Yok |
| Devlet uygulaması | Hayır |
| Ön plan hizmeti izinleri | Sorulmamalı (tür bildirilmiş ön plan hizmeti yok); sorulursa uygulama ön plan hizmeti kullanmıyor |

### İçerik derecelendirme (IARC anketi)

- Kategori: Referans, Haber veya Eğitim (Reference, News, or Educational)
- Şiddet, cinsellik, küfür, uyuşturucu, kumar: Hayır
- Kullanıcıların uygulama içinden birbiriyle etkileşmesi ya da içerik paylaşması: Hayır. Soru paylaşma sistemin paylaşım menüsünü açıyor; uygulamanın kendi içinde kullanıcılar arası iletişim yok.
- Konum paylaşımı: Hayır
- Dijital ürün satın alma: Hayır
- Sınırsız internet erişimi / web tarayıcısı: Hayır

Beklenen sonuç: herkes için (PEGI 3 / 3+).

## Mağaza Metinleri

### Uygulama adı (en fazla 30 karakter)

Zen Studyo Yanlış Soru Defteri

Tam 30 karakter (iki nokta eklenirse 31 olup sınırı aşar). Telefonda simgenin altında yine "Zen Studyo" yazar; bu uzun ad yalnızca mağazada görünür.

### Kısa açıklama (en fazla 80 karakter)

Yanlış yaptığın soruların fotoğrafını çek, zamanı gelince yeniden çöz.

### Tam açıklama (en fazla 4000 karakter)

Zen Studyo, yanlış yaptığın ya da çözemediğin soruları biriktirip doğru zamanda yeniden önüne getiren bir soru defteridir. Sorunun fotoğrafını çekersin, dersini ve konusunu seçersin; uygulama o soruyu ne zaman tekrar etmen gerektiğini hesaplar.

Hesap açman gerekmez, reklam yoktur. Soruların, fotoğrafların ve notların yalnızca senin cihazında saklanır ve internet bağlantısı olmadan da çalışır.

SORU EKLEME
• Kameradan ya da galeriden fotoğraf ekle, kırp, üzerine işaret koy.
• Ders, konu ve kısa bir not gir.
• İstersen doğru şıkkı ve çözüm fotoğrafını da ekle. Çözüm sorunun yanındaysa tek fotoğraf yeter.

ARALIKLI TEKRAR
• Bugün tekrar etmen gereken sorular ana ekranda seni bekler.
• Kartı sola kaydır: zor, yarın yeniden gelir. Yukarı kaydır: orta, 3 gün sonra gelir. Sağa kaydır: kolay, 7 günden başlayıp 60 güne kadar uzayan aralıklarla gelir.
• Cevabı ve çözüm fotoğrafını kartın üzerinden aç.
• Artık bildiğin soruları arşive kaldır; tekrar listesinden çıkar ama kütüphanende kalır.

KALEMLE ÇALIŞ
• Soruyu tam ekran aç, kalem ve fosforlu kalemle üzerinde çöz.
• Silgi, geri alma ve yakınlaştırma var. Kalemli tabletlerde avuç içi dokunuşları yok sayılır.

DENEME OLUŞTUR
• Biriktirdiğin sorulardan en fazla 100 soruluk bir PDF deneme hazırla.
• Zor dediğin soruları ya da bugünün tekrarlarını tek dokunuşla seç, ya da soruları kendin işaretle ve sırala.
• Sayfa başına 1-4 soru, kareli çözüm alanı, cevap şıkları, cevap anahtarı ve çözüm fotoğrafları.
• PDF'i yazdır ya da paylaş.

ODAK SAYACI
• Süreyi seç, telefonu bırak, çalış. Her oturumdan sonra 5 dakikalık mola.
• Yağmur, orman, deniz, şömine, kafe ve beyaz gürültü sesleri.
• Uygulamadan çıkarsan oturum başarısız sayılır; ekranı kilitlemek sayılmaz.
• Kalan süre bildirimde ve kilit ekranında görünür.

İSTATİSTİKLER
• Çalışma takvimi, bu haftaki ve derslere göre odak süren.
• En çok zorlandığın konular; bir konuya dokununca o konunun soruları tekrar için açılır.
• Derslere göre soru dağılımı.

SINAVINA GÖRE
• YKS, LGS, KPSS, AGS, ALES, YDS, TUS, DUS ve DGS derslerine göre hazır listeler. Diğer sınavlar için kendi sınav tarihini girebilirsin.
• Sınava kalan gün sayısı ana ekranda.

DİĞER
• Ana ekran widget'ı: bugünkü tekrar sayısı, sınava kalan gün, gün serin ve bu haftaki tekrarların.
• Günlük tekrar hatırlatıcısı, istediğin saatte.
• Açık, koyu ya da sistem teması.
• Soruların, fotoğrafların ve ayarların tek bir yedek dosyasına alınır; yeni telefona geçince geri yüklersin.

Gizlilik: Uygulama hata verirse yalnızca teknik bir hata raporu gönderilir; soruların, fotoğrafların ve notların gönderilmez. Bunu Ayarlar'dan kapatabilirsin.

## Görseller

- Uygulama simgesi 512x512: `assets/branding/play_store_icon_512.png`
- Öne çıkan görsel 1024x500: henüz yok
- Telefon ekran görüntüleri (en az 2, önerilen 4-8, 9:16): henüz yok

## Kapalı Test

Kişisel geliştirici hesaplarında üretime çıkmadan önce en az 12 test kullanıcısının kapalı testte 14 gün boyunca kesintisiz kayıtlı kalması gerekiyor.
