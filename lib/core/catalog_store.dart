import 'package:flutter/foundation.dart';

import '../api/catalog_api.dart';
import '../models/catalog_snapshot.dart';
import '../models/catalog_taxonomy.dart';
import 'api_exception.dart';

/// Katalogning xotiradagi nusxasi va uni yangilash siyosati.
///
/// Katalog `GET /eshop/products/all` dan bir butun keladi: shartli yuklash ham
/// (`ETag` yo'q), qisman yangilash ham (mahsulotda `updatedAt` yo'q) mumkin
/// emas (Q114, N16). Shuning uchun u bu yerda saqlanadi va **har ekranda
/// emas**, faqat uchta holatda qayta o'qiladi: ilova ochilganda,
/// pull-to-refresh'da va ~10 daqiqadan keyin qaytganda.
class CatalogStore extends ChangeNotifier {
  CatalogStore(
    this._api, {
    Duration staleAfter = const Duration(minutes: 10),
    DateTime Function()? now,
  })  : _staleAfter = staleAfter,
        _now = now ?? DateTime.now;

  final CatalogApi _api;
  final Duration _staleAfter;
  final DateTime Function() _now;

  CatalogSnapshot? _snapshot;
  List<CatalogCategory> _categories = const [];
  List<CatalogBrand> _brands = const [];
  ApiException? _error;
  bool _loading = false;
  DateTime? _loadedAt;
  Future<void>? _inFlight;

  CatalogSnapshot? get snapshot => _snapshot;
  List<CatalogCategory> get categories => _categories;
  List<CatalogBrand> get brands => _brands;
  ApiException? get error => _error;
  bool get isLoading => _loading;

  /// Katalog bir marta muvaffaqiyatli yuklanganmi.
  bool get hasCatalog => _snapshot != null;

  /// Oxirgi muvaffaqiyatli yuklashdan beri [_staleAfter] o'tganmi.
  bool get isStale {
    final at = _loadedAt;
    return at == null || _now().difference(at) >= _staleAfter;
  }

  /// Katalogni yuklaydi.
  ///
  /// Yangi bo'lsa va [force] berilmagan bo'lsa — hech narsa qilmaydi: ekran
  /// almashganda katalog qayta yuklanib qolmasligi kerak.
  ///
  /// Bir vaqtda kelgan chaqiruvlar bitta so'rovni baham ko'radi: ikkita ekran
  /// birdan ochilsa, 3000 mahsulotli javob ikki marta yuklanmaydi.
  Future<void> load({bool force = false}) {
    if (!force && hasCatalog && !isStale) return Future.value();
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<void> _load() async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      // Uchalasi birga: kategoriya va brend ro'yxatlari ombori yo'q mijozda
      // ham ishlaydi (Q126), shuning uchun ular katalog bilan bir vaqtda
      // so'raladi va alohida kutilmaydi.
      final results = await Future.wait([
        _api.snapshot(),
        _api.categories(),
        _api.brands(),
      ]);
      _snapshot = results[0] as CatalogSnapshot;
      _categories = results[1] as List<CatalogCategory>;
      _brands = results[2] as List<CatalogBrand>;
      _loadedAt = _now();
    } on ApiException catch (e) {
      // Eski katalog saqlanadi: yangilash yiqilgani mijozni bo'sh ekranda
      // qoldirmasligi kerak. Ekran xatoni banner bilan ko'rsatadi va
      // keshdagisini chizaveradi.
      _error = e;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
