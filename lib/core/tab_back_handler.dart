/// Kendi içinde geri tuşuyla kapanan bir durumu olan sekme (kütüphanede seçim modu, odakta karalama
/// kağıdı). Durumu kapattıysa true döner; false ise geri tuşu sekme değiştirir.
abstract interface class TabBackHandler {
  bool handleBack();
}
