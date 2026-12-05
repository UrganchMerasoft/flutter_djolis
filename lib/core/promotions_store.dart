import 'package:flutter/foundation.dart';

import '../api/promotions_api.dart';
import '../models/product.dart';
import '../models/promotion.dart';
import 'api_exception.dart';

/// Server aksiyalarni biladimi.
enum PromotionsAvailability {
  /// Hali so'ralmagan.
  unknown,

  /// Server javob berdi (ro'yxat bo'sh bo'lishi mumkin).
  available,

  /// Kodsiz `404`: server hali deploy qilinmagan, bo'lim yashiriladi.
  unsupported,
}

/// Aksiyalar ro'yxati va kartochkasining sessiya keshi.
///
/// Faqat ro'yxat va kartochkadagi `products` keshlanadi (sovg'a tovarini
/// tanlash uchun, [giftProduct]). `files[].url` qisqa muddatli imzolangan
/// havola, shuning uchun [detail] har safar serverga boradi.
class PromotionsStore extends ChangeNotifier {
  PromotionsStore(this._api);

  final PromotionsApi _api;

  PromotionsAvailability _availability = PromotionsAvailability.unknown;
  List<PromotionItem> _items = const [];
  ApiException? _error;
  bool _loaded = false;
  Future<void>? _inFlight;
  final Map<int, Map<int, Product>> _giftProducts = {};

  PromotionsAvailability get availability => _availability;
  List<PromotionItem> get items => _items;
  ApiException? get error => _error;

  /// Ro'yxatni yuklaydi. Muvaffaqiyatli yuklangan bo'lsa va [force] yo'q
  /// bo'lsa — serverga bormaydi. Bir vaqtdagi chaqiruvlar bitta so'rovni
  /// baham ko'radi.
  Future<void> load({bool force = false}) {
    if (!force && _loaded) return Future.value();
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<void> _load() async {
    _error = null;
    try {
      final list = await _api.list();
      if (list == null) {
        _availability = PromotionsAvailability.unsupported;
        _items = const [];
      } else {
        _availability = PromotionsAvailability.available;
        _items = list;
      }
      _loaded = true;
    } on ApiException catch (e) {
      // availability va eski ro'yxat saqlanadi: vaqtincha xato bo'limni
      // yashirmasligi kerak.
      _error = e;
    } catch (e) {
      // Kutilmagan xato (masalan, o'qishdagi FormatException) ham tashqariga
      // chiqmasligi kerak: forget() natijani kutmaydi.
      _error = ApiException.serverFault('aksiyalar ro\'yxati o\'qilmadi: $e');
    }
    notifyListeners();
  }

  /// Aksiya kartochkasi. Doim serverdan; `products` keshga yoziladi va
  /// qaytishdan oldin [giftProduct] uchun tayyor bo'ladi.
  Future<PromotionDetail> detail(int id) async {
    final d = await _api.detail(id);
    _giftProducts[id] = {for (final p in d.products) p.product.id: p.product};
    return d;
  }

  /// Aksiyaning oxirgi muvaffaqiyatli kartochkasidagi tovar; yo'q bo'lsa `null`.
  Product? giftProduct(int promotionId, int productId) =>
      _giftProducts[promotionId]?[productId];

  /// Aksiya endi mavjud emas ([ApiException.isPromotionNotAvailable] /
  /// [ApiException.isPromotionGone]): keshi tozalanib, ro'yxat qayta olinadi.
  void forget(int promotionId) {
    _giftProducts.remove(promotionId);
    load(force: true);
  }
}
