import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class CompressService {
  CompressService._();

  /// Sıkıştırma işlemi yapar ve sıkıştırılmış dosyanın kendisini (File) döner.
  /// İşlem bitince RAM ve depolama dolmaması için dönümlük (geçici) orjinal dosyayı silmezsek de,
  /// geçici klasöre kaydedeceğimiz için sorun olmaz. Lakin biz bu servisi
  /// AddQuestionPage'de kalıcı dizine kaydetmeden önce araya sokacağız.
  static Future<File?> compressImage(File file) async {
    try {
      final tempDir = await getTemporaryDirectory();
      
      // Geçici dosya adı
      final targetPath = '${tempDir.path}/compressed_${DateTime.now().millisecondsSinceEpoch}.jpg';
      
      var result = await FlutterImageCompress.compressAndGetFile(
        file.absolute.path,
        targetPath,
        quality: 80, // Okunabilirliği düşürmeden %80 kalite
        format: CompressFormat.jpeg,
      );
      
      if (result != null) {
        return File(result.path);
      }
      return null;
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      debugPrint("Görsel sıkıştırma hatası: $e");
      return null; // Hata olursa null dön, sistemi çökertme
    }
  }

  /// Seçilen görseli sıkıştırıp belge klasörüne kalıcı olarak kaydeder ve mutlak yolunu döner.
  /// Soru ve çözüm fotoğrafı aynı yoldan geçer; dosya ismi öneki yalnızca ayırt etmek içindir.
  static Future<String> persistImage(File source, {String prefix = 'compressed'}) async {
    final File? compressed = await compressImage(source);
    final File fileToSave = compressed ?? source;
    final Directory appDir = await getApplicationDocumentsDirectory();
    final String targetPath = p.join(appDir.path, '${prefix}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    // I/O işlemleri Isolate ile arka planda: arayüz donmaz
    return saveAndCleanImage(fileToSave.path, targetPath, compressed?.path);
  }

  /// Disk G/Ç (I/O) işlemlerinin Main Thread'i (Arayüzü) dondurmaması için kopyalama ve temizlik
  /// adımları tamamen arka plandaki bir Isolate aracılığıyla gerçekleşir.
  static Future<String> saveAndCleanImage(String sourcePath, String targetPath, String? compressPath) async {
    return await Isolate.run(() async {
      final fileToSave = File(sourcePath);
      
      // I/O yoğun kopyalama
      final savedImage = await fileToSave.copy(targetPath);
      
      // I/O yoğun temizlik (temp dosyalar)
      if (compressPath != null) {
        final cFile = File(compressPath);
        if (cFile.existsSync()) cFile.deleteSync();
      }
      // Orijinal geçici resmi de sil (zaten kopyalandı)
      final tempOrig = File(sourcePath);
      if (tempOrig.existsSync()) tempOrig.deleteSync();
      
      return savedImage.path;
    });
  }
}
