import '../core/parsing.dart';

/// `GET /eshop/auth/company` javobi.
///
/// **Har bir maydon `null` bo'lishi mumkin** — null qatorlar yashiriladi.
/// Noto'g'ri turdagi maydon ham `null` deb o'qiladi va exception tashlamaydi:
/// bu javob login'dan oldin o'qiladi, buzuq maydon ilovani ochilmay
/// qoldirmasligi kerak.
class CompanyInfo {
  const CompanyInfo({
    required this.name,
    required this.loginMethods,
    this.phone,
    this.phone2,
    this.telegram,
    this.instagram,
    this.email,
    this.website,
    this.address,
    this.workingHours,
    this.tin,
    this.bankName,
    this.bankAccount,
    this.bankMfo,
    this.logoUrl,
  });

  final String? name;
  final String? phone;
  final String? phone2;
  final String? telegram;
  final String? instagram;
  final String? email;
  final String? website;
  final String? address;
  final String? workingHours;
  final String? tin;
  final String? bankName;
  final String? bankAccount;
  final String? bankMfo;
  final String? logoUrl;

  /// `PASSWORD` va/yoki `SMS`. Bo'sh ro'yxat — e-shop o'chirilgan.
  ///
  /// Faqat server yuborgan **haqiqiy** bo'sh ro'yxat shu ma'noni beradi. Ro'yxat
  /// bo'sh emas-u, lekin undan bitta ham satr chiqmasa (`[1, 2, null]`), u buzuq
  /// deb hisoblanadi va yo'q/ro'yxat bo'lmagan qiymat kabi `['PASSWORD']` ga
  /// tushadi: server baribir hakam — parol haqiqatan yopiq bo'lsa login chaqiruvi
  /// `403` qaytaradi va ilova shuni ko'rsatadi; yopiq do'kon deb olsak, mijoz
  /// kirish yo'lisiz qoladi.
  final List<String> loginMethods;

  bool get hasPasswordLogin => loginMethods.contains('PASSWORD');
  bool get hasSmsLogin => loginMethods.contains('SMS');

  /// Server e-shopni o'chirgan (haqiqiy bo'sh ro'yxat): login ekrani hech
  /// qanday forma ko'rsatmaydi.
  bool get isShopOff => loginMethods.isEmpty;

  /// Login ekrani parol formasini ko'rsatadimi.
  ///
  /// Ro'yxat sodiq o'qiladi, shuning uchun `['EMAIL']` kabi tanilmagan usul
  /// `PASSWORD` ham, `SMS` ham emas — lekin do'kon yopiq ham emas. Bunda ham
  /// parol formasi ko'rsatiladi (ochiq tomonga yiqiladi): mijoz bo'sh ekranda
  /// qolmaydi, parol yopiq bo'lsa login chaqiruvi `403` qaytaradi. Qoida
  /// widgetda emas, shu yerda — sof va testlanadigan.
  bool get showsPasswordForm => !isShopOff && (hasPasswordLogin || !hasSmsLogin);

  /// Bank o'tkazmasi rekvizitlari to'liqmi.
  bool get hasBankDetails => (bankAccount ?? '').isNotEmpty;

  factory CompanyInfo.fromJson(Map<String, dynamic> json) {
    final raw = json['loginMethods'];
    final List<String> methods;
    if (raw is List) {
      final valid = raw.whereType<String>().toList();
      // Haqiqiy bo'sh ro'yxat saqlanadi (e-shop o'chirilgan); bo'sh emas, lekin
      // bitta ham yaroqli satr bermaydigan ro'yxat — buzuq javob, `loginMethods`
      // izohiga qarang.
      methods = raw.isNotEmpty && valid.isEmpty ? const <String>['PASSWORD'] : valid;
    } else {
      // Eski server `loginMethods` yubormaydi — parol bilan kirish deb olinadi.
      methods = const <String>['PASSWORD'];
    }

    return CompanyInfo(
      name: parseNonBlank(json['name']),
      phone: parseNonBlank(json['phone']),
      phone2: parseNonBlank(json['phone2']),
      telegram: parseNonBlank(json['telegram']),
      instagram: parseNonBlank(json['instagram']),
      email: parseNonBlank(json['email']),
      website: parseNonBlank(json['website']),
      address: parseNonBlank(json['address']),
      workingHours: parseNonBlank(json['workingHours']),
      tin: parseNonBlank(json['tin']),
      bankName: parseNonBlank(json['bankName']),
      bankAccount: parseNonBlank(json['bankAccount']),
      bankMfo: parseNonBlank(json['bankMfo']),
      logoUrl: parseNonBlank(json['logoUrl']),
      loginMethods: methods,
    );
  }
}
