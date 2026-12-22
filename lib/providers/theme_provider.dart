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
        onSecondary: Color(0xFF1A3626),
        surface: Color(0xFFF9F6F0),
        onPrimary: Color(0xFFF9F6F0),
        onSurface: Colors.black87,
        // Tanımsızken hepsi sayfa zeminiyle aynı renge düşüyor, kartlar kayboluyordu. Kartlar beyaz
        // (cardColor); bu tonlar anahtar zemini, yer tutucu ve diyalog gibi ara yüzeyler için.
        onSurfaceVariant: Color(0xFF4B574C),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Color(0xFFFDFBF7),
        surfaceContainer: Color(0xFFF3F0E7),
        surfaceContainerHigh: Color(0xFFEEEBE0),
        surfaceContainerHighest: Color(0xFFE7E6DA),
        // Seçili bölüm (Aktif/Arşiv, Tema): önceden koyu zeytin üstüne siyah yazıydı
        secondaryContainer: Color(0xFFDCE6D3),
        onSecondaryContainer: Color(0xFF1A3626),
        primaryContainer: Color(0xFFDCE6D3),
        onPrimaryContainer: Color(0xFF1A3626),
        // Bildirim şeridi (SnackBar)
        inverseSurface: Color(0xFF1A3626),
        onInverseSurface: Color(0xFFF9F6F0),
        inversePrimary: Color(0xFFA9CDB5),
        error: Color(0xFFA84226), // Terakota (Zor rengiyle aynı; yulaf zeminde de 4,5:1'in üstünde)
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
        // Gövde metni Medium: Quicksand'in normal kalınlığı küçük yazıda fazla ince kalıyordu
        bodyLarge: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontWeight: FontWeight.w500),
        bodyMedium: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontWeight: FontWeight.w500),
        bodySmall: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontWeight: FontWeight.w500),
        // Yazı rolleri: sayfa/pencere başlığı 20, kart ve bölüm başlığı 17, satır başlığı 15
        titleLarge: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontSize: 20, fontWeight: FontWeight.bold),
        titleMedium: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontSize: 17, fontWeight: FontWeight.bold),
        titleSmall: const TextStyle(fontFamily: 'Quicksand', color: Color(0xFF1A3626), fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ));
  }

  // Gece Ormanı paleti: tüm yüzeyler aynı yeşil aileden (önceden Material'ın gri/mor varsayılanları karışıyordu).
  // Gövde metni saf krem yerine biraz kısık krem: gece uzun okumada göz yormaz.
  // Okunabilirlik: yazı olarak da kullanılan yeşil (primary) en açık kartta bile 5:1'in üstünde
  // (önceki #6B9A7B kartlarda 3,6–4,4 kalıyordu); ince Quicksand gövde metni koyu zeminde dağıldığı
  // için burada da Medium.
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
        secondaryContainer: Color(0xFF34553F),
        onSecondaryContainer: _nightText,
        primaryContainer: Color(0xFF34553F),
        onPrimaryContainer: _nightText,
        inverseSurface: _nightText,
        onInverseSurface: _nightBackground,
        inversePrimary: Color(0xFF2E5C40),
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
        titleLarge: const TextStyle(fontFamily: 'Quicksand', color: _nightTitle, fontSize: 20, fontWeight: FontWeight.bold),
        titleMedium: const TextStyle(fontFamily: 'Quicksand', color: _nightTitle, fontSize: 17, fontWeight: FontWeight.bold),
        titleSmall: const TextStyle(fontFamily: 'Quicksand', color: _nightTitle, fontSize: 15, fontWeight: FontWeight.w600),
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
    final buttonText = base.textTheme.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.bold);
    // Ana eylem düğmesi her ekranda aynı: dolu yeşil, hap biçimli, gölgesiz. Üç "Kaydet" düğmesi
    // stil verilmediği için sayfa zemininde soluk yazı olarak kalıyordu.
    final primaryButton = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
          ? colorScheme.onSurface.withValues(alpha: 0.12)
          : colorScheme.primary),
      foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
          ? colorScheme.onSurface.withValues(alpha: 0.5)
          : colorScheme.onPrimary),
      elevation: const WidgetStatePropertyAll(0),
      minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24, vertical: 12)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: WidgetStatePropertyAll(buttonText),
    );
    // Quicksand geniş bir yazı tipi: Material'ın 0,5 harf aralığıyla "Kütüphane" beş öğeli alt
    // çubukta dar telefonda iki satıra kayıyordu. Ölçüler Material 3 labelMedium'unki; açıkça
    // yazılır çünkü ThemeData.textTheme boyut taşımaz (Theme.of ekler, bileşen temalarına eklemez).
    // Renkler de Material 3 varsayılanlarıyla aynı.
    final navLabel = base.textTheme.labelMedium!
        .copyWith(fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500, letterSpacing: 0);
    return base.copyWith(
      navigationBarTheme: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith((states) => navLabel.copyWith(
              color: states.contains(WidgetState.selected) ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
            )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        selectedLabelTextStyle: navLabel.copyWith(color: colorScheme.onSurface),
        unselectedLabelTextStyle: navLabel.copyWith(color: colorScheme.onSurface),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(style: primaryButton),
      filledButtonTheme: FilledButtonThemeData(style: primaryButton),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
          side: WidgetStatePropertyAll(BorderSide(color: colorScheme.outline)),
          textStyle: WidgetStatePropertyAll(buttonText),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(textStyle: WidgetStatePropertyAll(buttonText.copyWith(fontSize: 14))),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        elevation: 2,
        extendedTextStyle: buttonText,
      ),
      dividerTheme: DividerThemeData(color: colorScheme.outlineVariant, thickness: 1, space: 1),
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
      popupMenuTheme: PopupMenuThemeData(color: base.cardColor, shape: RoundedRectangleBorder(borderRadius: md)),
      dialogTheme: DialogThemeData(
        backgroundColor: base.cardColor,
        titleTextStyle: base.textTheme.titleLarge,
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
        // Zemin, yazı ve düğme rengi tek yerde: ekranlar kendi rengini verince biri okunmaz kalıyordu
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: base.textTheme.bodyMedium!.copyWith(color: colorScheme.onInverseSurface, fontWeight: FontWeight.w600),
        actionTextColor: colorScheme.inversePrimary,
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
      // Seçilebilen bütün çipler (ders, etiket, şık, kaynak): seçiliyken dolu yeşil
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        showCheckmark: false,
        backgroundColor: base.cardColor,
        selectedColor: colorScheme.primary,
        side: WidgetStateBorderSide.resolveWith((states) =>
            BorderSide(color: states.contains(WidgetState.selected) ? colorScheme.primary : colorScheme.outlineVariant)),
        labelStyle: base.textTheme.labelLarge!.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.selected) ? colorScheme.onPrimary : colorScheme.onSurface),
        ),
      ),
    );
  }
}
