import '../core/parsing.dart';
import 'product.dart';

/// Savatning bitta qatori (§10).
///
/// Serverga faqat `{ productId, qty, uomId? }` ketadi (§11): narx, summa va
/// birlik nomi **yuborilmaydi** (`unitPrice` yuborilsa e'tiborsiz qoldiriladi,
/// §8.1). Shunday bo'lsa ham qator ko'rsatish uchun kerakli hamma narsani
/// o'zida saqlaydi — [name], [uomName], [unitPrice], [stock] mahsulot savatga
/// qo'shilgan paytdagi **snapshot**. Sabab: katalog `/all` dan bir butun
/// keladi va mahsulot keyin yo'qolishi (`404`, Q112) mumkin — savat qatori
/// shundan keyin ham o'z nomi bilan chizilishi, mijoz nimani o'chirayotganini
/// ko'rishi kerak.
///
/// Birlikni [base] belgilaydi, [factor] emas: paketda miqdor butun bo'lishi
/// shart, baza birligida 3 kasrgacha ruxsat (Q42) — [isWholeUnit] shu qoidani
/// olib yuradi. [factor] esa miqdorni baza birligiga o'girish uchun qoladi
/// ([baseQty], [amount]).
class CartLine {
  const CartLine({
    required this.productId,
    required this.name,
    required this.uomId,
    required this.uomName,
    required this.factor,
    required this.base,
    required this.qty,
    required this.unitPrice,
    this.currencyId,
    this.stock,
    this.imageUrl,
    this.promoRole,
    this.promoId,
  });

  /// `items[].productId` — serverga ketadigan yagona majburiy identifikator.
  final int productId;

  /// Mahsulot nomining snapshot'i: katalogdan mahsulot yo'qolsa ham qator
  /// o'qiladigan holda qoladi.
  final String name;

  /// `items[].uomId`. Baza birligi uchun ham aniq yuboriladi: `units[]` dagi
  /// har bir birlikning o'z `uomId` si bor va qator shu id bilan saqlanadi.
  final int uomId;

  /// Ko'rsatiladigan birlik nomi (`"кор"`), snapshot.
  final String uomName;

  /// Bitta paketdagi baza birliklar soni; miqdor hisobining asosi.
  final double factor;

  /// Bu birlik mahsulotning **baza birligimi** (`SalesUnit.base`,
  /// `ProductUnit.base`).
  ///
  /// Majburiy va default'siz: miqdor qoidasi shu bayroqqa tayanadi
  /// ([isWholeUnit]), [factor] ga esa tayanmaydi — ERP da `factor` i `1` ga
  /// teng paket birligi ham bo'ladi va uni "baza" deb o'ylash kasr miqdorni
  /// jimgina o'tkazib yuborib, checkout'da `409 ESHOP_QTY_NOT_WHOLE_UNIT`
  /// berardi. Mijoz bu xato bilan hech narsa qila olmaydi, shuning uchun
  /// bayroqni chaqiruvchi **har doim** beradi (unutilgani kompilyatsiya
  /// bo'lmaydi).
  final bool base;

  /// Miqdor **sotiladigan birlikda** (paket bo'lsa paketlarda), serverga ham
  /// aynan shu ketadi.
  final double qty;

  /// **Baza birligi** uchun narx — server aynan shuni yuboradi
  /// (`EshopProductOutDTO.unitPrice`, §3), paket narxini emas.
  final double unitPrice;

  /// Katalog valyutasi kodi; "у.е" o'rniga shu ko'rsatiladi (Q18).
  final String? currencyId;

  /// Qoldiq **baza birliklarida**, savatga qo'shilgan paytdagi snapshot
  /// (server qoldiqni so'rov paytida hisoblaydi, keshi yo'q — Q122).
  final double? stock;

  /// Aksiya qatori roli: `'GIFT'` — bepul qator, `null` — oddiy qator.
  final String? promoRole;

  /// Bepul qator qaysi aksiyaniki (`promoRole == 'GIFT'` bilan birga).
  final int? promoId;

