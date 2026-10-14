import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:soru_takip_uygulamasi/services/backup_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('zen_backup_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  Map<String, dynamic> validManifest() => {
        'app': BackupService.appId,
        'formatVersion': BackupService.formatVersion,
        'schemaVersion': 7,
      };

  Map<String, dynamic> questionRow(String imageName) => {
        'id': 1,
        'imagePath': imageName,
        'subject': 'Matematik',
        'topic': 'Türev ve İntegral', // Türkçe karakterler bozulmamalı
        'exam': 'YKS',
        'note': 'Şıkları tekrar çöz',
        'category': null,
        'nextReviewDate': '2026-10-13T10:00:00.000',
        'isLearned': 0,
        'createdAt': '2026-10-01T10:00:00.000',
        'interval': 3,
        'easeFactor': 2.5,
        'reviewCount': 2,
      };

  /// Elle zip oluşturur (geçersiz/kötü niyetli yedek senaryoları için)
  Future<String> buildRawZip(Map<String, List<int>> entries) async {
    final zipPath = p.join(tempDir.path, 'raw.zip');
    final encoder = ZipFileEncoder()..create(zipPath);
    entries.forEach((name, bytes) => encoder.addArchiveFile(ArchiveFile.bytes(name, bytes)));
    await encoder.close();
    return zipPath;
  }

  List<int> jsonBytes(Object value) => utf8.encode(jsonEncode(value));

  test('dışa aktarılan yedek aynı içerikle geri okunur', () async {
    final imageBytes = List<int>.generate(2048, (i) => i % 256);
    final imagePath = p.join(tempDir.path, 'compressed_1.jpg');
    File(imagePath).writeAsBytesSync(imageBytes);

    final zipPath = p.join(tempDir.path, 'yedek.zip');
    final prefs = <String, Object>{
      'selectedExam': 'YKS',
      'currentStreak': 5,
      'isDarkMode': true,
      'dailyReviews': '{"2026-10-13":4}',
    };

    await BackupService.writeArchive(
      zipPath: zipPath,
      manifest: validManifest(),
      questions: [questionRow('compressed_1.jpg')],
      prefs: prefs,
      imagePaths: [imagePath],
    );

    final extractDir = p.join(tempDir.path, 'extract');
    final contents = await BackupService.readArchive(zipPath, extractDir);

    expect(contents.questions, hasLength(1));
    expect(contents.questions.single['topic'], 'Türev ve İntegral');
    expect(contents.questions.single['note'], 'Şıkları tekrar çöz');
    expect(contents.questions.single['easeFactor'], 2.5);
    expect(contents.prefs, prefs);

    final restoredImage = File(p.join(contents.imagesDir, 'compressed_1.jpg'));
    expect(restoredImage.readAsBytesSync(), imageBytes);
  });

  test('zip olmayan dosya reddedilir', () async {
    final path = p.join(tempDir.path, 'bozuk.zip');
    File(path).writeAsStringSync('bu bir zip değil');

    expect(
      () => BackupService.readArchive(path, p.join(tempDir.path, 'extract')),
      throwsA(isA<BackupException>()),
    );
  });

  test('manifest olmayan zip reddedilir', () async {
    final zipPath = await buildRawZip({
      'questions.json': jsonBytes([]),
      'prefs.json': jsonBytes({}),
    });

    expect(
      () => BackupService.readArchive(zipPath, p.join(tempDir.path, 'extract')),
      throwsA(isA<BackupException>()),
    );
  });

  test('başka uygulamaya ait manifest reddedilir', () async {
    final zipPath = await buildRawZip({
      'manifest.json': jsonBytes({'app': 'baska_uygulama', 'formatVersion': 1}),
      'questions.json': jsonBytes([]),
      'prefs.json': jsonBytes({}),
    });

    expect(
      () => BackupService.readArchive(zipPath, p.join(tempDir.path, 'extract')),
      throwsA(isA<BackupException>()),
    );
  });

  test('daha yeni biçim sürümündeki yedek reddedilir', () async {
    final zipPath = await buildRawZip({
      'manifest.json': jsonBytes({...validManifest(), 'formatVersion': BackupService.formatVersion + 1}),
      'questions.json': jsonBytes([]),
      'prefs.json': jsonBytes({}),
    });

    expect(
      () => BackupService.readArchive(zipPath, p.join(tempDir.path, 'extract')),
      throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('güncelle'))),
    );
  });

  test('zorunlu alanı eksik soru reddedilir', () async {
    final row = questionRow('a.jpg')..remove('subject');
    final zipPath = await buildRawZip({
      'manifest.json': jsonBytes(validManifest()),
      'questions.json': jsonBytes([row]),
      'prefs.json': jsonBytes({}),
    });

    expect(
      () => BackupService.readArchive(zipPath, p.join(tempDir.path, 'extract')),
      throwsA(isA<BackupException>()),
    );
  });

  test('klasör dışına yazmaya çalışan görsel adı (zip-slip) yalnızca images altına yazılır', () async {
    final zipPath = await buildRawZip({
      'manifest.json': jsonBytes(validManifest()),
      'questions.json': jsonBytes([]),
      'prefs.json': jsonBytes({}),
      'images/../../kotu.jpg': [1, 2, 3],
    });

    final extractDir = p.join(tempDir.path, 'nested', 'extract');
    final contents = await BackupService.readArchive(zipPath, extractDir);

    expect(File(p.join(contents.imagesDir, 'kotu.jpg')).existsSync(), isTrue);
    expect(File(p.join(tempDir.path, 'kotu.jpg')).existsSync(), isFalse);
    expect(File(p.join(tempDir.path, 'nested', 'kotu.jpg')).existsSync(), isFalse);
  });
}
