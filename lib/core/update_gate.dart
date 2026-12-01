import 'dart:io';

import 'package:flutter/foundation.dart';

/// «Ilovani yangilang» to'sig'i — butun ilova darajasida.
///
/// Server har qanday `/eshop/**` so'rovga `426 APP_VERSION_UNSUPPORTED`
/// qaytarishi mumkin (§4). Avval bu faqat login ekranida ushlanardi: kirib
/// bo'lgan mijoz uchun u oddiy xato bo'lib ko'rinardi va ilova ishlayverardi,
/// holbuki server endi **hech bir** so'rovni qabul qilmaydi.
///
/// Shuning uchun bayroq shu yerda, ildizda turadi: [ApiClient] uni yoqadi,
/// `Wrapper` esa kuzatib, butun ilova o'rniga yangilash ekranini chizadi.
/// Qaysi ekrandan, qaysi so'rovdan kelishining ahamiyati yo'q.
///
/// **Qaytarib o'chirilmaydi**: mijoz ilovani yangilaguncha holat
/// o'zgarmaydi, o'chirish esa uni yana bloklangan so'rovlar oqimiga
/// qaytarardi. Ilova qayta ishga tushganda bayroq tabiiy ravishda tozalanadi
/// va birinchi `426` uni qayta yoqadi.
class UpdateGate extends ChangeNotifier {
  bool _required = false;
  String? _message;

  /// Ilovani yangilash shartmi.
  bool get required => _required;

  /// Serverning o'z matni — u allaqachon mijoz tilida va aniqroq
  /// (`minVersion` ni ham aytishi mumkin). Yo'q bo'lsa ekran o'z matnini
  /// ishlatadi.
  String? get message => _message;

  /// `426` kelganda chaqiriladi. Takroriy chaqiruvlar tinglovchilarni
  /// bezovta qilmaydi — bitta so'rov emas, o'nlab so'rov yiqilishi mumkin.
  void require({String? message}) {
    final changed = !_required || (message != null && message != _message);
    _required = true;
    if (message != null && message.isNotEmpty) _message = message;
    if (changed) notifyListeners();
  }

  /// Faqat testlar uchun: global nusxa testlar orasida qayta ishlatiladi.
  @visibleForTesting
  void reset() {
    _required = false;
    _message = null;
  }
}

/// Ilovadagi yagona nusxa.
///
/// [Eshop] singleton'i kabi global: `ApiClient` uni so'rov yo'lidan yoqadi,
/// `Wrapper` esa ildizda kuzatadi. Ikkisining orasida uni qo'ldan-qo'lga
/// uzatadigan tabiiy yo'l yo'q.
final UpdateGate updateGate = UpdateGate();

/// Joriy platformaning do'kon havolasi.
///
/// Havolalar ilovadagi QR rasmlaridan olingan (`assets/images/qr_google_djolis.jpg`,
/// `qr_djolis_appstore.jpg`)
/// — ular testerlarga tarqatiladigan o'sha manzillar.
String storeUrl({TargetPlatform? platform}) {
  // Webda `Platform` ishlamaydi; brauzer qaysi OS da ekanini
  // `defaultTargetPlatform` aytadi (iPhone Safari -> iOS).
  final ios = platform == null
      ? (kIsWeb
          ? defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS
          : Platform.isIOS || Platform.isMacOS)
      : platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  return ios
      ? 'https://apps.apple.com/app/id6736938912'
      : 'https://play.google.com/store/apps/details?id=uz.merasoft.flutter_djolis';
}
