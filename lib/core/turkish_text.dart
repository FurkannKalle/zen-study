/// Türkçe büyük/küçük harf ve fazla boşluk farkı yok sayılır ("Işık " = "ışık"). Dart'ın
/// toLowerCase'i "I"yı "i" yaptığı için önce elle çevrilir.
String normalizeTurkish(String text) =>
    text.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

const Map<String, String> _plainLetters = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u'};

/// Arama anahtarı: Türkçe harf kullanmadan yazan da bulsun ("turev" = "Türev")
String searchKey(String text) => normalizeTurkish(text).replaceAllMapped(RegExp('[çğıöşü]'), (m) => _plainLetters[m[0]]!);
