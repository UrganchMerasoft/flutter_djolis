import 'package:flutter/foundation.dart';

import '../models/company_info.dart';
import '../models/customer_profile.dart';

/// Mijoz «blok»dami (ofis yangi sotuvni to'xtatgan, 2026-12-03) — bitta
/// umumiy holat: asosiy ekran, savat va checkout shuni o'qiydi.
///
/// Manba — `GET /eshop/profile` dagi `salesHold`. U **faqat UI uchun
/// ishora**: ofis blokni istalgan payt qo'yadi yoki oladi, push kelmaydi.
/// Shuning uchun profil ilova ochilganda, fondan qaytganda va
/// `409 CUSTOMER_ON_SALES_HOLD` dan keyin qayta o'qiladi; haqiqat esa baribir
/// buyurtmadagi `409` — u profil `false` desa ham ushlanadi.
///
/// Banner uchun kompaniya telefoni (`GET /eshop/auth/company`) faqat blok
/// birinchi marta ko'ringanda so'raladi: blokda bo'lmagan mijoz uchun
/// ortiqcha so'rov ketmaydi.
///
/// Xatolar jim: o'qilmasa oldingi qiymat qoladi. Bu ekrandagi ogohlantirish,
/// u yiqilsa ilova odatdagidek ishlayveradi.
class SalesHoldStore extends ChangeNotifier {
  SalesHoldStore({
    required Future<CustomerProfile> Function() loadProfile,
    Future<CompanyInfo> Function()? loadCompany,
  })  : _loadProfile = loadProfile,
        _loadCompany = loadCompany;

  final Future<CustomerProfile> Function() _loadProfile;
  final Future<CompanyInfo> Function()? _loadCompany;

  bool _onHold = false;
  String? _companyPhone;
  bool _companyRequested = false;
  Future<void>? _inFlight;
  bool _disposed = false;

  /// `true` — yangi buyurtma berib bo'lmaydi, banner chiziladi.
  bool get onHold => _onHold;

  /// Banner uchun kompaniya telefoni; noma'lum bo'lsa `null` (banner
  /// telefonsiz chiziladi).
  String? get companyPhone => _companyPhone;

  /// Profilni qayta o'qiydi. Bir vaqtdagi chaqiruvlar bitta so'rovni baham
  /// ko'radi.
  Future<void> refresh() =>
      _inFlight ??= _refresh().whenComplete(() => _inFlight = null);

  /// Server buyurtmani `409 CUSTOMER_ON_SALES_HOLD` bilan rad etdi: blok
  /// **darhol** ko'rsatiladi (profil javobini kutmasdan), keyin profil qayta
  /// o'qiladi.
  Future<void> markOnHold() {
    _set(true);
    return refresh();
  }

  Future<void> _refresh() async {
    try {
      final profile = await _loadProfile();
      _set(profile.salesHold);
    } catch (_) {
      // Jim: oldingi qiymat qoladi.
    }
  }

  void _set(bool value) {
    if (_disposed) return;
    final changed = _onHold != value;
    _onHold = value;
    if (value) _ensureCompanyPhone();
    if (changed) notifyListeners();
  }

  Future<void> _ensureCompanyPhone() async {
    final load = _loadCompany;
    if (_companyRequested || load == null) return;
    _companyRequested = true;
    try {
      final company = await load();
      if (_disposed) return;
      final phone = company.phone ?? company.phone2;
      if (phone == null || phone.trim().isEmpty) return;
      _companyPhone = phone.trim();
      notifyListeners();
    } catch (_) {
      // Keyingi blokda yana urinib ko'riladi.
      _companyRequested = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
