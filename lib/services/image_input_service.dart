import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants.dart';

/// Kırpıcının hazır kare oranı Android'de her dilde "square" yazar; aynı oran Türkçe adla verilir.
/// (iOS hazır adı kendisi çevirir, orada değiştirilmez.)
class _SquareRatio implements CropAspectRatioPresetData {
  const _SquareRatio();

  @override
  String get name => 'Kare';

  @override
  (int, int)? get data => (1, 1);
}

/// Kamera/galeriden görsel alma ve kırpma: soru fotoğrafı ile çözüm fotoğrafı aynı akışı kullanır
class ImageInputService {
  ImageInputService._();

  static final ImagePicker _picker = ImagePicker();

  /// "Kamerayla çek / Galeriden seç" alt sayfası; seçilen kaynak ya da vazgeçilirse null
  static Future<ImageSource?> chooseSource(BuildContext context) {
    final theme = Theme.of(context);
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Wrap(
            children: [
              ListTile(
                leading: Icon(Icons.camera_alt, color: theme.colorScheme.primary),
                title: Text('Kamerayla çek', style: TextStyle(color: theme.colorScheme.onSurface, fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: Icon(Icons.photo_library, color: theme.colorScheme.secondary),
                title: Text('Galeriden seç', style: TextStyle(color: theme.colorScheme.onSurface, fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Görseli alır ve kırpma ekranından geçirir; kullanıcı vazgeçerse null.
  /// Hatalar çağırana fırlatılır (kullanıcıya mesaj ve Sentry orada).
  static Future<File?> pickAndCrop(ImageSource source, {required String cropTitle}) async =>
      (await pickAndCropKeepingOriginal(source, cropTitle: cropTitle))?.cropped;

  /// [pickAndCrop] gibi, ama kırpılmamış tam hali de döner: kitapta sorunun üstünde çözülmüş bir
  /// sayfada soru kısmı kırpılır, tam hali çözüm fotoğrafı olarak saklanabilir (tek fotoğraf yeter)
  static Future<({File cropped, File original})?> pickAndCropKeepingOriginal(ImageSource source, {required String cropTitle}) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (picked == null) return null;

    final CroppedFile? cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      compressQuality: 100,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: cropTitle,
          toolbarColor: const Color(0xFF1A3626),
          toolbarWidgetColor: Colors.white,
          // Seçili oran ve araç: kırpıcının varsayılan turuncusu yerine uygulamanın yaprak yeşili
          // (alttaki beyaz şeritte de koyu çubukta da okunur)
          activeControlsWidgetColor: AppConstants.primaryAccent,
          initAspectRatio: CropAspectRatioPreset.original,
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            _SquareRatio(),
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
          lockAspectRatio: false,
        ),
        IOSUiSettings(title: cropTitle),
      ],
    );
    return cropped == null ? null : (cropped: File(cropped.path), original: File(picked.path));
  }
}
