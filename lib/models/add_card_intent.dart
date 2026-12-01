import '../core/parsing.dart';

/// `POST /eshop/saved-cards` javobi (§6) — **boshlangan** karta biriktirish.
///
/// Nomi [PaymentIntent] bilan ataylab bir xil shaklda: ikkisi ham «server
/// oqimni boshladi, bank sahifasining linki va muddati mana» degan javob, va
/// ikkisi ham ekranda bir xil ishlanadi — link tizim brauzerida ochiladi,
/// natija esa linkdan emas, serverdan o'qiladi.
///
/// **Karta ma'lumoti bu yerda ham yo'q:** mijoz PAN, muddat va SMS kodini
/// bankning o'z sahifasida kiritadi (§6 p.3), ilovaga faqat [savedCardId] va
/// keyinroq `GET /eshop/saved-cards` dagi maskalangan qator qaytadi. Shuning
/// uchun bu sinfda CVV ham, PAN ham yo'q va qo'shilmaydi (§8.5.6.5, §19).
///
/// Parse hech qachon exception tashlamaydi.
class AddCardIntent {
  const AddCardIntent({
    this.savedCardId,
    this.addCardUrl,
    this.expiresAt,
    this.status = '',
  });

  /// Yaratilgan kartaning id'si — hali `PENDING`, ya'ni to'lovga yaramaydi.
  ///
  /// Nullable: fabrikatsiya qilingan `0` keyinchalik `DELETE
  /// /eshop/saved-cards/0` bo'lib ketardi.
  final int? savedCardId;

  /// Bankning karta biriktirish sahifasi; hujjat bo'yicha **24 soat** yashaydi.
  ///
  /// [PaymentIntent.checkoutUrl] kabi **faqat tizim brauzerida** ochiladi
  /// (Android: Chrome Custom Tabs, iOS: `SFSafariViewController`). Oddiy
  /// WebView taqiqlangan: karta biriktirishda ham 3-D Secure bank ilovasiga
  /// o'tish bo'ladi (§0, §8.5.1, §19).
  ///
  /// Nullable: kalit kelmasa ochadigan narsa yo'q va ekran buni o'zi
  /// aytadi — bo'sh satr «ochildi, lekin hech narsa bo'lmadi» bo'lib
  /// qolardi.
  final String? addCardUrl;

  /// [addCardUrl] ning muddati (`LocalDateTime`, Toshkent devor-soati
  /// freymi — `lib/core/parsing.dart`).
  final DateTime? expiresAt;

  /// Hujjatda javob har doim `PENDING` (§6) — **xom satr**, enum emas:
  /// serverning noma'lum qiymati ilovani yiqitmasligi kerak.
  ///
  /// Karta `ACTIVE` bo'lgani bu javobdan bilinmaydi: u bank sahifasida
  /// tugagach `GET /eshop/saved-cards` dan o'qiladi (§6 p.5).
  final String status;

  /// Karta biriktirish boshlandi va hali tugamagan.
  bool get isPending => status == 'PENDING';

  factory AddCardIntent.fromJson(Map<String, dynamic> json) => AddCardIntent(
        savedCardId: parseIntField(json['savedCardId']),
        addCardUrl: parseNonBlank(json['addCardUrl']),
        expiresAt: parseServerDateTime(parseString(json['expiresAt'])),
        status: parseNonBlank(json['status']) ?? '',
      );
}
