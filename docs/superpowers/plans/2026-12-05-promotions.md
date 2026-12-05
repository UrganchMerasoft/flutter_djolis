# Aksiyalar («Акции») — implementatsiya rejasi

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** mijoz ilovasida aksiyalar: ro'yxat, kartochka (3 qadam), savatdagi «Акции» paneli (`evaluate`), sovg'a
qatorlari, aksiyadan buyurtma va buyurtmalarda bepul qatorlar. Ilova eski (deploy qilinmagan) serverda ham avvalgidek
ishlaydi.

**Architecture:** Savat bitta qoladi (`CartStore`), unga `promotionId` va qatorlarga `promoRole`/`promoId` qo'shiladi.
Serverning `evaluate` javobini savatga qo'llash — sof funksiya (`applyPromotionResult`), uni debounce, eskirgan
javobni tashlash va sikl himoyasi bilan `PromotionCartController` chaqiradi. Aksiyalar ro'yxati va kartochkasi
`PromotionsStore` da sessiya davomida keshlanadi. Hisob-kitob hamma joyda serverniki: ilova faqat ko'rsatadi.

**Tech Stack:** Flutter 3.35.7 (fvm) · `provider` · `http` · `shared_preferences` · `flutter_test`, `fake_async`

**Spec:** `docs/superpowers/specs/2026-12-05-promotions-backend.md` (keyin «spec») va
`docs/superpowers/specs/2026-12-05-promotions-backend-answers.md` (keyin «javoblar»). Ikkisi zid kelsa —
**javoblar** to'g'ri (spec'dagi `gifts[]` va `value` misollari xato bo'lgan). Savollar va qisqa javoblar:
`BACKEND_PROMOTIONS_REQUEST.md`.

## Global Constraints

- Server javobi g'olib: chegirma, bepul miqdor, summa telefonda **hisoblanmaydi**; `summary`, `giftText`,
  `setText`, `text` kelganicha ko'rsatiladi (spec §9.1).
- Ko'rsatiladigan summa: `evaluate.totalAmount` («К оплате»), `discountAmount > 0` bo'lsa «Скидка по акции»;
  `evaluate` yiqilsa — yalpi summa `≈` bilan (javoblar §1, §9).
- `CASHBACK` hamyoni `evaluate.totalAmount` bilan solishtiriladi; `evaluate` natijasi bo'lmasa o'z tekshiruvimiz
  **o'tkazib yuboriladi** (javoblar §1, §9).
- Sovg'a qatori: **baza birligi**, `promoRole: "GIFT"`, `promoId` — har doim birga (spec §2, §9.2).
- `promotionId` faqat «Заказать по акции» bilan boshlangan savatda yuboriladi; bitta savat — bitta `promotionId`
  (spec §9.5).
- Savat kaliti: `productId + uomId + promoRole + promoId` (javoblar §3).
- `promotionAdjustments[].kind` / `reason` noma'lum bo'lsa — `text` ko'rsatiladi, hech qachon yiqilmaydi.
  Ma'lum kind'lar: `GIFT_TRIMMED`, `GIFT_REMOVED`, `GIFT_ADDED` (javoblar §5).
- `notApplied` dan faqat `CUSTOMER_LIMIT_REACHED` / `BUDGET_EXHAUSTED` sokin qator bo'lib chiqadi;
  `NOT_COMBINABLE` hech qachon muammo sifatida ko'rsatilmaydi (spec §7).
- `files[].url` hech qachon saqlanmaydi va keshlanmaydi (spec §1, §6); `evaluate` keshlanmaydi.
- Rasm havolalari server-relative: `ApiConfig.baseUrl` prefiksi (cart/product sahifalaridagi kabi).
- Ekranda `USD` yo'q: strukturali `currencyId` `currencyLabel()` orqali; server matnlari USD kodisiz keladi
  (javoblar §13).
- Bepul qator ko'rinishi: «Бесплатно» **qalin, magenta** — `Color(0xFFC2185B)`, 🎁 belgisi bilan, narx va summa
  **yo'q** (spec §2, §10.4).
- Eski server: `GET /eshop/promotions` → `404` (body kodsiz) ⇒ «Акции» yashiriladi; `evaluate` → `404` ⇒ panel
  yashiriladi, savat avvalgidek. Buyurtma javobida yangi maydonlar yo'q ⇒ aksiya yo'q.
