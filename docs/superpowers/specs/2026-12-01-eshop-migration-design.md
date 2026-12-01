# Djolis — `/eshop` backendiga migratsiya: dizayn

**Sana:** 2026-12-01
**Loyiha:** `flutter_djolis` (Google Play `uz.merasoft.flutter_djolis`, iOS bundle `uz.merasoft.flutterDjolis`,
pubspec `1.0.40+40`, ~24.5k qator Dart)
**Boshlang'ich nuqta:** `legacy-v1.0.40` tegi — egasi `main` dagi `1.0.40+40` o'zgarishlarini (HEAD hozir
`1.0.39+39`, `4105712`) commit qilgandan keyin o'sha commit'ga qo'yiladi. Migratsiya native worktree'da
(`worktree-eshop-migration`) boradi; `main` legacy hotfix'lar uchun bo'sh turadi. Legacy UI spec shu tegdan o'qiladi.
**Namuna:** `../flutter_djolis_men`, commit `3c483bf` (men'ning commit qilinmagan o'zgarishlari olinmaydi)
**Holat:** dizayn tasdiqlangan (2026-12-01), keyingi qadam — implementatsiya rejasi

Bu hujjat men'ning `docs/superpowers/specs/2026-10-22-eshop-migration-design.md` dan moslab yozilgan. U yerda
asoslangan qarorlar (arxitektura, parsing, xatolar siyosati, testlar) **qayta muhokama qilinmaydi** — bu yerda
faqat djolis'da nima boshqacha ekani yoziladi. Farqlar xaritasi: `docs/superpowers/specs/2026-12-01-djolis-diff-map.md`.

---

## 1. Maqsad

Ilova legacy esale backendidan (`http://212.109.199.213:3143` — UZ, `:3147` — Dubai, Ipak Yo'li servisi
`176.96.241.199:3199`) Java ERP mijoz API siga ko'chiriladi: `https://api.inwens.djolis.com`, `/eshop/**`.
**Faqat backend o'zgaradi** — ekranlar ko'rinishi va joylashuvi djolis legacy'dagidek qoladi.

**Nega:** legacy esale o'chiriladi; men allaqachon ko'chgan, ikki ilovani bitta backendda saqlash kerak.

### Maqsadlar
- Bitta kod yo'li: yangi build ichida legacy servis qatlami yo'q.
- Kosmetolog uchun legacy paritet: yangi API qo'llab-quvvatlaydigan hamma narsa bor.
- Djolis brendi va ko'rinishi saqlanadi.

### Maqsad emas
- Mijoz (oxirgi mijoz) ilovasi — API da yo'q (§5).
- Legacy'da bo'lmagan yangi ekranlar — men'da v1 dan keyin qo'shilganlari faqat API talab qilsa va legacy'da
  o'rni bo'lsa olinadi (§6).
- Firebase Remote Config "panika tugmasi" — men'da ham qurilmagan (§8).

### Anti-maqsadlar (texnik ishlasa ham muvaffaqiyatsizlik)
- Foydalanuvchi notanish ilovani ko'radi (men ekranlari djolis ko'rinishiga moslanmagan).
- Yangi build o'zini bloklaydi (`1.1.0` → `intVersion = 0`) yoki eski build'lar ochiq qoladi.
- Ekranda `USD` / `$`, cho'chqa ikonkasi, `detail` matni.
- Biror so'rov legacy serverlarga yoki `api.telegram.org` ga ketadi.

---

## 2. Yondashuvlar

| Yondashuv | Nima | Natija |
|---|---|---|
| **A. men qatlamini ko'chirish** (tanlandi) | `lib/core`, `lib/api`, `lib/models`, `lib/screens/eshop`, `test/` men `3c483bf` dan nusxalanadi; djolis'ga xos joylar config va UI orqali | Men'da tekshirilgan, Q-raqamli qarorlar bilan kod; ish asosan sozlash va ko'rinish |
| B. Noldan yozish | men spec'i bo'yicha qaytadan | Ishni ikki baravar qiladi, men'ning 180+ backend javobini qayta o'tkazish kerak |
| C. Legacy modellar ustiga adapter | eski ekranlar, yangi API | men'da rad etilgan: eski modellar `units[]`, `uomId`, `files[]`, cashback v2, to'lov usullarini ifodalay olmaydi |
| D. men repo'sini git merge | umumiy tarixdan | Tarixlar alohida, brending va har faylda to'qnashuv |

---

## 3. Djolis'ga xos qarorlar

### D1. Tenant

