import '../core/parsing.dart';
import 'debt_amount.dart';

/// `GET /eshop/profile` javobi (§7) — mijoz profili.
///
/// ## Tuzoq: [creditLimit] dashboard'da ishlatilmaydi
///
/// Bu javobdagi [creditLimit] va `GET /eshop/credit-limit` — **ikki xil
/// raqam** (§7, §10.2). Bu yerdagisi **xom limit, korrektirovkalarsiz**;
/// dashboard esa faqat `GET /eshop/credit-limit` (`CreditLimit` modeli)
/// ni ko'rsatadi, aks holda bitta ekranda ikki xil "kredit limiti" paydo
/// bo'ladi va korrektirovkali limit bilan ziddiyatga tushadi. Maydon shu
/// yerda **faqat shartnomani to'liq aks ettirish uchun** o'qiladi.
///
/// Ombor ([warehouseId], [warehouseName]) — eski `baseName` ning o'rni,
/// 2026-11-26 da qo'shilgan (N11). Deploydan oldingi server bermaydi.
///
/// Nullability: hujjat faqat shartnoma uchligini aniq `null` deb belgilaydi;
/// [phone], [address], [tin], [priceTypeId], [priceTypeName], [creditLimit]
/// uchun "hujjatda aniq emas" deb turibdi (ochiq bo'shliq), shuning uchun
/// hammasi nullable o'qiladi va bo'sh qatorlar ekranda yashiriladi.
///
/// Parse hech qachon exception tashlamaydi.
class CustomerProfile {
  const CustomerProfile({
    required this.id,
    required this.debts,
    this.name,
    this.phone,
    this.address,
    this.tin,
    this.priceTypeId,
    this.priceTypeName,
    this.creditLimit,
    this.contractNumber,
    this.contractDate,
    this.contractValidDate,
    this.warehouseId,
    this.warehouseName,
    this.salesHold = false,
  });

  /// Mijoz id'si — login javobidagi `customerId` bilan bir xil.
  final int id;

  /// `customerName`.
  final String? name;

  final String? phone;
  final String? address;

  /// INN. Umumiy yoki yo'q bo'lsa Payme/Click orqali hisobga to'lov
  /// ishlamaydi (§9.4, bu blokdan tashqarida).
  final String? tin;

  final int? priceTypeId;
  final String? priceTypeName;

  /// **Xom limit, korrektirovkalarsiz** — sinf izohidagi tuzoqqa qarang.
  /// Dashboard'da ko'rsatilmaydi.
  final double? creditLimit;

  /// `GET /eshop/debt` bilan **aynan bir xil shakl** (§7). Buzuq qatorlar
  /// tashlab ketilgan; bo'sh ro'yxat — qarz yo'q.
  final List<DebtAmount> debts;

  /// Shartnoma raqami. [hasContract] ga qarang.
  final String? contractNumber;

  /// `LocalDate` — Toshkent devor-soati freymida (`lib/core/parsing.dart`).
  final DateTime? contractDate;

  final DateTime? contractValidDate;

  /// Mijozga xizmat qiladigan ombor: tashrif marshrutining birinchi ombori,
  /// bo'lmasa kompaniyaning zahira e-shop ombori (N11). Ikkalasi ham bo'lmasa
  /// `null` (katalog shunda `409 ESHOP_NO_ROUTE_WAREHOUSE` beradi).
  final int? warehouseId;

  /// Ombor nomi; `null` bo'lsa profil kartasi chizilmaydi.
  final String? warehouseName;

  /// Ofis mijozni «blok»ga qo'yganmi (2026-12-03, V1027): `true` — yangi
  /// buyurtma qabul qilinmaydi (`409 CUSTOMER_ON_SALES_HOLD`), qolgan hamma
  /// narsa (to'lov, qarz, tarix) avvalgidek ishlaydi.
  ///
  /// Deploydan oldingi server maydonni bermaydi — u holda `false`. Bu faqat
  /// UI uchun ishora: haqiqat — buyurtmadagi `409`, u har doim ushlanadi.
  final bool salesHold;

  /// Shartnoma qatori ko'rsatiladimi.
  ///
  /// Uchala maydon **birga** tekshiriladi, chunki ular birga keladi va birga
  /// `null` bo'ladi: mijozda aktiv shartnoma bo'lmasa (server birinchi aktiv
  /// shartnomani oladi) uchalasi ham `null`, bo'lsa — uchalasi ham to'la
  /// (§7). Bittasiga qarab qaror qilish yarim qator chizib qo'yardi
  /// ("Shartnoma № null, 10.01.2026").
  bool get hasContract =>
      contractNumber != null && contractDate != null && contractValidDate != null;

  factory CustomerProfile.fromJson(Map<String, dynamic> json) => CustomerProfile(
        id: parseIntField(json['id']) ?? 0,
        name: parseNonBlank(json['name']),
        phone: parseNonBlank(json['phone']),
        address: parseNonBlank(json['address']),
        tin: parseNonBlank(json['tin']),
        priceTypeId: parseIntField(json['priceTypeId']),
        priceTypeName: parseNonBlank(json['priceTypeName']),
        creditLimit: parseMoney(json['creditLimit']),
        debts: DebtAmount.listFrom(json['debts']),
        contractNumber: parseNonBlank(json['contractNumber']),
        contractDate: parseServerDateTime(parseString(json['contractDate'])),
        contractValidDate:
            parseServerDateTime(parseString(json['contractValidDate'])),
        warehouseId: parseIntField(json['warehouseId']),
        warehouseName: parseNonBlank(json['warehouseName']),
        // Faqat aniq `true` blok hisoblanadi: yo'q, `null` yoki boshqa tur —
        // `false` (eski server, hujjat bo'yicha).
        salesHold: json['salesHold'] == true,
      );
}
