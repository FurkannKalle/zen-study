import 'package:flutter/foundation.dart';
import '../core/constants.dart';

/// Ayarlar > Destek satırlarının bağlantı ve metinleri (platformdan bağımsız, test edilebilir)

/// Uygulamanın mağaza bağlantısı: iOS'ta App Store numarası varsa App Store, yoksa Play
String storeUrl(TargetPlatform platform, {String? appStoreId = AppConstants.appStoreId}) {
  if (platform == TargetPlatform.iOS && appStoreId != null) {
    return 'https://apps.apple.com/app/id$appStoreId';
  }
  return AppConstants.playStoreUrl;
}

/// "Uygulamayı Değerlendir" bu platformda gösterilir mi (iOS'ta App Store numarası gerekir)
bool canOpenStoreListing(TargetPlatform platform, {String? appStoreId = AppConstants.appStoreId}) =>
    platform == TargetPlatform.android || (platform == TargetPlatform.iOS && appStoreId != null);

/// "Arkadaşınla Paylaş" metni
String appShareText(String url) =>
    'Yanlış yaptığın soruların fotoğrafını çek, zamanı gelince tekrar et. Zen Studyo: $url';

/// Geri bildirim e-postası: konu ve sürüm bilgisi hazır, gövdenin başı kullanıcıya boş bırakılır.
/// Boşluklar %20 olarak kodlanır (queryParameters '+' yazıyor, bazı e-posta uygulamaları onu olduğu gibi gösteriyor).
Uri feedbackMailUri(String email, {String? version, required String platformName}) {
  final info = [AppConstants.appName, ?version, platformName].join(' · ');
  final params = {
    'subject': '${AppConstants.appName} geri bildirim',
    'body': '\n\n\n— $info',
  };
  final query = params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  return Uri(scheme: 'mailto', path: email, query: query);
}