| | Qiymat | Holat |
|---|---|---|
| `ApiConfig.tenantUz` (`+998`) | `djolis` | Serverda bor, `403 ESHOP_DISABLED` (2026-12-01). Tasdiq va yoqish kerak |
| `ApiConfig.tenantDubai` (`+971`) | `dubai` | Serverda bor, `403 ESHOP_DISABLED`. Djolis Dubai'niki ekani tasdiqlanmagan |

men'ning `tenantForPhone()` / `api_config.dart` o'zgarmaydi — faqat ikki satr.

**Dubai — egasining qarori (2026-12-01): faqat UZ cutover.** `1.0.41` da `tenantDubai = ''` (men'dagi N1):
`+971` "noto'g'ri raqam" bo'ladi. Dubai ishlari — N-Genius bank sahifasi oqimi, AED, QR login'dagi
`expectedTenant` ning ikki tenant bilan ishlashi, arabcha matnlar — **1.0.41 ga kirmaydi**; `dubai` tenanti
tasdiqlanib yoqilgandan keyin alohida build'da qilinadi. Agar tenant `1.0.41` relizidan oldin tayyor bo'lsa ham,
reja o'zgarmaydi — qamrov kengaytirilmaydi (qayta ko'rish egasining ishi).

### D2. Legacy UI — spec

men ekranlari men legacy ko'rinishidan qurilgan. Djolis legacy boshqa: glassmorphic uslub (`BackdropFilter`),
tema rangi `RGB(120,46,76)`, `splashscreen.jpg` fon, nav ranglari, `hasOrders` uchun to'q sariq karta,
restyled login. Har eshop ekrani ko'chirilganda mos djolis legacy fayli
(`git show legacy-v1.0.40:lib/screens/...`) ochiladi va joylashuv, ranglar, matnlar undan olinadi.
Eskida umuman bo'lmagan element (men'da keyin qo'shilgan) — foydalanuvchidan so'raladi, variant to'qilmaydi.
`eshop_theme.dart` djolis ranglariga o'tkaziladi.

**Legacy'da o'rni yo'q elementlar — bitta ro'yxat bilan.** Har biri uchun ish to'xtamasligi uchun, 0-bosqichdan
keyin (0.5) men ekranlaridagi djolis legacy'da o'rni yo'q hamma element inventarizatsiya qilinadi va egasiga
**bitta** ro'yxat bo'lib beriladi (har biri: men'da nima, djolis legacy'da eng yaqin joy, nega kerak). Ma'lum
nomzodlar: kompaniya / `loginMethods` qadami, update sahifasi, sessiya tugash sababi (N15), buyurtma timeline'i,
`eshop_payment_result_dialog`, chakana narxlar, QR login, konsignatsiya (djolis legacy'dagi vitrina bloki
`home.dart:224` — `ostVitrina`/`savdoVitrina` summalar bilan — men konsignatsiyasida summa yo'q, shuning uchun
"o'rni bor" deb hisoblanmaydi). *Jarayon — mening qarorim.*

**Valyuta yorlig'i.** djolis legacy summa yonida `у.е` yozadi (`home.dart:404`, `cart_page.dart:570`) — bu USD.
Egasining qoidasi bo'yicha USD ekranda ko'rsatilmaydi (na `$`, na "so'm"), shuning uchun `у.е` ham yo'qoladi;
`kHiddenCurrencies = {'USD'}` o'zgarmaydi. `AED`, `UZS` ko'rsatiladi.

### D3. Yashiriladigan funksiyalar

| N | Funksiya | Sabab |
|---|---|---|
| N5 | **Mijoz rejimi** (`login-mijoz`, `mijoz_screens/*` — 9 fayl, `mijozMode`, `mijoz_*` prefs) va **mijozning Ipak Yo'li to'lovi** (`4105712`) | API'da oxirgi mijoz ilovasi (5-bosqich), to'lovi (4-bosqich) qurilmagan, sanasi yo'q (men Q135). Egasi qarori 2026-12-01 |
| N4 | Mijozlardan buyurtmalar (`orders_from_clients`), `payInfo`, Telegram chek | 3-bosqich (`endCustomerId`) qurilmagan; bot tokeni ilovaga qaytmaydi (Q90.3) |
| N3 | Dashboard foyda bloki (`dashboard_page.dart:427-571`, `8f80e60`) | Mijozlar buyurtmalaridan hisoblanadi — mijoz rejimisiz ma'nosiz. *Mening qarorim* |
| N2, N7, N10, N12 | Aksiyalar, minimal chakana narx, akkaunt o'chirish (info dialog qoladi), video bildirishnoma | men bilan bir xil |

