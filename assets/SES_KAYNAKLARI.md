# Odak sesleri: kaynaklar ve lisanslar

Bu dosya uygulamaya paketlenmez (`pubspec.yaml` yalnızca `assets/sounds/` klasörünü alır).
Yeni bir ses eklerken kaynağını ve lisansını buraya yaz; lisansı belli olmayan ses eklenmez.

Hazırlık: kayıtların sonu başıyla eşit güçte iç içe geçirilir (dikişsiz döngü), seviye
yaklaşık -28 LUFS'a getirilir, 48 kHz stereo 96 kbps mp3 olarak kaydedilir.

| Dosya | Kaynak | Lisans | Not |
|---|---|---|---|
| `kafe.mp3` | [Bustling Cafe Ambience, Talitha5](https://freesound.org/people/Talitha5/sounds/509950/) | CC0 | 31 sn kayıttan 3 sn geçişle ~28 sn döngü |
| `deniz.mp3` | [Ocean_coast_04_092025_0659AM, YevgVerh](https://freesound.org/people/YevgVerh/sounds/827530/) | CC0 | 3 dk kayıttan 5 sn geçişle ~2 dk 56 sn döngü |
| `beyaz_gurultu.mp3` | ffmpeg `anoisesrc` ile üretildi (kayıt değil) | Kendi üretimimiz | İki bağımsız kanal, 40 Hz–9 kHz |
| `yagmur.mp3` | [Rain (Heavy)_From open window, KaleidacousticsAudio](https://freesound.org/people/KaleidacousticsAudio/sounds/630424/) | CC0 | 1 dk 18 sn kayıttan 4 sn geçişle ~1 dk 14 sn döngü |
| `orman.mp3` | [Birds twittering in forest ambiance STEREO, katjajansen1997](https://freesound.org/people/katjajansen1997/sounds/538001/) | CC0 | 2 dk 12 sn kayıttan 5 sn geçişle ~2 dk 7 sn döngü; ani kuş sesleri kompresör + loudnorm ile yumuşatıldı (LRA 21 → 9 LU) |
| `somine.mp3` | [Crackling Fire, samarobryn](https://freesound.org/people/samarobryn/sounds/414767/) | CC0 | 1 dk kayıtta baştaki açılma (1,5 sn) ve sondaki kısılma (2,5 sn) kesildi, 3 sn geçişle ~53 sn döngü |

Eski `yagmur.mp3`, `orman.mp3` ve `somine.mp3` ilk commit'ten beri vardı ve kaynakları bilinmiyordu; Aralık 2026'da yukarıdaki CC0 kayıtlarla değiştirildi. Lisanslar her sesin Freesound sayfasından doğrulandı.
