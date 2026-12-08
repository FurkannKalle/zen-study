import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lisans sayfasında (Ayarlar > "Açık Kaynak Lisansları") paket olmayan, uygulamaya gömülü
/// varlıkların lisansları. Paketlerinkini Flutter kendiliğinden ekler.
/// Odak seslerinin hepsi CC0 ya da kendi üretimimiz (assets/SES_KAYNAKLARI.md); lisans metni gerektirmez.
const String quicksandLicenseAsset = 'assets/fonts/OFL.txt';

bool _registered = false;

/// Bir kez çağrılır (açılışta). Metin yalnızca lisans sayfası açılınca okunur.
void registerBundledLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    // Quicksand: SIL Open Font License 1.1 (lisans, yazı tipiyle birlikte dağıtılmasını şart koşar)
    final text = await rootBundle.loadString(quicksandLicenseAsset);
    yield LicenseEntryWithLineBreaks(const ['Quicksand'], text);
  });
}