men'da qaytgan N8 (25-sana qoidasi, `CREDIT_CLOSED_FOR_PERIOD`; djolis legacy'da ham bor —
`send_ord_page.dart:1277`) va N11 (`warehouseName`) men'dagidek **qoladi**. *Mening qarorim.*

Login ekranidagi "mijoz sifatida kirish" tugmasi (`login_page.dart:194-210`) olib tashlanadi.

### D4. Saqlanadigan djolis'ga xos narsalar

- **Mijozlar ro'yxati** — kosmetolog boshqaradi: men'ning `eshop_clients_page` (`/end-customers` CRUD,
  `/end-customers/limit` "3 / 5", `/retail-prices`) + djolis'dagi **qidiruv** (nom yoki telefon) va id bo'yicha
  kamayish tartibi (`clients_page.dart:57-92, 450`). `mijoz-qr` ekvivalenti API'da yo'q — QR tugmasi yo'qoladi.
- **Brending:** Firebase `djolis-e6ae6` (`firebase_options.dart` djolis'niki qoladi), ilova nomi "Djolis",
  AppMetrica va Maps kalitlari, QR rasmlar `qr_google_djolis.jpg` / `qr_djolis_appstore.jpg`.

### D5. Djolis'ga xos legacy qatlam

`core/bank_result.dart`, `core/payment_message.dart` va ularning testlari legacy Ipak Yo'li javoblarini
(`:3199`, HTTP 500 tanasi, `isPaidNotSaved`) talqin qiladi — yangi API'da bu kodlar yo'q. Legacy to'lov
ekranlari bilan **birga o'chadi**. men'da o'rnini `eshop_payment_result_dialog.dart` (paid / failed / pending)
bosadi. `lang/*.json` dagi `pay_err_*` va boshqa 16 ta yangi kalit qayta ko'rib chiqiladi: men ekranlari
ishlatadiganlari qoladi.

`core/safe_log.dart` (`maskPan`, `maskSensitive`) — men'ning ilovada karta kiritish ekrani
(`eshop_card_payment_page`) va `/cards` kitobi PAN bilan ishlaydi. Agar men'da PAN log'ga tushadigan joy
bo'lsa, `safe_log` qoladi va o'sha joyga ulanadi; bo'lmasa o'chadi. *Builder qaroriga qoldirildi.*

### D6. Versiya va store

- Yangi build **`1.0.41+41`**. `1.1.0` emas: eski build'lar `min_version` ni patch raqami sifatida o'qiydi.
- `X-App-Version: 1.0.41+41`.
- `update_gate.dart` `storeUrl()` va boshqa hamma store havolalari djolis'niki:
  Play `uz.merasoft.flutter_djolis`; App Store `https://apps.apple.com/app/id6736938912`. App Store lookup
  (2026-12-01, UZ/AE storefront): `id6736938912` = "Djolis", bundle `uz.merasoft.flutterDjolis`, versiya `1.0.35`;
  men'niki `id6756433895` ("Djolis Men"). Men spec sarlavhasidagi yozuv xato edi. `/us/` storefront'da ilova yo'q —
  havola mamlakatsiz.
- VIP `+998977406675` (men `mysettings.dart`, Q127) qoladi — djolis legacy'da ham shu raqam uchun karta to'lovi
  yashirilgan. Skrinshot ro'yxati (`home.dart:2149`) men'dagidek (N9: `no_screenshot` faqat karta ekranlarida).

---

## 4. Arxitektura

men bilan bir xil (men spec §3–§4): `core/` (api_client, api_config, session, secure_store, update_gate,
app_version, currency, parsing, money_input, catalog_store, cart_store, prefs_migration, eshop_runtime),
`api/` (11 fayl), `models/`, `screens/eshop/` (21 ekran), `provider` qoladi.

Qoidalar o'zgarmaydi: 401 single-flight refresh, global gate'lar (`426`, `ESHOP_DISABLED`,
`ESHOP_UNKNOWN_TENANT`, `429`, `ESHOP_SESSION_ENDED`), Problem JSON, `errorCode`/`businessRule` bo'yicha
shoxlanish, `detail` ekranga chiqmaydi, pul `num.parse`, `LocalDateTime` Toshkent devor-soati,
`clientRequestId` hayot sikli, `currencyLabel()` + `kHiddenCurrencies = {'USD'}`.

**`prefs_migration`:** men'ning 32 kaliti djolis legacy kalitlari bilan solishtiriladi (djolis'da qo'shimcha
kalit bo'lsa qo'shiladi). Saqlanadi: `theme`, `language`, `locale_*`. Eski `cartList` majburan tozalanadi.

