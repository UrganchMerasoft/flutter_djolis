import 'package:flutter/foundation.dart';

import '../models/cashback.dart';

/// `GET /eshop/cashback/rate` ning xotiradagi nusxasi (§22.17 1-qism).
///
/// Backend qoidasi: kurs mahsulot sahifasi, savat va checkout ochilganda
/// so'raladi, bir necha daqiqalik qiymat ekranda bo'laverishi mumkin, lekin
/// **kundan kunga o'tmaydi** (kurs yarim tunda almashadi) va **checkout
/// ochilganda qayta so'raladi** — ofis kun davomida yangi kurs kiritishi
/// mumkin, buyurtma esa eng oxirgisini oladi.
///
/// Xato jim: kurs bo'lmasa ekran faqat foizni ko'rsatadi, bu ham to'g'ri
/// holat. Shu kungi eski qiymat xatodan keyin ham qoladi.
class CashbackRateStore extends ChangeNotifier {
  CashbackRateStore(
    this._load, {
    Future<String?> Function()? loadCampaignName,
    DateTime Function()? now,
    this.maxAge = const Duration(minutes: 3),
  })  : _loadCampaignName = loadCampaignName,
        _now = now ?? DateTime.now;

  final Future<CashbackRate> Function() _load;

  /// Bugungi eng katta kampaniyaning nomi (`GET /eshop/cashback/campaigns`
  /// birinchi qatori). Djolis'da savat va checkout juma ulushini «shundan
  /// NOM: …» deb yozadi; nom ofisniki, ilovada yozib qo'yilmaydi.
  final Future<String?> Function()? _loadCampaignName;
  String? _campaignName;
  final DateTime Function() _now;
  final Duration maxAge;

  CashbackRate? _value;
  DateTime? _fetchedAt;
  Future<void>? _inFlight;
  bool _disposed = false;

  /// Hali so'ralmagan yoki boshqa kunniki bo'lsa `null`.
  CashbackRate? get value {
    final at = _fetchedAt;
    if (at == null || !_sameDay(at, _now())) return null;
    return _value;
  }

  /// Bugungi kampaniya nomi; kampaniya yo'q, so'rov yiqilgan yoki boshqa
  /// kunniki bo'lsa `null` — ekran umumiy «bugungi bonus» yozuvini oladi.
  String? get campaignName {
    final at = _fetchedAt;
    if (at == null || !_sameDay(at, _now())) return null;
    return _campaignName;
  }

  bool get _fresh {
    final at = _fetchedAt;
    if (at == null) return false;
    final now = _now();
    return _sameDay(at, now) && now.difference(at) < maxAge;
  }

  /// [force] — checkout ochilganda: yangi qiymat majburan so'raladi.
  Future<void> refresh({bool force = false}) {
    if (!force && _fresh) return Future.value();
    return _inFlight ??= _fetch().whenComplete(() => _inFlight = null);
  }

  Future<void> _fetch() async {
    final name = _fetchCampaignName();
    try {
      final rate = await _load();
      _value = rate;
      _fetchedAt = _now();
    } catch (_) {
      // Jim: eski (shu kungi) qiymat qoladi, bo'lmasa faqat foiz.
    }
    _campaignName = await name;
    if (!_disposed) notifyListeners();
  }

  Future<String?> _fetchCampaignName() async {
    final load = _loadCampaignName;
    if (load == null) return null;
    try {
      final name = (await load())?.trim();
      return name == null || name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
