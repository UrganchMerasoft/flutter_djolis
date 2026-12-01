# flutter_djolis → /eshop: farqlar xaritasi

**Sana:** 2026-12-01 · **Solishtirildi:** men `legacy-v1.0.4` ↔ djolis working tree (commit qilinmaganlar bilan)
**Natija:** 43 fayl farqli + 4 fayl faqat djolis'da (+1536/−717). Yarmidan ko'pi faqat `flutter_djolis_men` → `flutter_djolis` import almashinuvi.

## Jonli server (tokensiz, 2026-12-01)

`GET /eshop/auth/company`:

| `X-Tenant-ID` | Javob |
|---|---|
| `men` | `200`, `loginMethods: ["PASSWORD"]` |
| `djolis` | `403 ESHOP_DISABLED` — tenant **bor**, eshop o'chiq |
| `dubai` | `403 ESHOP_DISABLED` — tenant **bor**, eshop o'chiq |
| `main` | `403 ESHOP_DISABLED` — tenant bor |
| boshqa nomlar | `400 ESHOP_UNKNOWN_TENANT` |

`POST /eshop/auth/login` (`djolis`) → `403 ESHOP_DISABLED`.

## Xarita

Ustunlar: legacy'da nima bor → men'da /eshop'da qanday hal qilingan → djolis'da nima qilish kerak → backend savoli.