**Paketlar:** men `pubspec.yaml` (`3c483bf`) bilan tenglashtiriladi: `flutter_secure_storage`,
`mobile_scanner` qo'shiladi; `sqflite` + `dependency_overrides` va legacy'ga xos paketlar o'chadi.

**iOS:** men'dagi UIScene o'zgarishi (`Info.plist` `UIApplicationSceneManifest` + `FlutterSceneDelegate`,
`AppDelegate.swift` da `pluginRegistrant = PluginRegistrant()`, deployment target 15) — djolis ishga
tushishda `_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption` da yiqilsa ko'chiriladi.
`NSCameraUsageDescription` (QR login) qo'shiladi. `pod install` faqat `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8`.
NSE va RunnerTests bundle id'lari (`flutterUrgSagban`) tegilmaydi.

---

## 5. Mijoz rejimi bo'yicha yakuniy holat

Legacy'da mijoz o'zi kiradi (`login-mijoz`), katalog ko'radi, buyurtma beradi, xaritada manzil belgilaydi,
o'z buyurtmalarini ko'radi va (`4105712` dan) Ipak Yo'li kartasi bilan to'laydi. Yangi build'da bularning
hammasi yo'q. Cutover'dan keyin mijoz ilovani ochsa — oddiy login ekrani (kosmetolog uchun).
Backend 3–5-bosqichlarni qursa, bu alohida loyiha bo'ladi.

**Ochiq:** legacy'da mijoz sifatida kirgan qurilmalarda yangi build birinchi ochilganda nima ko'rsatiladi —
`prefs_migration` `mijozMode` ni o'chiradi va login ekrani chiqadi. Mijozlarga oldindan xabar berish —
egasining ishi.

---

## 6. Ko'chirish bosqichlari

Har qadamdan keyin ilova kompilyatsiya bo'ladi va ishlaydi.