  /// Aksiya sovg'asi: har doim **baza birligida** (sovg'a miqdori baza
  /// birligida beriladi), narxi ko'rsatish uchungina saqlanadi.
  ///
  /// `salesUnit` baza birligi bo'lsa shu birlikning `uomId`/nomi olinadi, aks
  /// holda `uomId: 0` va `baseUomName` — `0` buyurtma qatoriga yozilmaydi
  /// (baza birligi uchun `uomId` yuborilmaydi, [toOrderItem]).
  factory CartLine.gift({
    required Product product,
    required int promotionId,
    required double qty,
  }) {
    final sales = product.salesUnit;
    final useSales = sales != null && sales.base;
    return CartLine(
      productId: product.id,
      name: product.name,
      uomId: useSales ? sales.uomId : 0,
      uomName: useSales ? sales.name : (product.baseUomName ?? ''),
      factor: 1,
      base: true,
      qty: qty,
      unitPrice: product.unitPrice ?? 0,
      currencyId: product.currencyId,
      stock: product.stock,
      imageUrl: product.thumbnailUrl ?? product.imageUrl,
      promoRole: 'GIFT',
      promoId: promotionId,
    );
  }

  /// Bu qator aksiyaning bepul tovarimi.
  bool get isGift => promoRole == 'GIFT';

  /// Buyurtma / `evaluate` qatori: `productId`, `qty`, `uomId` (faqat baza
  /// birligi bo'lmaganda), `promoRole` va `promoId` (faqat sovg'ada). Narx
  /// yuborilmaydi (§8.1).
  Map<String, Object> toOrderItem() => <String, Object>{
        'productId': productId,
        'qty': qty,
        if (!base) 'uomId': uomId,
        if (isGift) ...{
          'promoRole': promoRole!,
          if (promoId != null) 'promoId': promoId!,
        },
      };

  /// Miqdorning baza birliklaridagi qiymati: qoldiq tekshiruvi shu bilan
  /// solishtiriladi (§10).
  double get baseQty => qty * factor;

  /// Qator summasi: `qty × factor × unitPrice` (§10).
  ///
  /// Bu **faqat ko'rsatish uchun**: yakuniy summalar buyurtma javobidan
  /// olinadi (§7), ilova narx ham, summa ham serverga **hech qachon
  /// yubormaydi** (§8.1, §21.5). Shuning uchun bu yerdagi yumaloqlash farqi
  /// buyurtmaga ta'sir qilmaydi.
  double get amount => isGift ? 0 : qty * factor * unitPrice;

  /// Miqdor snapshot'dagi qoldiqdan oshib ketdimi.
  ///
  /// Server qoldiqni **tekshirmaydi**: qoldiqdan ko'p buyurtmani ham qabul
  /// qiladi va bunga xato kodi yo'q, yetmasligini ofis hisob-faktura
  /// chiqarayotganda ko'radi (Q117). Shu sababli bu bayroq faqat
  /// **ogohlantirish** chizadi va savatga qo'shishni, checkout'ni hech qachon
  /// to'smaydi.
  ///
  /// [stock] `null` bo'lsa (server qoldiq bermagan) `false`: bilmagan narsa
  /// uchun ogohlantirmaymiz.
  bool get exceedsStock => stock != null && baseQty > stock!;

  /// Bu birlikda miqdor butun bo'lishi shartmi.
  ///
  /// Baza birligi bo'lmagan **har qanday** birlikda butun (Q42), aks holda
  /// server `409 ESHOP_QTY_NOT_WHOLE_UNIT` beradi. Baza birligida esa har
  /// qanday mahsulot uchun 3 kasrgacha musbat kasr qabul qilinadi: API da
  /// "o'lchanadigan mahsulot" flagi yo'q, shuning uchun birlikdan boshqa mezon
  /// ham yo'q.
  bool get isWholeUnit => !base;

  /// Savatda ko'rsatiladigan rasm — eski savat ekranida ham har qatorda
  /// mahsulot surati turardi. Qator saqlanadi, shuning uchun havola ham
  /// saqlanadi: savat ochilganda katalog yuklangan bo'lmasligi mumkin.
  ///
  /// Ixtiyoriy: eski saqlangan savatlarda bu maydon yo'q, va rasmsiz
  /// mahsulot ham bor.
  final String? imageUrl;

