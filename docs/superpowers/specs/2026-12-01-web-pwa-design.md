# Djolis — web PWA (`cpuapp.djolis.com`): qisqa dizayn

**Sana:** 2026-12-01 · **Holat:** tasdiqlangan (egasi domenni berdi: `https://cpuapp.djolis.com`)

## Nima va nega

`menapp`, `moisapp`, `stomapp` kabi djolis ham brauzerda ochiladigan, iPhone'da "Uy ekraniga qo'shish"
mumkin bo'lgan statik web ilova bo'ladi. Ma'lumot o'sha `https://api.inwens.djolis.com` dan. Server tomonda
faqat nginx statik fayllarni beradi.

**Maqsad emas:** webda push (Firebase ishga tushirilmaydi), offline rejim, AppMetrica, skrinshot bloki.
**Anti-maqsad:** yangi versiya telefonlarga yetib bormasligi (uzoq kesh / service worker); mobil ilova
xatti-harakatining o'zgarishi.

## Yondashuvlar

| | Natija |
|---|---|
| **A. men'dagi web ishini ko'chirish** (tanlandi) | djolis kodi men `3c483bf` bilan bir xil; men'ning `menapp` uchun qilgan `kIsWeb` himoyalari (main, utils, login push, orders PDF, card book/payment skrinshot, QR kamera xatosi, `update_gate`) va `web_safe_area` aynan shu fayllarga tushadi. men'da bu ish **commit qilinmagan** — manba sifatida men working tree diff'i o'qiladi, men repo'siga tegilmaydi |
| B. dental `f45efdb` dan | dental men'dan uzoqlashgan (`eshop_root`, `eshop_push_service`), kod qismlari djolis fayllariga to'g'ri kelmaydi. Faqat `deploy/` qo'llanmasi va nginx konfiguratsiyasi undan olinadi (gzip va `no-cache` bilan — `menapp` da ular yo'q) |
| C. noldan | ish takrorlanadi |

## Dizayn

- **Kod:** men working tree diff'idagi `lib/` o'zgarishlari + `lib/core/web_safe_area{,_stub,_web}.dart` +
  `test/core/web_safe_area_test.dart` + lang kaliti `qr_login_camera_failed_web` (4 til) + pubspec `web: ^1.1.1`.
  Mobil yo'l o'zgarmaydi (hamma joyda `kIsWeb` sharti).
- **`web/`:** `index.html`, `manifest.json` — nom "Djolis", tavsif "Djolis — buyurtma berish", `theme_color` /
  fon `#782E4C` (login foni, legacy `RGB(120,46,76)`), `apple-mobile-web-app-*`, `viewport-fit=cover`.
  Ikonkalar djolis'ning App Store ikonkasidan (`ios/Runner/Assets.xcassets/AppIcon.appiconset/1024.png`):
  `favicon.png` 32, `Icon-192/512`, `Icon-maskable-192/512`, `apple-touch-icon.png` 180.
- **Build:** `tool/build_web.sh` → `fvm flutter build web --release --pwa-strategy=none --no-wasm-dry-run` →
  `build/cpuapp-web.zip` (ildizda `index.html`).
- **Joylash:** `deploy/README.md` va `deploy/nginx/cpuapp.djolis.com.conf` — dental nusxasi, domen va papka
  `cpuapp`. gzip, `Cache-Control: no-cache`, SPA `try_files`, HTTPS (kamera uchun).

## Tekshirilgan (2026-12-01)

- CORS: `OPTIONS /eshop/auth/login` `Origin: https://cpuapp.djolis.com` → `200`, `Access-Control-Allow-Origin`
  shu domen, kerakli headerlar ruxsat etilgan.
- DNS: `cpuapp.djolis.com` → `157.90.231.249`.

## Builder'ga qoldirilgan

Ikonka generatsiyasi usuli (`sips`), `index.html` dagi izohlar matni.
Ochiq: serverga joylash (DNS bor; SSL va nginx — backendchi), `djolis` eshop hali `403` (mobil bilan bir xil).