| № | Qadam | Qamrov |
|---|---|---|
| 0 | Poydevor | men `core/`, `api/`, `models/`, `test/` nusxasi; `api_config` djolis tenantlari; paketlar; testlar o'tadi |
| 1 | Login + kompaniya | `eshop_login_page` (+ QR), djolis login ko'rinishi; mijoz tugmasi va `login-mijoz` o'chadi |
| 2 | Katalog + mahsulot | `eshop_catalog_page`, `eshop_product_page` ← djolis `home.dart`, `detail_page.dart` ko'rinishi |
| 3 | Savat + checkout | `eshop_cart_page`, `eshop_checkout_page` ← `cart_page.dart`, `send_ord_page.dart` |
| 4 | Buyurtmalar | `eshop_orders_page` ← `orders.dart` |
| 5 | Dashboard | `eshop_dashboard_page` ← `dashboard_page.dart` (foyda bloki yo'q, N3) |
| 6 | To'lovlar | `eshop_payment_page`, `eshop_card_payment_page`, `eshop_card_book_page`, `eshop_cash_qr_page` ← `pay_by_bank_card.dart`, `bank_cards_page.dart`, `pay_qr.dart` |
| 7 | Bildirishnoma + stories + chat | `eshop_notifications_page`, `eshop_chat_page` ← `firebase_notification_page.dart`, `my_chat_page.dart` |
| 8 | Profil + mijozlar | `eshop_profile_page`, `eshop_clients_page` (+ qidiruv) ← `profile_page.dart`, `clients_page.dart` |
| 9 | Tozalash | legacy ekranlar, `services/data_service.dart`, `mijoz_screens/*`, `core/db.dart`, `bank_result`/`payment_message`, legacy modellar, paketlar; proxy tekshiruvi |

men'da v1 dan keyin qo'shilgan ekranlar (konsignatsiya, naqd QR, karta kitobi) — djolis legacy'da o'rni
bo'lsa va tenant'da yoqilgan bo'lsa olinadi; legacy'da o'rni bo'lmasa egasidan so'raladi.

---

## 7. Testlar

men'ning `test/` to'plami ko'chiriladi va o'tishi kerak. Qo'shimcha: `api_config_test` djolis tenantlari
uchun, `prefs_migration_test` djolis kalitlari uchun, mijozlar qidiruvi uchun sof funksiya testi.
djolis'dagi `test/core/bank_result_test.dart` D5 bilan birga o'chadi; `sensitive_test.dart` `safe_log`
qolsa qoladi.

---

## 8. Cutover

men bilan bir xil mexanika, djolis raqamlari bilan:

1. `1.0.41+41` ikki store'da tasdiqlanadi. iOS phased release o'chiriladi, Play staged rollout.
2. **Faqat UZ** legacy serveri `:3143` da `getall.settings.min_version = 41` → eski build'lar update
   ekraniga o'tadi (`home.dart:184`, `mijoz_home_page.dart:174`). Bu legacy kill-switch — cutover uchun
   yangi release kerak emas. Uni qaytarish faqat **rollback** uchun.
   **`:3147` (Dubai) da `min_version` qo'yilmaydi** — mavjud Dubai mijozlari eski build'da ishlashda davom
   etadi, Dubai legacy serveri yoqiq qoladi.
   *Ma'lum xavf (egasi qabul qilgan):* store'dan ilovani qayta o'rnatgan yoki yangi qurilmaga o'tgan Dubai
   mijozi `1.0.41` ni oladi va kira olmaydi. Eski build'da Play/App Store avto-update'i ham ularni `1.0.41`
   ga o'tkazadi — buni egasi bilan reliz oldidan aniqlash kerak (§10).
3. `/eshop` da `minAppVersion` faqat ikkala store yangi build'ni bergandan keyin, sanasi oldindan
   aytilib ko'tariladi (men Q181). `426` har `/eshop/**` da, jumladan `auth/refresh` da qattiq gate.

Firebase Remote Config `maintenance` men'da qurilmagan — bu yerda ham yo'q.

---

## 9. Verifikatsiya

- `fvm flutter test` — hammasi o'tadi; `fvm flutter analyze` — yangi ogohlantirish yo'q.
- iOS simulator va Android'da qo'lda: login → katalog → savat → buyurtma → to'lov (test akkaunt bilan).
- Proxy: hech bir so'rov `212.109.199.213`, `176.96.241.199`, `37.230.115.134`, `api.telegram.org` ga ketmaydi.
- Har bosqich uchun "yozildi" va "tekshirildi" alohida.

Tokensiz faqat `/eshop/auth/company` tekshiriladi; haqiqiy tekshiruv test akkaunt va yoqilgan eshop'dan keyin.

---

## 10. Ochiq bog'liqliklar

`BACKEND_QUESTIONS.md` da yoziladi (men formatida).

| Nima | Kim | Nimani bloklaydi |
|---|---|---|
| `djolis` tenantini tasdiqlash va eshop'ni yoqish | backend | Har qanday haqiqiy tekshiruv |
| `dubai` — Djolis Dubai'mi, yoqiladimi | backend | Keyingi Dubai build'i (1.0.41 ni bloklamaydi) |
| Store avto-update Dubai mijozlarini `1.0.41` ga o'tkazishi | egasi | Reliz (Dubai mijozlari kirolmay qolishi) |
| Test akkaunt(lar) | backend | Qo'lda tekshiruv |
| Legacy parollar importi | backend | Cutover'da login |
| `loginMethods`, `payment-providers`, `cashbackCurrency`, `cardApi`, cash-QR `mode`, end-customers yoqilganmi | backend / ofis | 1, 6, 8-bosqich |
| Legacy → ERP mahsulot/mijoz ma'lumotlari | backend | Katalog |
| men'da keyin qo'shilgan ekranlar (konsignatsiya, naqd QR, karta kitobi) | egasi | 6-bosqich |
| Cutover sanasi, legacy `min_version` kim qo'yadi | egasi + backend | Reliz |
| iOS push: UIScene (`FlutterSceneDelegate` + `pluginRegistrant`) bilan `firebase_messaging 16.0.4` APNs'ga deyarli aniq ro'yxatdan o'tmaydi (plagin didFinishLaunching observer'i plagin ro'yxatdan o'tganda qo'shiladi, UIScene'da bu launch'dan keyin) → APNs token yo'q, `Utils.getToken()` bo'sh qaytadi. Reliz oldidan jismoniy iPhone'da tekshirilsin (login'dan keyin `getAPNSToken` null emas, test push keladi). Yechimlar: native AppDelegate'da `registerForRemoteNotifications` + tokenni `Messaging.apnsToken` ga uzatish, yoki Flutter >=3.38 + firebase_messaging >=16.1 | mobil jamoa | Reliz |

Push'ning Dart tomoni (`initNotifications`, background handler): `2026-12-01-no-legacy-elements.md` dagi R20.

---

## 11. Builder'ga qoldirilgan

- Fayllarni qaysi tartibda va qanday commit'larda ko'chirish (reja yozilganda).
- `safe_log.dart` qolishi (D5).
- Legacy ekran ↔ eshop ekran mosligida mayda joylashuv qarorlari, agar legacy'da aniq javob bo'lsa.
