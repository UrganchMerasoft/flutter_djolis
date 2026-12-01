# Djolis legacy'da o'rni yo'q elementlar — egasi uchun bitta ro'yxat

**Sana:** 2026-12-01 · **Bosqich:** 0.5 (spec `2026-12-01-eshop-migration-design.md` D2)
**Solishtirildi:** `lib/screens/eshop/*.dart` (21 fayl) ↔ `legacy-v1.0.40:lib/screens/...` (spec §6 mosligi)

## Qanday o'qiladi

- **1-ro'yxat** — men ekranlarida bor, djolis legacy'da yo'q yoki boshqacha elementlar. Egasi har qatorga javob beradi:
  olinadimi, yo'qmi. Variant va tavsiya yozilmagan.
- **2-ro'yxat** — teskarisi: djolis legacy'da bor, men ekranlarida yo'q. Bu 1–8-bosqich rejalarining kirishi.
- Ataylab yashirilganlar (D3: N2 aksiyalar, N3 foyda bloki, N4 mijozlardan buyurtmalar / `payInfo` / Telegram,
  N5 mijoz rejimi va uning QR/kod/paroli, N7 akkaunt o'chirish, N10 min. chakana narx, N12 video bildirishnoma)
  hech qaysi ro'yxatga kiritilmadi. Dubai (`+971`) uchun legacy elementlari ham kiritilmadi (D1: faqat UZ).
- Legacy'da 1:1 o'rni bor elementlar (5 ta tab, katalog qidiruvi, kategoriyalar, mahsulot galereyasi, qoldiq chipi,
  savat badge'i, "Qarzga / Naqd / Keshbek" usullari, sana va izoh maydonlari, faol/arxiv buyurtmalar, til,
  "Ilovani ulashish", akkaunt o'chirish info-dialogi, chiqish, chat "tez orada") ro'yxatga kiritilmadi.
- **Joy** ustuni: `fayl:qator` — `legacy-v1.0.40` tegidagi `lib/screens/` ga nisbatan. Men tomoni: `lib/screens/eshop/`.
- **Q/N** — `lib/` izohlaridagi men raqamlari. **BQ** — djolis `BACKEND_QUESTIONS.md` dagi savol.
- **Kerakmi** ustuni faqat API nima talab qilishini aytadi, qaror emas.

## Muhim topilmalar (nomzodlar bo'yicha)

1. **Vitrina legacy'da ekranga chiqmagan.** `home.dart:220-226` — `getVitrinaList` `Visibility(visible: false)` ichida
   va `getBody` (`home.dart:1343-1380`) uni hech qaysi tabda chaqirmaydi. Undan ochiladigan `DetailPage(..., true)`
   (vitrinani o'chirish `detail_page.dart:147`, "sotuv" `:738`) ham faqat shu ro'yxatdan ochiladi. Ya'ni foydalanuvchi
   vitrinani ko'rmagan. Konsignatsiyaning legacy'dagi joyi shu yashirin blok, u ham summali.
2. **Payme / Click dialoglari ham ko'rinmagan.** `dashboard_page.dart:703-760` to'lov turini `djolisPayType` bo'yicha
   tanlaydi, lekin `home.dart:1534` da `settings.djolisPayType = "IYB"` qattiq yozilgan. Amalda dashboard'da faqat
   "Karta bilan to'lov" → `pay_by_bank_card.dart` (Ipak Yo'li) chiqqan.
3. **`pay_qr.dart` ishlatilmaydi** — hech qayerdan ochilmaydi. U karta raqami va QR ko'rsatadi, naqd to'lovga aloqasi yo'q.
4. **"Buyurtma timeline'i"** — men'da buyurtmaning status tarixi **yo'q** (Q123, N20): faqat status chipi va sana.
   Men'dagi "timeline" — dashboard'dagi "Ma'lumotlar" tasmasi (`GET /eshop/timeline`). Uning legacy'da o'rni bor
   (`dashboard_page.dart:871-1061`, `malumot`) — #45.
5. **Chakana narxlarning legacy'da o'rni bor, lekin boshqa joyda:** katalog tabidagi "Buyurtma / Mijozlar" toggle,
   faqat `ttClass == "D"` mijozlarda (`home.dart:236-362`) — #64.

---

## 1-ro'yxat. Men'da bor, djolis legacy'da yo'q yoki boshqacha (64 qator)

### Umumiy (bir nechta ekranda)

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 1 | `eshop_update_page` (`wrapper.dart:30`) | "Ilovani yangilang" to'liq ekrani | Istalgan so'rov `426 APP_VERSION_UNSUPPORTED` olsa butun ilova o'rnida; server matni bo'lsa o'sha, do'kon tugmasi; orqaga yo'l yo'q | `home.dart:184-209` — `min_version` ekrani (`app_update_warning`, `update_app`) | Ha: `426` har `/eshop/**` da qattiq gate (spec §4, §8.3) |
| 2 | `eshop_login_page:476` | Sessiya tugash sababi (N15) | Ofis parolni o'zgartirsa / sessiyani yopsa login formasi ustida serverning matni | Yo'q. Legacy `"Invalid Token..."` da jim logout (`home.dart:1448`, `dashboard_page.dart:1400`) | Server `401 ESHOP_SESSION_ENDED` bilan matn beradi; ko'rsatish shart emas |
| 3 | catalog `:596`, orders `:1250`, notifications `:930`, clients `:1784` | "Eskirgan ma'lumot" banneri | Keshdagi ro'yxat turganda yangilash yiqilsa, yopiladigan sariq banner | Yo'q (legacy xatoda `error` snackbar) | Yo'q |
| 4 | orders `:340`, notifications `:394`, clients `:568`, `:1480` | "Ko'proq yuklash" tugmasi | Keyingi sahifani so'raydi | Yo'q (legacy hammasini bir so'rovda olardi) | Ha: endpointlar sahifali (`page`, `size`) |
| 5 | dashboard `:1410`, orders `:1149`, `:1199`, clients `:1694`, `:1738` | Blok/ekran xatosi + "Qayta urinish" | Yiqilgan chaqiruvning o'zini qayta yuboradi; boshqa bloklar joyida | Yo'q (legacy `error` snackbar) | Yo'q |

### Login (`eshop_login_page`, `eshop_qr_login_page`) ↔ `account/login_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 6 | login `:365` | Kompaniya nomi qatori / "Kompaniya ma'lumoti yuklanmadi · Qayta urinish" | `GET /eshop/auth/company` natijasi | Yo'q (faqat logotip, `login_page.dart:67-90`) | Kirish usiz ishlaydi ("bezak"); `loginMethods` shu chaqiruvdan (BQ5) |
| 7 | login `:458` | `loginMethods` qadami: "Parol bilan kirish o'chiq" holati | Server faqat `['SMS']` desa forma o'rniga xabar (SMS oqimi qurilmagan) | Yo'q | Faqat kompaniya `['SMS']` bo'lsa (BQ5) |
| 8 | login `:442` | "Do'kon yopiq" holati | `403 ESHOP_DISABLED` da forma o'rniga to'liq xabar | Yo'q (`fail_login1/2` snackbar, `login_page.dart:251-257`) | Server shu kodni qaytaradi; hozir `djolis` ga `403` (tekshiruv #2 da "Couldn't load the company info" chiqdi) |
| 9 | login `:423` | "Noma'lum kompaniya" holati (N17) | `400 ESHOP_UNKNOWN_TENANT` — berk ko'cha, server matni | Yo'q | Faqat build'dagi tenant serverda bo'lmasa |
| 10 | login `:414` | Kirishdan oldingi `426` holati | Forma o'rniga "Ilovani yangilang" | `home.dart:184-209` (faqat kirgandan keyin) | Ha (`426`, #1 bilan bir) |
| 11 | login `:613` | Xato banneri + "Keyinroq urinib ko'ring" / "Qayta urinish" | Server matni (401, 429 va b.) forma ustida | `login_page.dart:251-269` — snackbar | Yo'q (matn baribir serverniki) |
| 12 | login `:508` + `eshop_qr_login_page` | "QR orqali kirish" tugmasi va skaner ekrani | Xodim ko'rsatgan 120 soniyalik kod bilan parolsiz kirish; boshqa tenant / to'lov kodi rad etiladi | Yo'q | Ixtiyoriy kirish yo'li, `/eshop/auth/qr-login`; djolis'da yoqilganmi — BQ5 |

### Katalog (`eshop_catalog_page`) ↔ `home/home.dart` (tab 1)

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 13 | catalog `:226`, `:302` | Brend filtri (ikonka + pastki varaq) | Brend bo'yicha lokal filtr, "Barcha brendlar" | Yo'q | Yo'q (brendlar katalog javobida keladi) |
| 14 | catalog `:735` | "Brend kodi bo'yicha qidiruv serverda" izohi | `*xxx` yozilganda topilmadi o'rnida izoh | Yo'q (lokal qidiruv nom bo'yicha, `home.dart:845`) | Yo'q |

### Mahsulot (`eshop_product_page`) ↔ `home/detail_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 15 | product `:744` | Birlik tanlagich (`units[]`) | Savat qatori tanlangan birlikda (`uomId`), miqdor qadamga qaytadi (N22, Q42/N13) | Yo'q (faqat `prod_price_kg` yorlig'i, `detail_page.dart:337`) | Buyurtma qatori `uomId` bilan ketadi (N22); bitta birlikli mahsulotda tanlov kerak emas |
| 16 | product `:705-713` | Keshbek badge'lari: "Keshbek N%", "Bugun +N%" | Faqat foiz; summa yo'q (N23) | Keshbek **summasi** pastki panelda (`detail_page.dart:672-710`) | Summa API'da yo'q (N23); foiz `cashbackPercent` dan, djolis'da sozlanganmi — BQ7 |
| 17 | product `:714-715` | "Tavsiya etiladi" / "Ko'p sotilgan" badge'lari | `featured`, `bestseller` | Yo'q | Yo'q |
| 18 | product `:716-720` | "N mijoz sotib oldi" badge'i | Faqat N ≥ 2 (Q25) | Yo'q | Yo'q |
| 19 | product `:409` | "Xususiyatlar" bloki (`specs`) | Nom–qiymat jadvali, rang kvadrati | Yo'q (faqat `info` matni, `detail_page.dart:593-630`) | Yo'q |
| 20 | product `:414`, `:1267` | "Fayllar" bloki (PDF, VIDEO va b.) | Havola tashqi ilovada ochiladi, keshlanmaydi | Video karusel ichida o'ynaydi (`detail_page.dart:880-1060`) | Yo'q |
| 21 | product `:1147`, cart `:609` | Qoldiqdan oshgan miqdor **ogohlantirishi** | Qo'shishni to'smaydi (Q117) | Legacy **to'sadi**: `lack_of_prods` (`detail_page.dart:1120-1126`) | Server qoldiqni tekshirmaydi (Q117) |
| 22 | product `:639`, catalog `:842` | "Narx yo'q" holati | Narxsiz mahsulot savatga tushmaydi, pastki panel yo'q (§10) | Yo'q | Ha: narxsiz qator `409 ESHOP_NO_PRICE` oladi |
| 23 | product `:270` | "Mahsulot topilmadi" / "Ombor biriktirilmagan" to'liq ekran | `404` / `409 ESHOP_NO_ROUTE_WAREHOUSE` | Yo'q (legacy detal so'rovi yubormaydi) | Ha, `GET /eshop/products/{id}` shu javoblarni beradi |

### Savat (`eshop_cart_page`) ↔ `home/cart_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 24 | cart `:545-600` | Qatorda stepper va miqdor maydoni | Miqdor savatning o'zida o'zgaradi | Qatorni bosib `DetailPage` da (`cart_page.dart:262-270`) | Yo'q |
| 25 | cart `:172-225` | "Qaytarish" (undo) va oxirgi qatorda tasdiq | O'chirilgan qator qaytariladi | Surib o'chirish, tasdiqsiz (`cart_page.dart:249-255`) | Yo'q |
| 26 | cart `:441` | Qatorda bugungi keshbek % | Katalogdan o'qiladi, saqlanmaydi (N23) | Pastda jami keshbek **summasi** (`cart_page.dart:585-625`) | Summa API'da yo'q (N23) |

### Checkout (`eshop_checkout_page`) ↔ `home/send_ord_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 27 | checkout `:1010` | Kredit bloki: limit, qarz, mavjud limit, `enforced` to'siq | Q67, Q132; valyuta konvertatsiyasiz (Q119) | `cart_page.dart:674-686` — savatda `limit_warning` dialogi (limit + qarz) | `enforced` bo'lsa server rad etadi (Q132) |
| 28 | checkout `:801` | "Kredit limiti oshdi" dialogi | `409` dagi limit / qarz / ochiq buyurtmalar / shu buyurtma / mavjud (USD, Q68) | `cart_page.dart:674-686` (2 ta raqam) | Ha: `409` shu raqamlarni beradi |
| 29 | checkout `:1054` | Yetkazish manzilini tanlash | Bitta manzil — avtomatik; bir nechta — tanlash (Q49, N21) | Yo'q (xarita faqat mijoz rejimida, N5) | Bir nechta manzil bo'lsa tanlov kutiladi (Q49) |
| 30 | checkout `:1434`, `:1777` | Savat qatorlari bloki + "narx o'zgardi / sotuvdan chiqdi / birlik ruxsat etilmagan / narx yo'q" belgilari | Savat yangi katalog bilan solishtiriladi (Q118, N19, N22, Q131) | Yo'q (faqat jami summa, `send_ord_page.dart:520-560`) | Narx yuborilmaydi (§7); `409` lar qatorni ko'rsatadi |
| 31 | checkout `:950` | "Katalog yangilanmadi" to'sig'i | Katalogsiz eskirgan qatorni aniqlab bo'lmaydi (Q118) | Yo'q | Q118 bilan bog'liq |
| 32 | checkout `:1184` | "Qarzga" yopiq + qachon ochilishi | `CREDIT_CLOSED_FOR_PERIOD` (Q180, N8) | `in_debt` 25-sanadan keyin jimgina yashiriladi (`send_ord_page.dart:86`, `:1273-1285`) | Ha, server qoidasi (N8 qoladi) |
| 33 | checkout `:1189` | "Keshbek" usuli yonida hamyon qoldig'i | `GET /eshop/cashback` | `lack_of_cashback` snackbar, qoldiq ko'rsatilmaydi (`send_ord_page.dart:233`) | Yo'q |
| 34 | checkout `:844` | "Buyurtma qabul qilindi" dialogi: raqam, summa, keshbek | Raqamlar buyurtma javobidan | `sent_ord` snackbar (`send_ord_page.dart:1469`) | Yo'q |
| 35 | checkout `:975` | Yuborish xatosi + "Qayta yuborish" | O'sha `clientRequestId` bilan (Q120) | `error` snackbar | Qayta yuborishda id saqlanishi kerak (Q120) |

### Buyurtmalar (`eshop_orders_page`) ↔ `home/orders.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 36 | orders `:467`, `:824-917` | Buyurtma detali sahifasi: to'lov usuli, kredit muddati, yetkazish sanasi, manzil, to'lov izohi, keshbek, ushlab turilgan keshbek | `GET /eshop/orders/{id}` | `orders.dart:461-560` — dialog, faqat qatorlar; izoh kartada | Yo'q (maydonlar keladi) |
| 37 | orders `:642` | Buyurtmadagi "To'lash" tugmasi | `isPayable` va onlayn to'lanmagan bo'lsa (§8.5.3, Q176.3, Q127) | Yo'q (to'lov faqat dashboard'dan) | `POST /eshop/orders/{id}/payment` bor; majburiy emas |
| 38 | orders `:706` | "Chop etish" | `canPrint` bo'lsa hujjat | Faqat `+971` uchun surib PDF ulashish (`orders.dart:211-230`) | Yo'q |
| 39 | orders `:395`, `:847` | Buyurtma timeline'i (status tarixi) | **men'da ham yo'q** — faqat status chipi va sana (Q123, N20) | Yo'q (status `new / accepted / denied`) | API bermaydi (Q123) |
| 40 | orders `:605` | "Buyurtma topilmadi" / "Bu buyurtma sizniki emas" | `404` / `403` | Yo'q | Detal shu javoblarni beradi |

### Dashboard (`eshop_dashboard_page`) ↔ `home/dashboard_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 41 | dashboard `:500` | Keshbek kampaniyasi banneri: nom + "bugun +N%" | `GET /eshop/cashback/campaigns` | Shu joyda yangiliklar karuseli (`dashboard_page.dart:121-160`); juma keshbek summasi (`home.dart:408-410`, `cart_page.dart:614-625`) | Yo'q |
| 42 | dashboard `:1005` | Kredit limiti ogohlantirishi | `enforced` (Q132) / ma'lumot (Q67) | Kartada faqat raqam (`dashboard_page.dart:~333`) | Yo'q |
| 43 | dashboard `:699` | "To'lov" bo'limi: har valyutaga qator, summa to'ldirilgan, oldindan to'lov | Q66, §9.4.1; VIP'da yashirin (Q127) | Bitta "Karta bilan to'lov" qatori, summa qo'lda (`dashboard_page.dart:745-760`) | Yo'q (valyutalar soni serverdan) |
| 44 | dashboard `:760` | "QR orqali naqd to'lash" qatori | `cash-payment-qr/config.enabled` bo'lsa | **Yo'q** (`pay_qr.dart` ishlatilmaydi, boshqa narsa) | Kompaniya yoqqan bo'lsa — BQ8 |
| 45 | dashboard `:1080` | "Ma'lumotlar" tasmasi (`GET /eshop/timeline`): kirim/chiqim yo'nalishi, status yorliqlari, faktura belgisi | Q24, Q73, Q137 | `dashboard_page.dart:871-1061` — `malumot` ro'yxati | O'rni bor |
| 46 | dashboard `:835` | "Konsignatsiya" bo'limi | `consignment.enabled` bo'lsa; VIP'da ham ko'rinadi | **Yo'q** — vitrina yashirin (`home.dart:220-226`, "Muhim topilmalar" 1) | Kompaniya yoqqan bo'lsa — BQ9 |

### To'lovlar ↔ `pay_by_bank_card.dart`, `profile_page/bank_cards_page.dart`, `pay_qr.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 47 | `eshop_payment_page` | Bank sahifasi orqali to'lov (tizim brauzeri, 3 s / 60 s tekshiruv, "Tekshirish") | Buyurtma va qarz uchun; holatga faqat status endpointi bo'yicha ishoniladi (Q60, Q62, Q63) | Payme / Click dialoglari (`dashboard_page.dart:1071`, `:1167`) — amalda ko'rinmagan (`home.dart:1534`) | `cardApi: false` provayder bo'lsa shu yo'l; djolis provayderi — BQ6 |
| 48 | payment `:1400` | To'lov usuli (provayder) tanlash | `GET /eshop/payment-providers` | Yo'q | Provayder bittadan ko'p bo'lsa |
| 49 | payment `:1449` | Bankda saqlangan kartalar, bank orqali karta qo'shish, o'chirish | `savedCards` (Q172) | Yo'q (legacy kartalar o'z serverimizda — #52) | `savedCards` bayrog'iga bog'liq — BQ6 |
| 50 | payment `:966`, `:1541`, card payment | "Chek" tugmasi | Bank cheki havolasi | Yo'q | Yo'q |
| 51 | `eshop_card_payment_page` | Ilovada karta bilan to'lov: urinishlar soni, "SMS ulanmagan", "To'lovni qaytadan boshlash" | `cardApi: true` (Q165); kod qayta yuborilmaydi | `pay_by_bank_card.dart` (kartalar, summa, SMS kod, `start_over`) — o'rni bor | `cardApi: true` bo'lsa — BQ6 |
| 52 | `eshop_card_book_page` | Karta kitobi: niqoblangan raqam, muddati o'tgan karta kulrang (`:378`), CVV yo'q, tahrir yo'q | `/eshop/cards`, faqat `cardApi: true` (Q159, Q162) | `bank_cards_page.dart` (profil `profile_page.dart:741`) — o'rni bor; legacy'da tahrir ham bor (`:150`) | `cardApi: true` bo'lsa; eski kartalar ko'chiriladimi — BQ12 |
| 53 | `eshop_payment_result_dialog` | To'lov natijasi dialogi: yashil / qizil / ko'k (noma'lum) + "Chek" | Ko'k holat "to'landi" deb ko'rsatilmaydi (§19) | `pay_by_bank_card.dart:504` — faqat muvaffaqiyat dialogi (`payment_confirmed`) | "Noma'lum" holat API'da bor (polling tugasa `PENDING`) |
| 54 | `eshop_cash_qr_page` | Naqd QR ekrani: berilgan pul, qaytim, taxminiy jami, QR + sanoq, ulashish, bekor qilish, "To'landi" natijasi | Jami serverniki (Q90.11); `qrPayload` faqat xotirada | **Yo'q** | Kompaniya yoqqan bo'lsa — BQ8 |
| 55 | `eshop_consignment_page` | Konsignatsiya: "Kutilmoqda / Hammasi" tablari, detal (haydovchi, mashina, qatorlar — **faqat miqdor**), tasdiqlash (sana + izoh) | Summa yo'q: tovar kompaniyaniki, qarz hosil qilmaydi (§23) | **Yo'q.** Yashirin vitrina (`home.dart:1741-1915`): qoldiq, sotuv, **summa**, "Yuborish" (`:1775`) | Kompaniya yoqqan bo'lsa — BQ9 |

### Bildirishnomalar (`eshop_notifications_page`) ↔ `firebase_notifications/firebase_notification_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 56 | notifications `:562`, `:679` | Storylar qatori va ko'ruvchi (rasm / video) | Yangiliklar o'rniga (Q143) | Yo'q. Yaqin: yangiliklar karuseli (`dashboard_page.dart:121`), "Yangiliklar" toggle (`firebase_notification_page.dart:117-150`) | Yo'q (stories endpointi bor) |

### Profil (`eshop_profile_page`) ↔ `home/profile_page/profile_page.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 57 | profile `:434` | "STIR" (TIN) kartasi | Maydon kelsa | Yo'q | Yo'q |
| 58 | profile `:442` | "Narx turi" kartasi | Nomi kelsa (id emas) | Yo'q | Yo'q |
| 59 | profile `:451`, `:459` | "Shartnoma №" va "Amal qiladi" kartalari | Aktiv shartnoma bo'lsa | Yo'q | Yo'q |

### Mijozlar (`eshop_clients_page`) ↔ `home/profile_page/clients_page.dart`, `home/home.dart`

| # | men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |
|---|---|---|---|---|---|
| 60 | clients `:298`, `:443` | Limit hisoblagichi "3 / 5", to'lsa "Qo'shish" yopiq | `/end-customers/limit` (N6) | `allowedMijozCount` faqat menyu sharti (`profile_page.dart:408`), son ko'rsatilmaydi | Server limitni qo'llaydi (`clients_err_limit`); limit qancha — BQ9 |
| 61 | clients `:459`, `:335` | Status filtri (Hammasi / Faollar / Nofaollar) va faol / nofaol qilish (tasdiq bilan) | Server tomonida filtr | Yo'q (faqat qidiruv va tahrir) | O'chirish yo'q — faqat faolsizlantirish (§20.3) |
| 62 | clients `:984`, `:1006`, `:1067` | Formada email, koordinatalar, rozilik belgisi | `EndCustomerInDTO` | Forma: ism, telefon, parol (`clients_page.dart:498-568`; parol N5 bilan ketadi) | Lokal majburiy faqat ism va telefon (§20.3); rozilik shartini server aytadi |
| 63 | clients `:407` | "Mijozlar bo'limi o'chirilgan" holati | `409 END_CUSTOMER_DISABLED` | Yo'q (menyu `allowedMijozCount == 0` da yashirinadi) | Kompaniya o'chirgan bo'lsa — BQ9 |
| 64 | clients `:123` → `:1231`, `:1619` | Chakana narxlar ekrani: mahsulot bo'yicha narx, manba chipi (o'z / RRP), birlik uchun, saqlash paneli | `/eshop/retail-prices` (§20.4, N18) | Katalogdagi "Buyurtma / Mijozlar" toggle (`home.dart:236-362`, faqat `ttClass == "D"`) → `clientPrice` ro'yxati (`home.dart:1917-2048`) → `set_price` dialogi (`home.dart:2050-2140`; min. narx N10 yashirin) | D4 bo'yicha saqlanadi; joyi boshqa |

---

## 2-ro'yxat. Djolis legacy'da bor, men ekranlarida yo'q (19 qator)

| # | legacy joy | element | men'dagi holat | sabab / API |
|---|---|---|---|---|
| R1 | `home.dart:132-142` | Qo'ng'iroqda o'qilmaganlar soni (sariq badge) | Qo'ng'iroq bor, son yo'q (`eshop_catalog_page:237-245`) | `GET /eshop/notifications/unread-count` API qatlamida bor (`notifications_api.dart:97`), ekranda ishlatilmagan |
| R2 | `home.dart:364-482` | Dashboard tabida pastki panel: buyurtma summasi, keshbek, juma keshbek, "Savat" tugmasi (`itogSumm > 0`) | Yo'q | Keshbek summasi API'da yo'q (N23); summa savatdan |
| R3 | `home.dart:625-820` | Kategoriya kartasi savatda mahsulot bo'lsa to'q sariq + summa (`hasOrders`, `orderSumm`) | Kartada faqat mahsulot soni | Lokal savatdan hisoblanadi; spec D2 da eslatilgan |
| R4 | `home.dart:1195-1260` | Mahsulot kartochkasida savatdagi miqdor, keshbek summasi, buyurtma summasi | Yo'q | Keshbek summasi API'da yo'q (N23) |
| R5 | `home.dart:236-362` | Katalogda "Buyurtma / Mijozlar" toggle (`ttClass == "D"`) | Chakana narxlar Mijozlar ichida (#64) | — |
| R6 | `home.dart:990-1000`, `detail_page.dart:1120-1126` | Qoldiqsiz mahsulot ochilmaydi / qoldiqdan ortiq qo'shilmaydi (`lack_of_prods`) | Faqat ogohlantirish (#21) | Q117 |
| R7 | `detail_page.dart:672-710` | Mahsulot sahifasi pastki panelida keshbek summasi | Faqat foiz badge'i (#16) | N23 |
| R8 | `detail_page.dart:872`, `:880-1060` | Karuselda info-rasm va video (o'ynatgich, `ReelsView`) | Video fayl havolasi (#20) | `files[]` (VIDEO turi) |
| R9 | `cart_page.dart:262-270` | Savat qatorini bosib mahsulot sahifasini ochish | Yo'q | — |
| R10 | `cart_page.dart:585-625` | Savat pastida jami keshbek summasi va juma keshbek | Qatorda foiz (#26) | N23 |
| R11 | `send_ord_page.dart:539-560` | Buyurtma ekranida keshbek summasi va juma keshbek | Yo'q (keshbek qabul dialogida, #34) | N23 |
| R12 | `dashboard_page.dart:121-160` | Yangiliklar karuseli | Yo'q; o'rnida kampaniya banneri (#41) | Yangiliklar endpointi yo'q (Q143) |
| R13 | `dashboard_page.dart:996-1010` | "Ma'lumotlar" qatorida summaning so'mdagi qiymati (`summ_uzs`) | Har qator o'z valyutasida | Konvertatsiya taqiqlangan (Q90.11) |
| R14 | `dashboard_page.dart:1119-1129`, `:1216-1226` | Payme / Click to'lov havolasini ulashish | Yo'q | Legacy'da amalda ko'rinmagan (`home.dart:1534`) |
| R15 | `firebase_notification_page.dart:117-150` | "Yangiliklar / Bildirishnomalar" toggle (rasmli / rasmsiz) | Bitta feed + storylar (#56) | `BROADCAST` feedga tushadi (Q143) |
| R16 | `profile_page.dart:265` | "F.I.SH" kartasi | Yo'q | `CustomerProfile` da maydon yo'q |
| R17 | `profile_page.dart:317-318` | "Savdo vakili" kartasida telefon (`basePhone`) | Faqat ombor nomi | N11 |
| R18 | `home.dart:196-197`, `:158-163` | Yangilash ekranida "Sizning versiyangiz / Talab qilinadigan versiya" va "sync" tugmasi | Yo'q (#1 da server matni) | `426` javobida versiya raqamlari bormi — tekshirilmadi |
| R19 | `home.dart:1957`, `detail_page.dart:147` | Vitrina ro'yxati, summasi, "Yuborish", vitrinani o'chirish | Yo'q (#46, #55) | Legacy'da yashirin edi |
| R20 | `legacy-v1.0.40:lib/screens/account/login_page.dart:60-61` | Push sozlash Dart tomonida: `FirebaseApi().initNotifications()` va `FirebaseMessaging.onBackgroundMessage(handleBackgroundMessage)` | Yo'q: `lib/` da hech narsa chaqirmaydi (`lib/services/firebase_api.dart` ishlatilmaydi) | Yangi iOS / Android 13+ da ruxsat so'ralmaydi, foreground'da ko'rinmaydi, bosilganda o'tmaydi, background handler yo'q |

---

## Egasidan kutilayotgan javob

1-ro'yxatdagi har `#` uchun: **olinadi / olinmaydi** (va olinsa, legacy'dagi qaysi joyga). 2-ro'yxatdagi `R#` lar
1–8-bosqich rejalariga kirish sifatida o'qiladi; ulardan qaysi biri qaytarilmasligi kerak bo'lsa — belgilang.
Javob API bayroqlariga bog'liq qatorlar (BQ5–BQ9, BQ12) backend javobidan keyin ham ko'rilishi mumkin.