- Yangi tarjima kalitlari to'rt faylga birdan: `lang/uz.json`, `lang/ru.json`, `lang/en.json`, `lang/ar.json`.
- Kirish nuqtasi legacy joyida: profil sahifasidagi `my_discounts` qatori, `Icons.card_giftcard`
  (`legacy-v1.0.40:lib/screens/home/profile_page/profile_page.dart:558-575`). Ro'yxat ko'rinishi legacy
  `my_promo_page.dart` uslubida (oq, kulrang chegarali kartalar; bo'sh holat — kulrang `no_promo` matni).

## Review Focus

1. **Eskirgan `evaluate` javobi** — mijoz tez-tez bosadi, ikki javob kechikib keladi: `qtyDue` «ustiga» qo'shiladi,
   shuning uchun eski javob qo'llansa sovg'a ikki marta qo'shiladi. Kutilgan: faqat joriy `revision` ga mos javob
   qo'llanadi (Task 7 testi).
2. **Avto-qo'shish sikli** — server har safar `productId` + `qtyDue > 0` qaytaradi, lekin qo'shilgan qator keyingi
   javobda yana kesiladi: cheksiz `evaluate`. Kutilgan: ketma-ket 3 ta avto-o'zgarishdan keyin to'xtash (Task 7).
3. **Eski serverda savat** — `evaluate` `404`: panel yo'q, `≈` yo'q, summa avvalgidek, checkout keshbek tekshiruvi
   avvalgidek (Task 7, 9, 12).
4. **Bir mahsulot ham pullik, ham sovg'a** — katalogda pullik miqdorni o'zgartirish sovg'a qatorini ustidan
   yozmasligi kerak (Task 4).
5. **Checkout'da aksiya tugadi** (`409 ESHOP_PROMOTION_ENDED`) — `promotionId` va uning sovg'a qatorlari olib
   tashlanadi, pullik qatorlar qoladi, keyingi yuborish **yangi** `clientRequestId` oladi (Task 12).

---

## Fayl tuzilishi

| Fayl | Mas'uliyat |
|---|---|
| `lib/models/promotion.dart` (yangi) | Ro'yxat va kartochka modellari (spec §5, §6) |
| `lib/models/promotion_evaluation.dart` (yangi) | `evaluate` javobi + `PromotionAdjustment` (buyurtma ham ishlatadi) |
| `lib/models/eshop_order.dart` | Buyurtma va qatorga aksiya maydonlari |
| `lib/models/cart_line.dart` | `promoRole`, `promoId`, `toOrderItem()`, `CartLine.gift` |
| `lib/core/cart_store.dart` | Yangi kalit, `promotionId`, `revision`, `replaceLines`, `dropPromotion`, barmoq izi |
| `lib/core/api_exception.dart` | `isEndpointMissing`, `isPromotionNotAvailable`, `isPromotionGone` |
| `lib/api/promotions_api.dart` (yangi) | `list`, `detail`, `evaluate` |
| `lib/api/orders_api.dart` | Tanaga `promotionId`, qatorga `promoRole`/`promoId` |
| `lib/core/promotion_cart_sync.dart` (yangi) | Sof funksiya: `evaluate` javobini savat qatorlariga qo'llash |
| `lib/core/promotions_store.dart` (yangi) | Ro'yxat/kartochka keshi, mavjudlik, sovg'a mahsulotini topish |
| `lib/core/promotion_cart_controller.dart` (yangi) | Debounce, eskirgan javob, sikl himoyasi, holat |
| `lib/screens/eshop/eshop_free_label.dart` (yangi) | «Бесплатно 🎁» yorlig'i |
| `lib/screens/eshop/eshop_promotion_panel.dart` (yangi) | Savat/«Итог» dagi «Акции» paneli |
| `lib/screens/eshop/eshop_gift_picker.dart` (yangi) | «Выбрать подарок» bottom sheet |
| `lib/screens/eshop/eshop_product_card.dart` (yangi) | Katalogdagi `_ProductCard` shu yerga ko'chadi (`EshopProductCard`) |
| `lib/screens/eshop/eshop_promotions_page.dart` (yangi) | Ro'yxat |
| `lib/screens/eshop/eshop_promotion_page.dart` (yangi) | Kartochka: «Акция» → «Товары» → «Итог» |
| `eshop_cart_page.dart`, `eshop_checkout_page.dart`, `eshop_orders_page.dart`, `eshop_profile_page.dart`, `eshop_shell.dart`, `eshop_catalog_page.dart` | Integratsiya |

Testlar mavjud joylashuvda: `test/models/`, `test/api/`, `test/core/`, `test/screens/`. Har bir test buyrug'i:
`fvm flutter test <fayl>`. Har bir task oxirida: `fvm flutter analyze` — yangi ogohlantirishsiz.

---

### Task 1: Aksiya modellari (ro'yxat va kartochka)

**Files:**
- Create: `lib/models/promotion.dart`
- Test: `test/models/promotion_test.dart`

**Interfaces:**
- Consumes: `Product.fromJson` (`lib/models/product.dart`), `parseIntField`, `parseMoney`, `parseNonBlank`,
  `parseFlag` (`lib/core/parsing.dart`).
- Produces:
  - `class PromotionItem { int id; String code; String name; String summary; String rewardKind; String? giftText;
    DateTime dateFrom; DateTime dateTo; int? daysOfWeekMask; bool standalone; String? imageUrl;
    String? imageThumbnailUrl; String? imageMediumUrl; int? limitPerCustomer; String? limitPeriod; int? timesUsed;
    int? timesLeft; bool get usedUp; static PromotionItem? tryParse(Object? raw) }`
  - `List<int> promotionWeekdays(int? mask)` — `DateTime.monday..DateTime.sunday` qiymatlari.
  - `class PromotionCondition { int index; String measure; double min; String setText; }`
  - `class PromotionProduct { List<int> conditionIndexes; bool giftAllowed; Product product; bool get giftOnly; }`
  - `class PromotionFile { int id; String name; String? mimeType; int? size; String kind; String url; }`
  - `class PromotionDetail { PromotionItem promotion; String? description; String? currencyId;
    List<PromotionCondition> conditions; bool repeat; int? maxTimesPerDocument; double? giftQty;
    String? giftChoice; List<int> giftProductIds; double? budgetGiftLeft; double? budgetAmountLeft;
    List<PromotionProduct> products; bool productsTruncated; List<PromotionFile> files;
    factory PromotionDetail.fromJson(Map<String, dynamic>) }`

- [ ] **Step 1: Failing testlar** — spec §5 va §6 dagi JSON misollari (`product` ichida `id`, `name`, `unitPrice`
  bilan) fixture sifatida.

```dart
test('ro\'yxat elementi spec §5 misolidan', () {
  final p = PromotionItem.tryParse(jsonDecode(_item))!;
  expect(p.id, 31);
  expect(p.rewardKind, 'GIFT');
  expect(p.dateTo, DateTime(2026, 12, 31));
  expect(p.timesLeft, 1);
  expect(p.usedUp, isFalse);
});
test('timesLeft 0 — usedUp, null — cheklovsiz', ...);      // usedUp true / false
test('id yoki name yo\'q element — null', ...);            // tryParse → null
test('noma\'lum rewardKind saqlanadi', ...);                // 'BUNDLE' → p.rewardKind == 'BUNDLE'
test('mask 16 — faqat juma, null — hamma kun', () {
  expect(promotionWeekdays(16), [DateTime.friday]);
  expect(promotionWeekdays(null), hasLength(7));
});
test('kartochka spec §6 misolidan', () {
  final d = PromotionDetail.fromJson(jsonDecode(_detail));
  expect(d.conditions.single.min, 10);
  expect(d.giftProductIds, [1001, 1002]);
  expect(d.products.single.product.id, 1001);
  expect(d.products.single.giftOnly, isFalse);
  expect(d.files.single.url, startsWith('https://'));
});
test('buzuq products elementi tashlanadi, qolgani o\'qiladi', ...);
```

- [ ] **Step 2: Ishga tushirish** — `fvm flutter test test/models/promotion_test.dart` → FAIL (fayl yo'q).
- [ ] **Step 3: Modellarni yozish.** Ro'yxatlar `null` kelsa `[]`; buzuq element tashlanadi (mavjud
  `EshopOrderItem.tryParse` qoidasi). Sana `yyyy-MM-dd` → `DateTime(y, m, d)` (vaqtsiz). Bit 0 = dushanba.
- [ ] **Step 4: Testlar o'tadi.**
- [ ] **Step 5: Commit** — `git commit -m "Aksiya modellari: ro'yxat va kartochka"`

---

### Task 2: `evaluate` javobi va buyurtmadagi aksiya maydonlari

**Files:**
- Create: `lib/models/promotion_evaluation.dart`
- Modify: `lib/models/eshop_order.dart`
- Test: `test/models/promotion_evaluation_test.dart`, `test/models/checkout_models_test.dart` (buyurtma qismi)

**Interfaces:**
- Produces:
  - `class PromotionAdjustment { int key; int productId; String kind; int? promoId; double before; double after;
    String? reason; String text; static PromotionAdjustment? tryParse(Object?) }`
  - `class AppliedPromotion { int promotionId; String? name; String? rewardKind; int times; double giftEntitled;
    double giftGiven; double giftUnclaimed; double? discountPercent; double value; String? currencyId;
    List<int> lineKeys; String text; }` — JSON shakli `{ "applied": {...}, "text": "..." }`.
  - `class NotAppliedPromotion { int promotionId; String? name; String reason; int? blockedByPromotionId; }`
  - `class PromotionHint { int promotionId; String kind; String text; }`
  - `class PromotionLineResult { int key; String? promoRole; int? promoId; double? qty; }`
  - `class GiftDue { int promotionId; String? giftChoice; double qtyDue; int? productId;
    List<int>? allowedProductIds; List<int> boughtProductIds; bool get needsChoice; }`
    (`needsChoice` = `productId == null && qtyDue > 0`)
  - `class PromotionEvaluation { List<AppliedPromotion> applied; List<NotAppliedPromotion> notApplied;
    List<PromotionHint> hints; List<PromotionLineResult> lines; List<PromotionAdjustment> adjustments;
    List<GiftDue> gifts; double? subtotalAmount; double? discountAmount; double? totalAmount; String? currencyId;
    double get benefit; List<NotAppliedPromotion> get quietNotApplied; bool get needsGiftChoice;
    factory PromotionEvaluation.fromJson(Map<String, dynamic>) }`
  - `EshopOrder` ga: `int? promotionId`, `List<OrderPromotion> promotions` (default `[]`),
    `List<PromotionAdjustment> promotionAdjustments` (default `[]`).
  - `class OrderPromotion { int promotionId; String? code; String? name; int times; double giftEntitled;
    double giftQty; double value; String? currencyId; }`
  - `EshopOrderItem` ga: `String? promoRole`, `int? promoId`, `bool free` (yo'q/null → `false`),
    `double? discountAmount`, `double? amountTotal`, `double? get payable` (= `amountTotal ?? amount`).

- [ ] **Step 1: Failing testlar.** Fixture — spec §7 misoli **javoblar bo'yicha tuzatilgan**: `value: 10.50`,
  `gifts[0].productId: 1002`, plus `subtotalAmount: 252.00`, `discountAmount: 0.00`, `totalAmount: 252.00`,
  `currencyId: "UZS"`.

```dart
test('evaluate javobi o\'qiladi', () {
  final e = PromotionEvaluation.fromJson(jsonDecode(_eval));
  expect(e.applied.single.giftUnclaimed, 1);
  expect(e.applied.single.text, contains('bepul'));
  expect(e.lines.single.key, 2);
  expect(e.gifts.single.productId, 1002);
  expect(e.gifts.single.needsChoice, isFalse);
  expect(e.totalAmount, 252.00);
});
test('benefit faqat javob valyutasidagi value larni qo\'shadi', ...);  // UZS 10.5 + USD 3 → 10.5
test('quietNotApplied: NOT_COMBINABLE va NOT_SELECTED tushib qoladi', ...);
test('summalar yo\'q (eski deploy) — null, xato emas', ...);
test('noma\'lum adjustment kind saqlanadi', ...);                  // 'GIFT_SWAPPED' → kind saqlanadi
test('buyurtma: eski JSON — promotions bo\'sh, free false, payable == amount', ...); // mavjud _created fixture
test('buyurtma: spec §2 javobi', () {
  final o = EshopOrder.fromJson(jsonDecode(_orderWithPromo));
  expect(o.promotionId, 31);
  expect(o.promotions.single.giftQty, 1);
  expect(o.promotionAdjustments.single.reason, 'CUSTOMER_LIMIT_REACHED');
  expect(o.items[1].free, isTrue);
  expect(o.items[1].payable, 0);
});
```

- [ ] **Step 2: FAIL ekanini ko'rish.**
- [ ] **Step 3: Yozish.** `PromotionAdjustment.text` bo'sh kelsa element tashlanmaydi — `text: ''` (UI uni
  ko'rsatmaydi). `before`/`after` yo'q → `0`.
- [ ] **Step 4: PASS.** Mavjud `test/models/checkout_models_test.dart` va `test/screens/eshop_orders_page_test.dart`
  ham o'tadi.
- [ ] **Step 5: Commit** — `"evaluate modeli va buyurtmadagi aksiya maydonlari"`

---

### Task 3: API qatlami

**Files:**
- Create: `lib/api/promotions_api.dart`
- Modify: `lib/core/api_exception.dart`, `lib/api/orders_api.dart:55`, `lib/api/orders_api.dart:128-160`,
  `lib/models/cart_line.dart` (faqat `promoRole`, `promoId`, `isGift`, `toOrderItem` — Task 4 qolganini qiladi)
- Test: `test/api/promotions_api_test.dart`, `test/api/orders_api_test.dart`, `test/core/api_exception_test.dart`

**Interfaces:**
- Consumes: `ApiClient.getList`, `getObject`, `postObject`; `PromotionItem`, `PromotionDetail`,
  `PromotionEvaluation` (Task 1, 2).
- Produces:
  - `ApiException`: `bool get isEndpointMissing` (`status == 404 && errorCode == null && businessRule == null`),
    `bool get isPromotionNotAvailable` (`errorCode == 'ESHOP_PROMOTION_NOT_AVAILABLE'`),
    `bool get isPromotionGone` (`businessRule` ∈ `ESHOP_PROMOTION_ENDED`, `ESHOP_PROMOTION_NOT_FOR_CUSTOMER`).
  - `CartLine`: `final String? promoRole; final int? promoId; bool get isGift;
    Map<String, Object> toOrderItem()` — `productId`, `qty`, `uomId` faqat `!base` bo'lsa, `promoRole`/`promoId`
    faqat sovg'ada. Checkout'dagi qo'lda yig'ilgan map (`eshop_checkout_page.dart:604-611`) shu bilan almashadi.
  - `class PromotionsApi { PromotionsApi(ApiClient); Future<List<PromotionItem>?> list();
    Future<PromotionDetail> detail(int id); Future<PromotionEvaluation> evaluate({int? promotionId,
    required List<CartLine> lines}); }` — `list()` `isEndpointMissing` da `null` qaytaradi; `evaluate` da `key` =
    qator indeksi (0 dan).
  - `OrdersApi.create(..., int? promotionId)`; `_itemFields = ['productId', 'qty', 'uomId', 'promoRole', 'promoId']`.

- [ ] **Step 1: Failing testlar.**

```dart
test('list: GET /eshop/promotions, ro\'yxat', ...);              // path, method, items.single.id == 31
test('list: 404 kodsiz (deploydan oldin) — null', ...);
test('list: 403 CUSTOMER_BLOCKED — ApiException otiladi', ...);
test('detail: 404 ESHOP_PROMOTION_NOT_AVAILABLE — isPromotionNotAvailable', ...);
test('evaluate: tana', () async {
  // lines: pullik korobka (base:false, uomId 902) + sovg'a (base:true, uomId 0, GIFT, 31)
  expect(body['promotionId'], 31);
  expect(body['items'], [
    {'key': 0, 'productId': 1001, 'qty': 2, 'uomId': 902},
    {'key': 1, 'productId': 1002, 'qty': 1, 'promoRole': 'GIFT', 'promoId': 31},
  ]);
});
test('evaluate: promotionId null — tanada kalit yo\'q', ...);
test('evaluate: 409 ESHOP_PROMOTION_ENDED — isPromotionGone', ...);
test('create: promotionId va sovg\'a maydonlari tanaga tushadi', ...);
test('create: unitPrice hali ham tushib qoladi', ...);            // mavjud test o'zgarishsiz o'tishi
```

- [ ] **Step 2: FAIL.**
- [ ] **Step 3: Yozish.** `PromotionsApi` — `CatalogApi` uslubida yupqa qobiq; til `ApiClient` ning
  `Accept-Language` sidan (alohida `?lang=` yo'q).
- [ ] **Step 4: PASS** (`test/api/`, `test/core/api_exception_test.dart`).
- [ ] **Step 5: Commit** — `"PromotionsApi; buyurtma tanasiga promotionId va sovg'a qatori"`

---

### Task 4: Savat: yangi kalit, `promotionId`, `revision`

**Files:**
- Modify: `lib/models/cart_line.dart`, `lib/core/cart_store.dart`, `lib/screens/eshop/eshop_checkout_page.dart:471`
- Test: `test/models/cart_line_test.dart`, `test/core/cart_store_test.dart`

**Interfaces:**
- Consumes: `CartLine.promoRole/promoId/isGift` (Task 3), `Product` (`salesUnit`, `baseUomName`, `unitPrice`).
- Produces:
  - `CartLine.gift({required Product product, required int promotionId, required double qty})` — baza birligi:
    `salesUnit` baza bo'lsa uning `uomId`/`name`, aks holda `uomId: 0`, `uomName: baseUomName ?? ''`; `factor 1`,
    `base true`, `unitPrice: product.unitPrice ?? 0`, `promoRole: 'GIFT'`.
  - `CartLine.amount` — sovg'ada `0`. `copyWith({double? qty})` rolni saqlaydi. `toJson`/`fromJson` rolni saqlaydi;
    `promoRole: 'GIFT'` bo'lib `promoId` yo'q qator — `null` (tashlanadi).
  - `CartStore`:
    - `CartLine? lineFor(int productId, int uomId, {String? promoRole, int? promoId})`
    - `Future<void> remove(int productId, int uomId, {String? promoRole, int? promoId})`
    - `addOrUpdate` — to'rt maydonli kalit bo'yicha
    - `int get revision` — har bir o'zgarishda +1 (yuklash ham)
    - `int? get promotionId`; `Future<void> setPromotion(int? id, {bool clearLines = false})` — kalit
      `eshop_cart_promotion`
    - `Future<void> replaceLines(List<CartLine> lines)` — bitta saqlash, bitta `notifyListeners`
    - `Future<void> dropPromotion(int promotionId)` — `promotionId` teng bo'lsa olib tashlaydi va
      `promoId == promotionId` sovg'a qatorlarini o'chiradi, pullik qatorlar qoladi
    - `clear()` `promotionId` ni ham tozalaydi
    - `fingerprintOf(..., int? promotionId)` — qatorda `promoRole`, `promoId` ham
  - `CartStore.total` — sovg'a qatorlarisiz yalpi summa (`amount` 0 bo'lgani uchun o'zi).

- [ ] **Step 1: Failing testlar.**

```dart
test('pullik va sovg\'a — bir mahsulot, bir birlik — ikki qator', () async {
  await store.addOrUpdate(paid(1001, uom: 0, qty: 10));
  await store.addOrUpdate(gift(1001, promo: 31, qty: 1));
  await store.addOrUpdate(paid(1001, uom: 0, qty: 12));   // katalogdan o'zgartirish
  expect(store.lines, hasLength(2));
  expect(store.lineFor(1001, 0, promoRole: 'GIFT', promoId: 31)!.qty, 1);
});
test('total sovg\'ani qo\'shmaydi', ...);
test('promotionId saqlanadi va qayta yuklanadi', ...);
test('dropPromotion: sovg\'alar ketadi, pullik qoladi, promotionId null', ...);
test('replaceLines — bitta notify, revision +1', ...);
test('eski saqlangan savat (promoRole yo\'q) — oddiy qatorlar', ...);
test('GIFT, promoId yo\'q — qator tashlanadi', ...);           // CartLine.fromJson → null
test('fingerprint: promotionId yoki rol o\'zgarsa boshqa', ...);
test('CartLine.gift: salesUnit baza emas — uomId 0, factor 1, narxsiz — 0', ...);
```

- [ ] **Step 2: FAIL.**
- [ ] **Step 3: Yozish.** `eshop_checkout_page.dart:471` dagi `remove` chaqiruvi qatorning `promoRole`/`promoId`
  sini uzatadi.
- [ ] **Step 4: PASS** — `test/core/cart_store_test.dart`, `test/models/cart_line_test.dart`,
  `test/screens/eshop_cart_page_test.dart`, `test/screens/eshop_checkout_page_test.dart`.
- [ ] **Step 5: Commit** — `"Savat: sovg'a qatorlari, promotionId, revision"`

---

### Task 5: `evaluate` javobini savatga qo'llash (sof funksiya)

**Files:**
- Create: `lib/core/promotion_cart_sync.dart`
- Test: `test/core/promotion_cart_sync_test.dart`

**Interfaces:**
- Consumes: `CartLine`, `CartLine.gift`, `PromotionEvaluation`, `GiftDue`, `PromotionLineResult` (Task 2–4).
- Produces:
  - `typedef GiftProductLookup = Product? Function(int promotionId, int productId);`
  - `List<CartLine>? applyPromotionResult({required List<CartLine> sent, required List<CartLine> current,
    required PromotionEvaluation result, required GiftProductLookup product})` — o'zgarish bo'lmasa `null`.
  - `List<CartLine> swapGift({required List<CartLine> lines, required int promotionId, required Product product,
    required double qty})` — shu aksiyaning **hamma** sovg'a qatorini bitta yangi qatorga almashtiradi.

Algoritm (javoblar §2, spec §7):
1. `sent` (so'rovga ketgan qatorlar, `key` = indeks) `current` dan farq qilsa — `null` (chaqiruvchi eskirgan
   javobni bu yergacha olib kelmasligi kerak, bu ikkinchi himoya).
2. Har bir `lines[]` qatori: `sent[key]` sovg'a bo'lsa va `qty != null` — `qty` ga tenglashtiriladi, `0` — o'chadi.
3. Har bir `gifts[]` qatori, `productId != null && qtyDue > 0`: shu `productId` + `promotionId` sovg'a qatori bo'lsa
   unga `qtyDue` **qo'shiladi**, bo'lmasa `CartLine.gift(product(...), qty: qtyDue)` qo'shiladi; `product(...)`
   `null` qaytarsa — o'tkazib yuboriladi.
4. `needsChoice` qatorlariga tegilmaydi.

- [ ] **Step 1: Failing testlar.**

```dart
test('javoblar §2 misoli: Krem B ga 1 qo\'shiladi, Krem A qo\'shilmaydi', ...);
test('lines[].qty 0 — sovg\'a qatori o\'chadi', ...);
test('lines[].qty 1 (2 dan) — qisqaradi', ...);
test('qtyDue — mavjud qatorga qo\'shiladi, yangi qator ochilmaydi', ...);
test('sovg\'a qatori yo\'q — CartLine.gift bilan yaratiladi, baza birligida', ...);
test('needsChoice — hech narsa o\'zgarmaydi, null', ...);
test('sent current dan farq qiladi — null', ...);
test('product topilmadi — o\'sha sovg\'a o\'tkazib yuboriladi', ...);
test('swapGift: A va B sovg\'alari o\'rniga bitta C', ...);
```

- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"evaluate natijasini savatga qo'llash"`

---

### Task 6: `PromotionsStore`

**Files:**
- Create: `lib/core/promotions_store.dart`
- Test: `test/core/promotions_store_test.dart`

**Interfaces:**
- Consumes: `PromotionsApi` (Task 3).
- Produces:
  - `enum PromotionsAvailability { unknown, available, unsupported }`
  - `class PromotionsStore extends ChangeNotifier { PromotionsStore(PromotionsApi api);
    PromotionsAvailability get availability; List<PromotionItem> get items; ApiException? get error;
    Future<void> load({bool force = false}); Future<PromotionDetail> detail(int id);
    Product? giftProduct(int promotionId, int productId); void forget(int promotionId); }`
  - `load` — `list()` `null` ⇒ `unsupported`; tarmoq/5xx xatosida `availability` o'zgarmaydi, `error` to'ladi.
  - `detail` — muvaffaqiyatli javobning `products` qismi keshlanadi (`giftProduct` uchun), **`files` keshlanmaydi**:
    `detail()` har safar serverga boradi.
  - `forget` — `isPromotionNotAvailable` / `isPromotionGone` dan keyin chaqiriladi: kesh tozalanadi va `load(force)`.

- [ ] **Step 1: Failing testlar:** `'404 kodsiz — unsupported'`, `'ro\'yxat — available, items'`,
  `'ikkinchi load serverga bormaydi, force boradi'`, `'detail har safar so\'raydi (signed url)'`,
  `'giftProduct detail\'dan keyin topiladi, oldin null'`, `'tarmoq xatosi — availability o\'zgarmaydi'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"PromotionsStore: ro'yxat keshi va mavjudlik"`

---

### Task 7: `PromotionCartController`

**Files:**
- Create: `lib/core/promotion_cart_controller.dart`
- Test: `test/core/promotion_cart_controller_test.dart` (`fake_async`)

**Interfaces:**
- Consumes: `CartStore` (`revision`, `lines`, `promotionId`, `replaceLines`, `dropPromotion`), `PromotionsApi.evaluate`,
  `PromotionsStore.giftProduct` / `forget`, `applyPromotionResult`.
- Produces:
  - `enum PromotionCartStatus { idle, loading, ready, failed, unsupported, rejected }`
  - `class PromotionCartController extends ChangeNotifier {
    PromotionCartController({required CartStore cart, required PromotionsApi api, required PromotionsStore promotions,
    Duration debounce = const Duration(milliseconds: 500)});
    PromotionCartStatus get status; PromotionEvaluation? get result; int? get resultRevision;
    ApiException? get rejection; String? get notice; bool get isFresh;
    void activate(); void deactivate(); Future<void> refreshNow(); void clearNotice(); }`
  - `isFresh` = `status == ready && resultRevision == cart.revision`.
  - `notice` — bir martalik matn (`ESHOP_PROMOTION_ENDED` xabari), UI ko'rsatgach `clearNotice()`.

Qoidalar:
- `activate()` hisoblagichli (savat tab, «Итог», checkout); faol bo'lsa savat o'zgarishi → debounce → `evaluate`;
  `activate()` ning o'zi darhol chaqiradi. Savat bo'sh — `idle`, so'rov yo'q.
- Javob kelganda `cart.revision` so'rov paytidagidan farq qilsa — **tashlanadi** (yangi so'rov allaqachon navbatda).
- `applyPromotionResult` o'zgarish qaytarsa — `replaceLines`; ketma-ket avto-o'zgarishlar soni 3 ga yetsa
  `replaceLines` qilinmaydi va `debugPrint` bilan log (sikl himoyasi). Foydalanuvchi o'zgarishi hisobni nollaydi.
- `isEndpointMissing` ⇒ `unsupported` (sessiya davomida qayta so'ralmaydi).
- `isPromotionGone` ⇒ `cart.dropPromotion(id)`, `promotions.forget(id)`, `notice = e.message`, so'ng qayta `evaluate`.
- Boshqa `ApiException` 4xx ⇒ `rejected` (`rejection` UI'da `message` bilan: `ESHOP_NO_PRICE`,
  `ESHOP_NO_ROUTE_WAREHOUSE`, `403 CUSTOMER_BLOCKED` ham — blok ekrani bu rejaga kirmaydi); tarmoq / 5xx / timeout ⇒
  `failed`.

- [ ] **Step 1: Failing testlar.**

```dart
test('activate — darhol so\'rov; ketma-ket 3 o\'zgarish — 500 ms dan keyin bitta so\'rov', ...);
test('eskirgan javob qo\'llanmaydi (Review Focus 1)', () {
  // 1-so'rov sekin; savat o'zgaradi; 2-so'rov tez qaytadi; keyin 1-javob keladi
  expect(cart.lineFor(1002, 0, promoRole: 'GIFT', promoId: 31)!.qty, 1);   // 2 emas
});
test('avto-sovg\'a qo\'shiladi va qayta evaluate qilinadi', ...);
test('sikl: 3 avto-o\'zgarishdan keyin to\'xtaydi (Review Focus 2)', ...);
test('404 kodsiz — unsupported, keyingi o\'zgarishda so\'rov yo\'q (Review Focus 3)', ...);
test('ESHOP_PROMOTION_ENDED — promotionId tushadi, sovg\'alar ketadi, notice bor', ...);
test('ESHOP_NO_PRICE — rejected, savat o\'zgarmaydi', ...);
test('timeout — failed', ...);
test('deactivate — keyingi o\'zgarishda so\'rov yo\'q', ...);
```

- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"PromotionCartController: debounce, eskirgan javob, sikl himoyasi"`

---

### Task 8: Umumiy vidjetlar: bepul yorliq, «Акции» paneli, sovg'a tanlash

**Files:**
- Create: `lib/screens/eshop/eshop_free_label.dart`, `lib/screens/eshop/eshop_promotion_panel.dart`,
  `lib/screens/eshop/eshop_gift_picker.dart`
- Modify: `lang/*.json`
- Test: `test/screens/eshop_promotion_panel_test.dart`, `test/screens/eshop_gift_picker_test.dart`

**Interfaces:**
- Consumes: `PromotionEvaluation`, `PromotionCartController`, `PromotionsStore.detail`, `swapGift`, `CartStore`.
- Produces:
  - `class EshopFreeLabel extends StatelessWidget { const EshopFreeLabel({double? qty, String? uomName}); }` —
    «Бесплатно» (`promo_free`) qalin `Color(0xFFC2185B)`, oldida 🎁, `qty` berilsa «🎁 1 dona».
  - `class EshopPromotionPanel extends StatelessWidget { const EshopPromotionPanel({required PromotionCartController
    controller, required void Function(GiftDue) onPickGift}); }` — tartib: `applied[].text`; `gifts` dagi
    `needsChoice` uchun «Выбрать подарок» tugmasi (`Key('promo-pick-gift-<promotionId>')`); `hints[].text`;
    `adjustments[].text`; `quietNotApplied` — «… не применена»; `failed` ⇒ `promo_calc_at_checkout`; `rejected` ⇒
    `rejection.message`; `unsupported` yoki `idle` ⇒ `SizedBox.shrink()`.
  - `Future<void> showGiftPicker(BuildContext context, {required GiftDue due, required PromotionsStore promotions,
    required CartStore cart})` — variantlar: `allowedProductIds` (bor bo'lsa), aks holda `detail.products` dan
    `giftAllowed`; `boughtProductIds` birinchi; tanlov `swapGift` + `cart.replaceLines` (bitta o'zgarish —
    Review Focus 2 ning manbai).
- Tarjima kalitlari (4 til): `promo_free`, `promo_panel_title`, `promo_pick_gift`, `promo_not_applied`,
  `promo_calc_at_checkout`, `promo_to_pay`, `promo_discount`, `promo_benefit`, `promo_gift_choose_title`.

- [ ] **Step 1: Failing widget testlar:** `'applied matni kelganicha chiziladi'`, `'needsChoice — Выбрать подарок
  tugmasi'`, `'NOT_COMBINABLE ko\'rinmaydi, CUSTOMER_LIMIT_REACHED sokin qator'`, `'failed — «Акции будут
  рассчитаны при оформлении»'`, `'unsupported — panel yo\'q'`, `'picker: tanlov eski sovg\'alarni bitta qatorga
  almashtiradi, replaceLines bir marta'`, `'EshopFreeLabel: narx yo\'q, 🎁 bor'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"Aksiya paneli, sovg'a tanlash, bepul yorliq"`

---

### Task 9: Savat sahifasi

**Files:**
- Modify: `lib/screens/eshop/eshop_cart_page.dart`, `lib/screens/eshop/eshop_shell.dart`
- Test: `test/screens/eshop_cart_page_test.dart`

**Interfaces:**
- Consumes: Task 7, 8.
- Produces: `EshopCartPage({..., PromotionCartController? promotions, PromotionsStore? promotionsStore})`.
  Shell `PromotionsStore` va `PromotionCartController` ni `_catalog` bilan bir joyda yaratadi va dispose qiladi.

Xatti-harakat:
- `initState` → `promotions.activate()`, `dispose` → `deactivate()`.
- Sovg'a qatori: narx/summa o'rnida `EshopFreeLabel`, keshbek foizi yo'q; miqdorni **kamaytirish** va o'chirish
  mumkin (qaytadan qo'shilishi kutilgan — javoblar §6).
- Panel qatorlar ostida. Pastki jami: `isFresh` va `totalAmount != null` ⇒ `promo_to_pay` + `totalAmount`,
  `discountAmount > 0` ⇒ `promo_discount`, `benefit > 0` ⇒ `promo_benefit`; `failed` ⇒ `≈ ` + `store.total`;
  `unsupported`/`idle` ⇒ avvalgidek `store.total`.
- `controller.notice` — `SnackBar`, so'ng `clearNotice()`.

- [ ] **Step 1: Failing testlar:** `'sovg\'a qatori — Бесплатно, summa yo\'q'`, `'К оплате — evaluate totalAmount'`,
  `'evaluate yiqildi — ≈ yalpi summa'`, `'eski server — avvalgi jami, panel yo\'q'`, `'aksiya tugadi — snackbar'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS** (shu fayl + `eshop_shell_test.dart`).
- [ ] **Step 5: Commit** — `"Savat: aksiya paneli va bepul qatorlar"`

---

### Task 10: Aksiyalar ro'yxati va profil qatori

**Files:**
- Create: `lib/screens/eshop/eshop_promotions_page.dart`
- Modify: `lib/screens/eshop/eshop_profile_page.dart` (qator + `:51` dagi «qurilmagan» izohini olib tashlash),
  `lib/screens/eshop/eshop_shell.dart`, `lang/*.json`
- Test: `test/screens/eshop_promotions_page_test.dart`, `test/screens/eshop_profile_page_test.dart`

**Interfaces:**
- Consumes: `PromotionsStore` (Task 6).
- Produces: `EshopPromotionsPage({required PromotionsStore store, required void Function(BuildContext, int id)
  onOpen})`; `EshopProfilePage({..., PromotionsStore? promotions, VoidCallback? onOpenPromotions})`.

Xatti-harakat:
- Profil qatori (`Key('profile-promotions')`, `Icons.card_giftcard`, `my_discounts`) faqat
  `availability == available` da; profil ochilganda `store.load()`.
- Karta (legacy `my_promo_page.dart` uslubi): `imageMediumUrl` (bo'lmasa rasm yo'q), `name`, `summary`,
  «до {dateTo}» (`promo_until`), `standalone` ⇒ `promo_only_from_card` belgisi, `usedUp` ⇒ `promo_used_up`,
  «Подробнее» (`promo_more`) ⇒ `onOpen`. Bo'sh ⇒ `no_promo` kulrang. Xato ⇒ qayta urinish.
- Tarjima kalitlari: `promo_until`, `promo_only_from_card`, `promo_used_up`, `promo_more`, `promo_empty_now`
  («Сейчас акций нет» — `no_promo` matni mahsulotga ishora qiladi, shuning uchun yangi kalit).

- [ ] **Step 1: Failing testlar:** `'unsupported — profil qatori yo\'q'`, `'available — qator bor, bosilsa ro\'yxat'`,
  `'karta: name, summary, до 31.12.2026'`, `'timesLeft 0 — Вы уже воспользовались'`, `'bo\'sh — Сейчас акций нет'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"Aksiyalar ro'yxati, profildagi «Мои акции»"`

---

### Task 11: Aksiya kartochkasi (3 qadam)

**Files:**
- Create: `lib/screens/eshop/eshop_promotion_page.dart`, `lib/screens/eshop/eshop_product_card.dart`
- Modify: `lib/screens/eshop/eshop_catalog_page.dart:788-980` (`_ProductCard`, `_StockChip`, `_Thumbnail` →
  `EshopProductCard`), `lang/*.json`
- Test: `test/screens/eshop_promotion_page_test.dart`; `test/screens/eshop_catalog_page_test.dart` o'zgarishsiz o'tadi

**Interfaces:**
- Consumes: `PromotionsStore.detail/forget`, `CartStore.setPromotion`, `PromotionCartController`,
  `EshopCartPage` (Task 9), `EshopProductPage(productId:)`.
- Produces: `EshopPromotionPage({required int promotionId, required PromotionsStore store, required CartStore cart,
  required PromotionCartController controller, required void Function(BuildContext) onCheckout})`;
  `EshopProductCard({required Product product, required String currencyId, VoidCallback? onTap})`.

Qadamlar (spec §10.2):
1. **«Акция»**: rasm (bosilsa original), `name`, `description`, `summary`, shartlar (`setText` + `min`), kunlar
   (`dateFrom`–`dateTo`, `promotionWeekdays`), limit (`timesLeft` / `limitPerCustomer` / `limitPeriod`), budjet
   (`null` bo'lmasa), fayllar (bosilsa `url` darhol ochiladi, saqlanmaydi). Tugma «Заказать по акции»
   (`promo_order`), `usedUp` da o'chiq. Bosilganda:
   - savat bo'sh yoki `cart.promotionId == id` ⇒ `setPromotion(id)`;
   - savatda boshqa `promotionId` ⇒ «Заменить корзину?» (`promo_replace_cart`) ⇒ `setPromotion(id, clearLines: true)`;
   - oddiy savatda tovar bor ⇒ «Перенести товары из корзины в заказ по акции?» — «Перенести»
     (`setPromotion(id)`) / «Начать заново» (`setPromotion(id, clearLines: true)`) (javoblar §7).
   So'ng 2-qadam.
2. **«Товары»**: `products` → `EshopProductCard`, bosilsa `EshopProductPage`; `>10` va bir nechta kategoriya ⇒
   kategoriya sarlavhalari; `giftOnly` ⇒ «Подарки» (`promo_gifts`) ostida, tugmasiz; `productsTruncated` ⇒
   «и другие товары» (`promo_more_goods`). «Далее».
3. **«Итог»**: `EshopCartPage` (shu `cart`, `controller`, `onCheckout`) — panel `promotionId` bilan.
- `detail` `isPromotionNotAvailable` ⇒ `message`, `store.forget(id)`, sahifa yopiladi.
- Tarjima kalitlari: `promo_step_info`, `promo_step_goods`, `promo_step_summary`, `promo_next`, `promo_order`,
  `promo_replace_cart`, `promo_move_goods`, `promo_move`, `promo_start_over`, `promo_gifts`, `promo_more_goods`,
  `promo_conditions`, `promo_days`, `promo_limit`, `promo_budget`, `promo_files`.

- [ ] **Step 1: Failing testlar:** `'1-qadam: summary, shart, fayl'`, `'usedUp — Заказать по акции o\'chiq'`,
  `'bo\'sh savat — setPromotion(31), 2-qadam'`, `'oddiy savat — Перенести tovarlarni saqlaydi'`,
  `'Начать заново — savat bo\'sh, promotionId 31'`, `'boshqa aksiya savati — almashtirish so\'raladi'`,
  `'giftOnly — Подарки ostida, tugmasiz'`, `'404 NOT_AVAILABLE — xabar va yopiladi'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish** (avval `_ProductCard` ni ko'chirish, katalog testlari o'tadi).
- [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"Aksiya kartochkasi: Акция, Товары, Итог"`

---

### Task 12: Checkout

**Files:**
- Modify: `lib/screens/eshop/eshop_checkout_page.dart` (`_cashbackTooLow` `:518`, `_submit` `:558-640`,
  `_handleFailure`, jami `:1505-1565`, `_showSuccess` `:877`), `lang/*.json`
- Test: `test/screens/eshop_checkout_page_test.dart`

**Interfaces:**
- Consumes: `PromotionCartController` (`activate`, `isFresh`, `result`, `status`), `CartLine.toOrderItem`,
  `CartStore.promotionId/dropPromotion`, `OrdersApi.create(promotionId:)`, `EshopOrder.promotionAdjustments`.
- Produces: `EshopCheckoutPage({..., PromotionCartController? promotions, PromotionsStore? promotionsStore})`.

Xatti-harakat:
- `promotionId != null` ⇒ qatorlar faqat o'qiladi (miqdor/o'chirish yo'q) — javoblar §8.
- Jami: Task 9 qoidasi bilan bir xil.
- `_cashbackTooLow`: `isFresh && totalAmount != null` ⇒ `totalAmount` bilan; `status` `ready` emas ⇒ `false`
  (server tekshiradi); `unsupported` ⇒ avvalgidek `cart.total`.
- Yuborishdan oldin `result.needsGiftChoice` ⇒ dialog «Вы не выбрали подарок» (`promo_no_gift`): «Выбрать»
  (`showGiftPicker`, yuborish to'xtaydi) / «Без подарка» (davom). Bloklamaydi.
- `create(..., promotionId: cart.promotionId, items: cart.lines.map(toOrderItem))`; barmoq izida `promotionId`.
- `isPromotionGone` ⇒ `e.message`, `cart.dropPromotion(id)`, `cart.discardPendingOrder()`, `promotions.forget(id)`
  (Review Focus 5).
- Muvaffaqiyat dialogida `order.promotionAdjustments` ning bo'sh bo'lmagan `text` lari ro'yxat bo'lib (bir marta).
- Muvaffaqiyatdan keyin `order.promotions` bo'sh bo'lmasa ⇒ `promotionsStore.load(force: true)` (`timesLeft`
  yangilanadi).
- Tarjima kalitlari: `promo_no_gift`, `promo_choose`, `promo_without_gift`, `promo_order_changes`.

- [ ] **Step 1: Failing testlar:**

```dart
testWidgets('tanada promotionId va sovg\'a qatori', ...);
testWidgets('keshbek: totalAmount bilan solishtiriladi (yalpi yetmaydi, total yetadi — yuboriladi)', ...);
testWidgets('evaluate failed — keshbek pre-check yo\'q', ...);
testWidgets('needsGiftChoice — dialog; Без подарка — yuboriladi', ...);
testWidgets('409 ESHOP_PROMOTION_ENDED — promotionId tushadi, sovg\'alar ketadi, yangi clientRequestId', ...);
testWidgets('GIFT_ADDED matni muvaffaqiyat dialogida', ...);
testWidgets('aksiya savati — qatorni o\'chirish tugmasi yo\'q', ...);
```

- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"Checkout: aksiya, sovg'a ogohlantirishi, chegirmadan keyingi summa"`

---

### Task 13: Buyurtmalar tarixi

**Files:**
- Modify: `lib/screens/eshop/eshop_orders_page.dart` (qator `:990-1015`, sarlavha jami `:418`, `:621`, `:905`)
- Test: `test/screens/eshop_orders_page_test.dart`

**Interfaces:**
- Consumes: `EshopOrderItem.free/payable/discountAmount`, `EshopOrder.promotions`, `EshopFreeLabel`.

Xatti-harakat:
- `free` qator: narx va summa o'rnida `EshopFreeLabel(qty, uomName)`, keshbek yo'q.
- Pullik qator summasi `payable`; `discountAmount > 0` ⇒ kichik «Скидка: …» (`promo_discount`).
- Buyurtma tafsilotida `promotions` bo'lsa: har biri `name` (+ `value > 0` bo'lsa `promo_benefit`).
- `totalAmount` avvalgidek ko'rsatiladi (ma'nosi server tomonda o'zgargan — javoblar §11).

- [ ] **Step 1: Failing testlar:** `'free qator — Бесплатно, summa yo\'q'`, `'chegirmali qator — amountTotal'`,
  `'promotions ro\'yxati tafsilotda'`, `'eski buyurtma — avvalgidek'`.
- [ ] **Step 2: FAIL.**  - [ ] **Step 3: Yozish.**  - [ ] **Step 4: PASS.**
- [ ] **Step 5: Commit** — `"Buyurtmalar: bepul va chegirmali qatorlar, aksiyalar"`

---

### Task 14: To'liq tekshiruv

- [ ] **Step 1:** `fvm flutter analyze` — yangi ogohlantirish yo'q; `fvm flutter test` — hammasi PASS.
- [ ] **Step 2: Eski server bilan qo'lda (iOS simulator, hozirgi `api.inwens.djolis.com`):** profilda «Мои акции»
  yo'q, savat va buyurtma avvalgidek, buyurtmalar tarixi buzilmagan.
- [ ] **Step 3: Deploydan keyin (blok: owner sanasi, Q27):** javoblar §15 dagi 1–7 va spec §12 dagi 1–9 ilovada
  bosib ko'riladi; natija shu rejaning oxiriga «Tekshiruv yozuvi» bo'limi bo'lib yoziladi.
- [ ] **Step 4: Commit** — `"Aksiyalar: tekshiruv yozuvi"`
