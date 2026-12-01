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
| `yagmur.mp3` | Bilinmiyor | **Belirsiz** | İlk commit'ten beri var; CC0 bir kayıtla değiştirilmeli |
| `orman.mp3` | Bilinmiyor | **Belirsiz** | İlk commit'ten beri var; CC0 bir kayıtla değiştirilmeli |
| `somine.mp3` | Bilinmiyor | **Belirsiz** | İlk commit'ten beri var; CC0 bir kayıtla değiştirilmeli |