| # | Xususiyat | Legacy djolis | men /eshop | djolis rejasi | Backend savoli |
|---|---|---|---|---|---|
| 1 | Server / tenant | UZ `:3143`, Dubai `:3147` (`login_page.dart:40-52`); men legacy UZ `:3148` | `ApiConfig.tenantUz='men'`, `tenantDubai=''` → `+971` "Invalid number" (N1) | `tenantUz='djolis'`(?), `tenantDubai='dubai'`(?) — kod tayyor, faqat config | Tenant id'larni tasdiqlash; eshop'ni yoqish; `dubai` aynan Djolis Dubai'mi |
| 2 | Login | `/api-djolis/login {phone, code}` | `/auth/company` → `loginMethods`, parol; QR login | men'dan nusxa | Bu tenantlarda `loginMethods`; legacy parollar importi (men Q6) |
| 3 | **Mijoz rejimi** (mijoz o'zi kiradi) | `login-mijoz`, 8 ta `mijoz_screens/*`, `mijozMode` prefs; katalog, savat, buyurtma, xarita, o'z buyurtmalari | **O'chirilgan** (N5). API: oxirgi mijoz ilovasi `/eshop/end-customer/**` — 5-bosqich, **qurilmagan, sanasi yo'q** (Q135) | **Ochiq qaror** | 5-bosqich sanasi; djolis uchun ustuvorlik |
| 4 | **Mijozning Ipak Yo'li to'lovi** (commit `4105712`) | `:3199/api-djolis-mijoz/new-ipak(-sms)`, `mijoz-cards-*`, `send-mijoz-order` | Yo'q — 4-bosqich (oxirgi mijozning karta to'lovi) qurilmagan | 3-qatorga bog'liq | 4-bosqich sanasi |
| 5 | Mijozlar ro'yxati (kosmetolog boshqaradi) | `mijoz-get/add/edit/qr`, qidiruv (djolis'ga xos) | `/end-customers` CRUD, `/end-customers/limit` (N6), `/retail-prices`; `mijoz-qr` ekvivalenti yo'q | men'dan + djolis qidiruvi (legacy UI) | — |
| 6 | Mijozlardan buyurtmalar, `payInfo`, Telegram chek | `get-mijoz-orders`, `set-pay-info`, `api.telegram.org` | O'chirilgan (N4); 3-bosqich (`endCustomerId`) qurilmagan | 3-qatorga bog'liq | 3-bosqich sanasi |
| 7 | Kosmetolog karta to'lovi (IYB) | `:3199/api-djolis/new-ipak(-sms)`, ilova PAN/expiry yuboradi, `cards-*` | `payment-providers` → `IPAK_YULI`; `/online-payments/card` + confirm (ilovada karta + SMS), `/cards` kitobi, bank sahifasi | men'dan | `djolis` da `payment-providers` nima qaytaradi |
| 8 | `bank_result.dart` / `payment_message.dart` / `safe_log.dart` (djolis'ga xos, commit qilinmagan) | HTTP 500 tanasini o'qish, `isPaidNotSaved`, «start_over», PAN maskalash | Ekvivalent: status modellari + `eshop_payment_result_dialog.dart` (paid/failed/pending). Legacy javob kodlari yangi API'da yo'q | Ko'chmaydi — legacy bilan birga o'chadi. `lang` dagi `pay_err_*` kalitlari qayta ko'rib chiqiladi | — |
| 9 | Dubai to'lovi (N-Genius) | `/new-ngenius`, `/new-ngenius-uz`, `/new-ngenius-check`; `dubai_uz_payment.dart` **o'lik kod** (import yo'q) | API'da `NGENIUS` provider bor, men'da ishlatilmagan (tenant yo'q) | Tenant ochilsa men'ning bank sahifasi oqimi | `dubai` da providers; AED |
| 10 | Valyuta | Telefon prefiksidan: `у.е` / `AED` (`home.dart:404`, `cart_page.dart:570`) | Server `currencyId`; `currencyLabel()`, `kHiddenCurrencies={'USD'}` | men'dan; AED ko'rsatiladi | `cashbackCurrency` |
| 11 | Keshbek | `send_ord_page.dart:543`, `detail_page.dart:460` | `cashbackPercent` katalogda; `men` da `cashbackCurrency` yo'q → o'chiq | men'dan | `djolis` da `cashbackCurrency` va ERP foizlari |
| 12 | Foyda bloki (dashboard) | `dashboard_page.dart:427-571`, `allowedMijozCount` ga bog'liq | Yashirilgan (N3) | Legacy UI — spec; API'da ma'lumot bormi tekshiriladi | Kerak bo'lsa |
| 13 | Kill switch | `getall.min_version > intVersion` (patch) | Olib tashlangan; `426` gate + `UpdateGate`; RC/maintenance **qurilmagan** | men'dan; build `1.0.41+41` | `djolis` uchun `minAppVersion` keyinroq |
| 14 | Store havolalari | `id6736938912` (`home.dart:204`, `mijoz_home_page.dart:194`) — men spec'da bu **men'ning** App Store ID si | `update_gate.dart:70` `storeUrl()` | `id6736938912` haqiqatan Djolis'niki (App Store lookup 2026-12-01); havola mamlakatsiz | — |
| 15 | Hard-code telefonlar | `+998977406675` (login header, QR, VIP), skrinshot ro'yxati `home.dart:2149` | VIP qoidasi qaytgan (Q127) | Djolis uchun ro'yxatni aniqlash | — |
| 16 | Brending | Firebase `djolis-e6ae6`, tema `RGB(120,46,76)`, `splashscreen.jpg`, QR rasmlar | — | Saqlanadi; `eshop_theme.dart` djolis rangiga | — |
| 17 | Kosmetik UI farqlari | dashboard/detail/cart/home/login restyle (glassmorphic) | eshop ekranlari men legacy UI'sidan | **Djolis legacy UI — spec**, men ekranlari djolis ko'rinishiga moslanadi | — |
| 18 | iOS | NSE va RunnerTests bundle eski `flutterUrgSagban` | UIScene `Info.plist` + `PluginRegistrant`, target 15 | Kerak bo'lsa men'dan | — |

## Commit qilinmagan o'zgarishlardagi xatolar

- `mijoz_send_ord_page.dart:561`, `:623` — `"summ": 1000` test qiymati, haqiqiy `settings.itogSumm.round()` izohda.
- `mijoz_bank_cards_page.dart:426-427` — `"mijoz_id": settings, "clientId": settings` (`MySettings` obyekti) → `jsonEncode` xato tashlaydi, kartani o'chirish ishlamaydi.