  CartLine copyWith({double? qty}) => CartLine(
        productId: productId,
        name: name,
        uomId: uomId,
        uomName: uomName,
        factor: factor,
        base: base,
        qty: qty ?? this.qty,
        unitPrice: unitPrice,
        currencyId: currencyId,
        stock: stock,
        imageUrl: imageUrl,
        promoRole: promoRole,
        promoId: promoId,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'uomId': uomId,
        'uomName': uomName,
        'factor': factor,
        'base': base,
        'qty': qty,
        'unitPrice': unitPrice,
        'currencyId': currencyId,
        'stock': stock,
        'imageUrl': imageUrl,
        // Faqat sovg'ada yoziladi: oddiy qator eski ko'rinishda qoladi.
        if (promoRole != null) 'promoRole': promoRole,
        if (promoId != null) 'promoId': promoId,
      };

  /// Saqlangan qatorni o'qiydi; o'qilmasa `null` — **exception tashlamaydi**.
  ///
  /// Qator ishlatib bo'ladigan holda bo'lishi kerak, shuning uchun
  /// `productId`, `uomId`, musbat `factor`, musbat `qty` va manfiy bo'lmagan
  /// `unitPrice` dan bittasi yo'q bo'lsa qator o'qilmaydi: id'siz qator
  /// serverga ketmaydi, `factor` siz miqdor baza birligiga o'girilmaydi,
  /// `qty <= 0` esa [CartStore] ning o'z qoidasini buzadi.
  ///
  /// [name] va [uomName] buzuq bo'lsa qator **tashlanmaydi**, bo'sh satrga
  /// tushadi: ular faqat ko'rsatish uchun, ularsiz ham qatorni o'chirish va
  /// buyurtma qilish mumkin.
  ///
  /// `base` yo'q bo'lsa (eski yozuv, buzuq qiymat) `false` deb o'qiladi —
  /// qat'iyroq tomoni: miqdor butun bo'lishi talab qiladi. `true` ga tushish
  /// aynan [base] yopgan teshikni qayta ochardi: eski yozuv "baza birligi"
  /// bo'lib qolib, paketga kasr miqdor kiritishga ruxsat berardi.
  ///
  /// Buzuq qatorni tashlab ketish — chaqiruvchining ishi ([CartStore.load]
  /// shunday qiladi): bitta buzuq yozuv butun savatni yo'q qilmasligi kerak.
  static CartLine? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final productId = parseIntField(raw['productId']);
    final uomId = parseIntField(raw['uomId']);
    final factor = parseMoney(raw['factor']);
    final qty = parseMoney(raw['qty']);
    final unitPrice = parseMoney(raw['unitPrice']);
    if (productId == null ||
        uomId == null ||
        factor == null ||
        factor <= 0 ||
        qty == null ||
        qty <= 0 ||
        unitPrice == null ||
        unitPrice < 0) {
      return null;
    }
    // Maydon ixtiyoriy (eski savatda yo'q). Faqat `GIFT` taniladi; promoId'siz
    // sovg'a qaysi aksiyaniki ekani noma'lum, serverga yuborib bo'lmaydi.
    final promoRole = raw['promoRole'] == 'GIFT' ? 'GIFT' : null;
    final promoId = parseIntField(raw['promoId']);
    if (promoRole != null && promoId == null) return null;
    return CartLine(
      productId: productId,
      name: parseNonBlank(raw['name']) ?? '',
      uomId: uomId,
      uomName: parseNonBlank(raw['uomName']) ?? '',
      factor: factor,
      base: parseFlag(raw['base']),
      qty: qty,
      unitPrice: unitPrice,
      currencyId: parseNonBlank(raw['currencyId']),
      stock: parseMoney(raw['stock']),
      // Maydon ixtiyoriy: bu qo'shilishidan oldin saqlangan savat ham
      // o'qilishi kerak, u yerda `imageUrl` umuman yo'q.
      imageUrl: parseNonBlank(raw['imageUrl']),
      promoRole: promoRole,
      promoId: promoRole == null ? null : promoId,
    );
  }
}
