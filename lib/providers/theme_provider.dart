import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';

class ThemeProvider extends ChangeNotifier {
  /// 'system' | 'light' | 'dark'
  static const String _modePrefKey = 'themeMode';
  // Eski sürümlerdeki aç/kapa anahtarı; yalnızca geçiş için okunur
  static const String _legacyDarkPrefKey = 'isDarkMode';

  ThemeMode _themeMode = ThemeMode.system;

  ThemeMode get themeMode => _themeMode;

  ThemeProvider() {
    reload();
  }

  /// Tercihi SharedPreferences'tan okur (açılışta ve yedekten geri yükleme sonrası).
  /// Hiç seçim yapılmamışsa telefonun ayarı (Sistem) izlenir.
  Future<void> reload() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_modePrefKey);
    if (stored != null) {
      _themeMode = ThemeMode.values.firstWhere((m) => m.name == stored, orElse: () => ThemeMode.system);
    } else {
      final legacyDark = prefs.getBool(_legacyDarkPrefKey);
      _themeMode = legacyDark == null ? ThemeMode.system : (legacyDark ? ThemeMode.dark : ThemeMode.light);
    }
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modePrefKey, mode.name);
  }

  /// Ana sayfadaki hızlı geçiş: o an görünen temanın tersini sabitler
  Future<void> toggleFrom(Brightness current) {
    return setThemeMode(current == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
  }

  ThemeData get lightTheme {
    return _withAppShapes(ThemeData(
      brightness: Brightness.light,
      primaryColor: const Color(0xFF1A3626), // Koyu Orman Yeşili
      scaffoldBackgroundColor: const Color(0xFFF9F6F0), // Yulaf
      cardColor: const Color(0xFFFFFFFF),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Color(0xFF1A3626)),
        // Saydam çubuk Flutter'a siyah görünür ve durum çubuğu simgeleri beyaz çizilir;
        // açık zeminde koyu simge iste (yalnızca durum çubuğu, gezinme çubuğuna dokunmaz)
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark, // Android
          statusBarBrightness: Brightness.light, // iOS
        ),
      ),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF1A3626),
        secondary: Color(0xFF8A9A5B), // Adaçayı
        surface: Color(0xFFF9F6F0),
        onPrimary: Color(0xFFF9F6F0),
        onSurface: Colors.black87,
        error: Color(0xFFC4573A), // Terakota (Zor rengiyle aynı aile; açık zeminde okunur koyuluk)
        onError: Colors.white,
        // Tanımsızken siyah kalıyordu (anahtar çerçevesi, çerçeveli düğmeler, sekme çizgisi); koyu
        // temadaki gibi yeşil aileden yumuşak bir ton. outline yulafta 3,5:1 (kenarlık için yeterli).
        outline: Color(0xFF7A8770),
        outlineVariant: Color(0xFFD3D8C6),
      ),
      iconTheme: const IconThemeData(color: Color(0xFF1A3626)),
      fontFamily: 'Quicksand',
      // Hazır metin temasındaki stiller 'Roboto' taşır ve yukarıdaki fontFamily'yi ezer;
      // apply ile düğmeler, başlıklar ve küçük yazılar dahil hepsi Quicksand olur
      textTheme: ThemeData.light().textTheme.apply(fontFamily: 'Quicksand').copyWith(
        bodyLarge: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626)),
        bodyMedium: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626)),
        titleLarge: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontWeight: FontWeight.bold),
      ),
    ));
  }

  // Gece Ormanı paleti: tüm yüzeyler aynı yeşil aileden (önceden Material'ın gri/mor varsayılanları karışıyordu).
  // Gövde metni saf krem yerine biraz kısık krem: gece uzun okumada göz yormaz.
  // Okunabilirlik: yazı olarak da kullanılan yeşil (primary) en açık kartta bile 5:1'in üstünde
  // (önceki #6B9A7B kartlarda 3,6–4,4 kalıyordu); ince Quicksand gövde metni koyu zeminde dağıldığı
  // için koyu temada bir kademe kalın (Medium).
  static const Color _nightBackground = Color(0xFF0F1F16);
  static const Color _nightText = Color(0xFFE4DFD3);
  static const Color _nightTitle = Color(0xFFF4F1EA);

  ThemeData get darkTheme {
    return _withAppShapes(ThemeData(
      brightness: Brightness.dark,
      primaryColor: const Color(0xFFF9F6F0), // Yulaf
      scaffoldBackgroundColor: _nightBackground,
      cardColor: const Color(0xFF183022), // Koyu Yeşilin bir tık açığı (Kartlar)
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: _nightText),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light, // Android
          statusBarBrightness: Brightness.dark, // iOS
        ),
      ),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF8DBA9C), // Açık adaçayı yeşili: koyu kartlarda yazı olarak da okunur
        onPrimary: _nightBackground,
        secondary: Color(0xFF8A9A5B),
        onSecondary: _nightBackground,
        surface: _nightBackground,
        onSurface: _nightText,
        onSurfaceVariant: Color(0xFFC9C4B8),
        surfaceContainerLowest: Color(0xFF0B1810),
        surfaceContainerLow: Color(0xFF132619),
        surfaceContainer: Color(0xFF17301F),
        surfaceContainerHigh: Color(0xFF1C3626),
        surfaceContainerHighest: Color(0xFF223F2D),
        outline: Color(0xFF5E7A68), // kartın üstünde 3:1 (önceki ton anahtar çerçevesinde kayboluyordu)
        outlineVariant: Color(0xFF2A4233),
        error: Color(0xFFE88A6C), // Terakota (koyu zeminde okunur açıklık)
        onError: _nightBackground,
      ),
      iconTheme: const IconThemeData(color: _nightText),
      fontFamily: 'Quicksand',
      // Hazır koyu stillerin rengi Material'ın morumsu beyazı; hepsi gece paletinden
      textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Quicksand', bodyColor: _nightText, displayColor: _nightTitle).copyWith(
        bodyLarge: const TextStyle(fontFamily: 'Quicksand', color: _nightText, fontWeight: FontWeight.w500),
        bodyMedium: const TextStyle(fontFamily: 'Quicksand', color: _nightText, fontWeight: FontWeight.w500),
        bodySmall: const TextStyle(fontFamily: 'Quicksand', color: _nightText, fontWeight: FontWeight.w500),
        titleLarge: const TextStyle(fontFamily: 'Quicksand', color: _nightTitle, fontWeight: FontWeight.bold),
      ),
    ));
  }

  /// Uygulamanın köşe dili tek yerde: alanlar, menüler ve bildirimler 16, diyaloglar ve alt
  /// pencereler 24 (AppConstants.borderRadiusMd / Lg). Material'ın varsayılanları açılır menüde 2–4,
  /// metin alanında alt çizgi, bildirim şeridinde düz köşe veriyordu.
  static ThemeData _withAppShapes(ThemeData base) {
    final colorScheme = base.colorScheme;
    final md = BorderRadius.circular(AppConstants.borderRadiusMd);
    OutlineInputBorder outline(Color color, [double width = 1]) =>
        OutlineInputBorder(borderRadius: md, borderSide: BorderSide(color: color, width: width));
    return base.copyWith(
      // Bütün metin alanları ve açılır listeler aynı yuvarlak, dolgulu çerçevede (önceden Ders ve
      // Konu alt çizgili, hemen altındaki Not ve Etiket çerçeveliydi)
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: base.scaffoldBackgroundColor,
        border: outline(colorScheme.secondary.withValues(alpha: 0.5)),
        enabledBorder: outline(colorScheme.secondary.withValues(alpha: 0.5)),
        focusedBorder: outline(colorScheme.primary, 2),
        errorBorder: outline(colorScheme.error),
        focusedErrorBorder: outline(colorScheme.error, 2),
        disabledBorder: outline(colorScheme.onSurface.withValues(alpha: 0.12)),
      ),
      popupMenuTheme: PopupMenuThemeData(shape: RoundedRectangleBorder(borderRadius: md)),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppConstants.borderRadiusLg)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppConstants.borderRadiusLg)),
        ),
      ),
      // Ekranın altına yapışık düz şerit yerine yüzen, yuvarlak bildirim
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: md),
      ),
      // Rengi Material'ın varsayılanı, yalnızca köşe 4 yerine 8
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: base.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.9)
              : Colors.grey.shade700.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      chipTheme: const ChipThemeData(shape: StadiumBorder()),
    );
  }
}
