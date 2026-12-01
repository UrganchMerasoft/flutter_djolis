# Poydevor (0 va 0.5-bosqich) — implementatsiya rejasi

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** djolis'ni men'ning `/eshop` qatlamiga o'tkazish: legacy kod o'rniga men `3c483bf` dagi `lib/`, `test/`,
`lang/` keladi, djolis tenanti, brendi va versiyasi sozlanadi, iOS/Android yig'iladi va login ekranigacha ochiladi.
Oxirida — legacy'da o'rni yo'q elementlar ro'yxati egasiga.

**Architecture:** Spec §6 bosqichlari tartibi o'zgaradi (spec §11 buni builder'ga qoldirgan): men ekranlari
**birdaniga** olinadi va legacy servis qatlami 0-bosqichdayoq o'chadi — "bitta kod yo'li" birinchi kundan.
1–8-bosqichlar (keyingi rejalar) men ekranlarini djolis legacy ko'rinishiga moslaydi; legacy UI manbai —
`legacy-v1.0.40` tegi. Bu rejada UI ga tegilmaydi (faqat QR rasm yo'llari).

**Tech Stack:** Flutter 3.35.7 (fvm, `.fvmrc`) · `provider` · `http` · `flutter_secure_storage` · `mobile_scanner` ·
`shared_preferences` · `flutter_test`, `fake_async`

**Spec:** `docs/superpowers/specs/2026-12-01-eshop-migration-design.md`
(farqlar xaritasi: `docs/superpowers/specs/2026-12-01-djolis-diff-map.md`)

**Ish joyi:** native worktree `worktree-eshop-migration`, `legacy-v1.0.40` tegidan. Hamma buyruqlar worktree
ildizida. Namuna repo: `/Users/user/development/flutter_djolis_men` ,
**faqat o'qish**, faqat `3c483bf` commit'idan (`git archive`) — men'ning commit qilinmagan o'zgarishlari olinmaydi.

## Global Constraints

- Versiya: `version: 1.0.41+41`. `1.1.0` emas (legacy `intVersion` faqat patch raqamini o'qiydi).
- `X-App-Version` = `1.0.41+41`.
- `ApiConfig.tenantUz = 'djolis'`, `ApiConfig.tenantDubai = ''` (faqat UZ cutover, egasi qarori 2026-12-01).
- Base URL: `https://api.inwens.djolis.com`.
- Store: iOS `https://apps.apple.com/app/id6736938912` (Djolis, bundle `uz.merasoft.flutterDjolis` — App Store
  lookup, UZ/AE storefront, 2026-12-01; `/us/` storefront'da ilova yo'q, shuning uchun mamlakatsiz havola),
  Android `https://play.google.com/store/apps/details?id=uz.merasoft.flutter_djolis`.
- Firebase: djolis `lib/firebase_options.dart` (loyiha `djolis-e6ae6`) saqlanadi; `Firebase.initializeApp` **nomsiz**
  (djolis legacy `main.dart:54` dagidek), men'ning `name: "djolismen"` olinmaydi.
- Paket nomi `flutter_djolis`; `package:flutter_djolis_men/` importi qolmaydi.
- Ekranda `USD` yo'q (`kHiddenCurrencies = {'USD'}`), cho'chqa ikonkasi yo'q — men kodida allaqachon shunday, o'zgartirilmaydi.
- `lib/` da legacy hostlar yo'q: `212.109.199.213`, `176.96.241.199`, `37.230.115.134`, `api.telegram.org`.
- VIP akkaunt `+998977406675` (men `mysettings.dart`, Q127) qoladi — djolis legacy'da ham shu raqam uchun karta
  to'lovi yashirilgan (`legacy-v1.0.40:lib/screens/home/profile_page/profile_page.dart:812`).
- `pod install` faqat `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` bilan.
- NSE va RunnerTests bundle id'lariga (`uz.merasoft.flutterUrgSagban.*`) tegilmaydi.

## Review Focus

1. **Legacy qurilmadan birinchi ishga tushish** — `mijozMode=true`, `token`, `cartList`, `serverUrl` bilan qolgan
   prefs: ilova yiqilmasdan login ekranini ochishi, savat bo'sh bo'lishi kerak (Task 3).
2. **`+971` raqam** — so'rov ketmasdan "noto'g'ri raqam"; `+998` djolis tenantiga ketadi (Task 2).
3. **`ESHOP_DISABLED` holati** — `djolis` hozir `403` beradi; login ekrani "do'kon yopiq" ni ko'rsatishi, crash
   yoki cheksiz yuklanish emas (Task 5, qo'lda).
4. **iOS ishga tushishi** — UIScene bo'lmasa Xcode 27 SDK build'i ochilishda yiqiladi (Task 4).
5. **Package rename qoldig'i** — bitta `flutter_djolis_men` importi qolsa analyze o'tmaydi; asset yo'li qolsa
   runtime'da rasm chiqmaydi (Task 1, 2 dagi grep'lar).

---

## Fayl tuzilishi

| Nima | Qayerdan | Izoh |
|---|---|---|
| `lib/**` | men `3c483bf` | djolis `lib/` to'liq almashtiriladi; faqat `lib/firebase_options.dart` djolis'niki |
| `test/**` | men `3c483bf` | djolis `test/core/bank_result_test.dart`, `sensitive_test.dart` o'chadi (spec D5) |
| `lang/{uz,ru,en,ar}.json` | men `3c483bf` | djolis'dagi 16 ta qo'shimcha kalit o'chirilgan kodga tegishli; 2 farqli qiymat (`accepted` — djolis'da xato yozilgan, `cashback_warning` — yangi API qoidasi) men'niki |
| `pubspec.yaml` | djolis + men bog'liqliklari | `name`, `description`, `version`, `assets`, ikonka sozlamalari djolis'niki |
| `ios/Runner/Info.plist`, `ios/Runner/AppDelegate.swift`, `ios/Flutter/AppFrameworkInfo.plist`, `ios/Podfile`, `project.pbxproj` | men diff'i bo'yicha qo'lda | UIScene, kamera, target 15 |
| `android/app/src/main/AndroidManifest.xml` | men diff'i bo'yicha | `CAMERA` + `uses-feature required=false`; boshqa Android sozlamalari djolis'da allaqachon yangi (AGP 8.9.3, SDK 36) |

`lib/core/safe_log.dart` (spec D5, builder qarori): **o'chadi** — men kodi PAN ni log qilmaydi (Task 1, 6-qadamda grep bilan tasdiqlanadi).

---

### Task 1: men qatlamini import qilish

**Files:**
- Delete: `lib/**` (`lib/firebase_options.dart` dan tashqari), `test/**`
- Create: men `3c483bf` dagi `lib/**` (firebase_options'siz), `test/**`, `lang/*.json`
- Modify: `pubspec.yaml`, `lib/main.dart` (Firebase init)

**Interfaces:**
- Produces: men'ning hamma public API'si `package:flutter_djolis/...` ostida — `ApiConfig`, `tenantForPhone(String) -> String?`,
  `storeUrl({TargetPlatform? platform}) -> String`, `migrateLegacyPrefs(SharedPreferences) -> Future<void>`,
  `MySettings.isVipAccount`, `Eshop.instance(...)`.

- [ ] **Step 1: Legacy'ni o'chirib, men'ni yozish**

```bash
cp lib/firebase_options.dart /tmp/djolis_firebase_options.dart
git rm -r -q lib test
git -C /Users/user/development/flutter_djolis_men archive 3c483bf lib test lang | tar -x
cp /tmp/djolis_firebase_options.dart lib/firebase_options.dart
```

- [ ] **Step 2: Package nomini almashtirish**

```bash
grep -rl 'package:flutter_djolis_men/' lib test | xargs sed -i '' 's#package:flutter_djolis_men/#package:flutter_djolis/#g'
grep -rn 'flutter_djolis_men' lib test
```
Expected: oxirgi buyruq faqat `lib/core/update_gate.dart` dagi Play havolasini ko'rsatadi (Task 2 da o'zgaradi).

- [ ] **Step 3: `pubspec.yaml`**

djolis `pubspec.yaml` saqlanadi va men `3c483bf` bilan farqi (2026-12-01 dagi `diff`) shu to'rtta qo'shimcha bilan
yopiladi: `dependencies` ga `flutter_secure_storage: ^10.3.4`, `mobile_scanner: ^7.5.0`; `dev_dependencies` ga
`fake_async: ^1.3.3`, `shared_preferences_platform_interface: ^2.4.1`. men `lib/` `sqflite` ni import qilmaydi,
shuning uchun djolis'dagi `dependency_overrides: sqflite` bloki o'chiriladi va `sqflite` `dependencies` ga
qo'shilmaydi. `version` bu taskda `1.0.40+40` qoladi.

```bash
fvm flutter pub get
```
Expected: xatosiz.

- [ ] **Step 4: Firebase init**

`lib/main.dart` dagi `if(Platform.isIOS) { …name: "djolismen"… } else { … }` bloki bitta qatorga almashadi:
`await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);`

- [ ] **Step 5: Analyze va testlar**

```bash
fvm flutter analyze
fvm flutter test
```
Expected: analyze — `error` yo'q (men'da bor `info`/`warning` lar qabul qilinadi, sonini commit xabariga yozing);
test — hammasi o'tadi (tenant hali `men`, testlar shunga mos).

- [ ] **Step 6: `safe_log` va legacy qoldig'i tekshiruvi**

```bash
grep -rnE "212\.109\.199\.213|176\.96\.241\.199|37\.230\.115\.134|api\.telegram\.org" lib
grep -rnE "print\(.*(pan|Pan|cardNumber)" lib
```
Expected: ikkalasi bo'sh.

- [ ] **Step 7: Commit**

```bash
git add -A lib test lang pubspec.yaml pubspec.lock
git commit -m "men /eshop qatlami ko'chirildi (3c483bf), legacy kod o'chirildi"
```

---

### Task 2: djolis tenanti va brendi

**Files:**
- Modify: `lib/core/api_config.dart:8`, `lib/core/update_gate.dart:56-67`, `lib/screens/eshop/eshop_profile_page.dart:343,354`
- Modify: `test/core/api_config_test.dart`, `test/core/update_gate_test.dart`, testlardagi `'men'` literallari
- Modify: `pubspec.yaml` (`version`), `test/core/app_version_test.dart` (agar versiya literali bo'lsa)

**Interfaces:**
- Consumes: Task 1 dagi `tenantForPhone`, `storeUrl`, `ApiConfig`.
- Produces: `ApiConfig.tenantUz == 'djolis'`, `ApiConfig.tenantDubai == ''`.

- [ ] **Step 1: Testlarni djolis qiymatlariga o'tkazish (qizil)**

Testlardagi `'men'` tenant literali `'djolis'` ga (`grep -rln "'men'" test | xargs sed -i '' "s/'men'/'djolis'/g"`;
keyin `git diff test` ni ko'zdan kechiring — tenant bo'lmagan `'men'` bo'lsa qaytaring). Qo'shiladi / o'zgaradi:

```dart
// test/core/api_config_test.dart
test('+998 djolis tenantiga', () {
  expect(tenantForPhone('+998 90 123 45 67'), 'djolis');
});
test('+971 hali qo\'llanmaydi (faqat UZ cutover)', () {
  expect(tenantForPhone('+971 50 123 4567'), isNull);
});

// test/core/update_gate_test.dart
expect(storeUrl(platform: TargetPlatform.iOS), 'https://apps.apple.com/app/id6736938912');
expect(storeUrl(platform: TargetPlatform.android),
    'https://play.google.com/store/apps/details?id=uz.merasoft.flutter_djolis');
```

- [ ] **Step 2: Qizilligini ko'rish**

Run: `fvm flutter test test/core test/api`
Expected: FAIL — `X-Tenant-ID` `men` bo'lib keladi, `storeUrl` men havolasi.

- [ ] **Step 3: Qiymatlar**

`api_config.dart`: `tenantUz = 'djolis'`; `tenantDubai = ''` qoladi, ustidagi izoh: "Dubai — faqat UZ cutover
(egasi qarori 2026-12-01); `dubai` tenanti tasdiqlansa alohida build'da (BACKEND_QUESTIONS Q2)".
`update_gate.dart` `storeUrl()`: Global Constraints dagi ikki havola; izohdagi `qr_djolis_men_*` → djolis rasm nomlari.
`eshop_profile_page.dart`: `qr_djolis_men_google.jpg` → `qr_google_djolis.jpg`, `qr_djolis_men_apple.jpg` → `qr_djolis_appstore.jpg`.
`pubspec.yaml`: `version: 1.0.41+41`.

- [ ] **Step 4: Yashil**

Run: `fvm flutter test` va `grep -rn "qr_djolis_men\|flutter_djolis_men\|id6756433895\|djolismen" lib test`
Expected: hammasi PASS; grep bo'sh.

- [ ] **Step 5: Commit**

```bash
git commit -am "djolis tenanti, store havolalari va 1.0.41+41"
```

---

### Task 3: legacy prefs — djolis qurilmasidan birinchi ishga tushish

**Files:**
- Modify: `test/core/prefs_migration_test.dart`

**Interfaces:**
- Consumes: `migrateLegacyPrefs(SharedPreferences prefs) -> Future<void>` (men, o'zgarmaydi).

djolis legacy ishlatadigan hamma kalit (2026-12-01 da `lib/` dan yig'ilgan: `allowedMijozCount baseName basePhone
botChatId botToken cartList clientAddress clientFio clientId clientName clientPhone curRate deviceType djolisPayType
doNotShowAgain login mainDbId mijozMode mijoz_address mijoz_gps_lat mijoz_gps_lng mijoz_id mijoz_name mijoz_phone
minVersion ordUuid payInfo serverUrl themeName timeOut token vitrinaList`) men'ning `_legacyKeys` ro'yxatida bor;
`theme`, `language`, `locale_en`, `locale_US` saqlanadi. Kod o'zgarmaydi — test buni qotiradi.

- [ ] **Step 1: Test**

```dart
test('djolis legacy mijoz rejimidagi qurilma tozalanadi', () async {
  SharedPreferences.setMockInitialValues({
    'mijozMode': true, 'mijoz_id': '17', 'token': 't', 'serverUrl': 'http://212.109.199.213:3143',
    'cartList': '[{"id":1}]', 'djolisPayType': 'IYB', 'theme': 'dark', 'language': 'uz',
  });
  final prefs = await SharedPreferences.getInstance();
  await migrateLegacyPrefs(prefs);
  expect(prefs.getKeys(), containsAll(<String>['theme', 'language']));
  for (final k in ['mijozMode', 'mijoz_id', 'token', 'serverUrl', 'cartList', 'djolisPayType']) {
    expect(prefs.containsKey(k), isFalse, reason: k);
  }
});
```
(men testidagi schema-versiya kalitini ham `containsAll` ga qo'shing — nomi `prefs_migration.dart` da.)

- [ ] **Step 2: O'tishini ko'rish**

Run: `fvm flutter test test/core/prefs_migration_test.dart`
Expected: PASS (kod o'zgarmagan; FAIL bo'lsa — yetishmagan kalitni `_legacyKeys` ga qo'shing).

- [ ] **Step 3: Commit**

```bash
git commit -am "Legacy djolis prefs (mijoz rejimi) tozalanishi testlandi"
```

---

### Task 4: iOS va Android platformasi

**Files:**
- Modify: `ios/Runner/Info.plist`, `ios/Runner/AppDelegate.swift`, `ios/Flutter/AppFrameworkInfo.plist`, `ios/Podfile`,
  `ios/Runner.xcodeproj/project.pbxproj`, `ios/Podfile.lock`
- Modify: `android/app/src/main/AndroidManifest.xml`

Manba — men diff'i: `git -C /Users/user/development/flutter_djolis_men diff legacy-v1.0.4 3c483bf -- ios/Runner/Info.plist ios/Runner/AppDelegate.swift ios/Flutter/AppFrameworkInfo.plist ios/Podfile android/app/src/main/AndroidManifest.xml`.
Fayllarni nusxalamang (bundle id, nom, ruxsat matnlari djolis'niki) — faqat shu qo'shimchalarni qo'ying.

- [ ] **Step 1: iOS**

`Info.plist`: `NSCameraUsageDescription` (men matni) va `UIApplicationSceneManifest` (men bilan aynan bir xil:
`FlutterSceneDelegate`, storyboard `Main`, `UIApplicationSupportsMultipleScenes=false`).
`AppDelegate.swift`: `GeneratedPluginRegistrant.register(with: self)` → `pluginRegistrant = PluginRegistrant()` va
men'dagi `PluginRegistrant: NSObject, FlutterPluginRegistrant` klassi.
`AppFrameworkInfo.plist` `MinimumOSVersion` `15.0`; `Podfile` post_install'dagi `IPHONEOS_DEPLOYMENT_TARGET` `15.0`;
`project.pbxproj` dagi Runner target'ining `13.0` qiymatlari `15.0` (NSE'ning `17.5` iga tegilmaydi).

```bash
cd ios && LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install && cd ..
fvm flutter build ios --simulator --debug
```
Expected: build muvaffaqiyatli.

- [ ] **Step 2: Android**

`AndroidManifest.xml`: `<uses-permission android:name="android.permission.CAMERA"/>` va
`<uses-feature android:name="android.hardware.camera" android:required="false"/>`.

```bash
fvm flutter build apk --debug
```
Expected: build muvaffaqiyatli.

- [ ] **Step 3: Commit**

```bash
git add ios android
git commit -m "iOS UIScene, kamera ruxsati va iOS 15 (QR login)"
```

---

### Task 5: qo'lda tekshiruv — ilova ochiladi

Kod yo'q. Natija commit xabari emas, `docs/superpowers/plans/2026-12-01-eshop-foundation.md` oxiridagi
"Tekshiruv yozuvi" bo'limiga yoziladi.

- [ ] **Step 1:** iOS simulator: ilova ochiladi, login ekrani chiqadi, `+998…` telefon bilan kirish urinishi —
  server `403 ESHOP_DISABLED` beradi → "do'kon yopiq" ekrani (crash yoki cheksiz spinner emas). Skrinshot.
- [ ] **Step 2:** `+971…` telefon → so'rov ketmasdan "noto'g'ri raqam".
- [ ] **Step 3:** Android emulator'da 1–2-qadamlar.
- [ ] **Step 4:** Legacy build'dan yangilanish: `legacy-v1.0.40` build'ini simulatorga o'rnatib, mijoz rejimida
  kirilgan holatga keltiring (yoki prefs'ni qo'lda yozing), ustidan yangi build — login ekrani, crash yo'q.
- [ ] **Step 5:** Natijani yozib commit: `git commit -am "Poydevor qo'lda tekshirildi"`.

---

### Task 6: legacy'da o'rni yo'q elementlar ro'yxati (0.5)

**Files:**
- Create: `docs/superpowers/specs/2026-12-01-no-legacy-elements.md`

Egasi uchun **bitta** ro'yxat (spec D2). Har men ekrani (`lib/screens/eshop/*.dart`, 21 ta) uchun mos djolis legacy
fayli (`git show legacy-v1.0.40:lib/screens/...`; moslik — spec §6 jadvali) ochiladi va men ekranidagi har ko'rinadigan
element (tugma, blok, dialog, tab, ekran) legacy'da bormi tekshiriladi.

- [ ] **Step 1:** Jadval: `| men ekrani | element | men'da nima qiladi (Q/N) | djolis legacy'da eng yaqin joy yoki "yo'q" | kerakmi (API talab qiladimi) |`.
  Kamida spec D2 dagi nomzodlar: kompaniya / `loginMethods` qadami, update sahifasi, sessiya tugash sababi (N15),
  buyurtma timeline'i, `eshop_payment_result_dialog`, chakana narxlar, QR login, konsignatsiya
  (vitrina `home.dart:224` bilan solishtirib), naqd QR, karta kitobi.
- [ ] **Step 2:** Teskari ro'yxat: djolis legacy'da bor, men ekranlarida yo'q elementlar (yashirilgan N2–N5,
  N7, N10, N12 dan tashqari) — bular 1–8-bosqich rejalarining kirishi.
- [ ] **Step 3:** Commit: `git add docs && git commit -m "Legacy'da o'rni yo'q elementlar ro'yxati"`. Egasiga bitta xabar.

---

## Keyingi rejalar

1–8-bosqichlar (spec §6) — har biri alohida reja, Task 6 dagi egasining javobidan keyin: men ekranini djolis legacy
ko'rinishiga moslash (`eshop_theme.dart` djolis rangi `RGB(120,46,76)`, glassmorphic, `splashscreen.jpg`),
8-bosqichda mijozlar qidiruvi (`legacy-v1.0.40:lib/screens/home/profile_page/clients_page.dart:57-92,450`).
9-bosqich (tozalash) bu rejada qilindi; qolgani — `pubspec.yaml` dagi ishlatilmaydigan paketlar (`teledart`,
`firebase_storage` va b.) — o'sha bosqichlar oxirida.

## Tekshiruv yozuvi

2026-12-01, `c284ac6`, iPhone 17 simulator (Xcode 27.2), `fvm flutter build ios --simulator --debug`.

| # | Tekshiruv | Natija |
|---|---|---|
| 1 | iOS ishga tushishi | ✅ Ochildi, UIScene yiqilishi yo'q. Djolis logosi va foni, pastda `Version: 1.0.41+41` |
| 2 | `/auth/company` (`djolis` → `403 ESHOP_DISABLED`) | ⚠️ Login ekrani ochiladi, ustida "Couldn't load the company info · Retry". Spec §4 (men §4.1) dagi to'liq ekranli "Do'kon yopiq" **emas** — men'ning xatti-harakati, keyingi bosqichda ko'riladi |
| 3 | `+998…` bilan kirish | ✅ So'rov `djolis` tenantiga ketdi, server matni "Eshop o'chirilgan" toast bo'lib chiqdi; crash yoki cheksiz spinner yo'q |
| 4 | `+971…` | ✅ Widget test bilan: `test/screens/eshop_login_page_test.dart:200` — so'rov ketmaydi, "Telefon raqami noto'g'ri"; `test/core/api_config_test.dart:24`. Qo'lda — simulator matn kiritishi belgilarni tashlab yubordi, natija ishonchsiz |
| 5 | Android | ✅ `fvm flutter build apk --debug` o'tadi (Task 4). Emulator bu mashinada sozlanmagan — ishga tushirilmadi |
| 6 | Legacy build ustidan yangilanish | ✅ `prefs_migration_test` bilan (Task 3). Qo'lda takrorlanmadi: `legacy-v1.0.40` da UIScene yo'q, Xcode 27 SDK bilan qurilsa ishga tushishda yiqiladi (men `docs/BUILD_NOTES.md`) |
| 7 | Til | ⚠️ Toza o'rnatishda matnlar inglizcha, til belgisi esa "UZ". Legacy djolis birinchi ochilishdagi tili bilan solishtirish — 1-bosqich (login) rejasida |

Qolgan qo'lda tekshiruv (Android emulator, haqiqiy login → katalog → savat → buyurtma → to'lov) — `djolis` eshop yoqilib, test akkaunt kelgandan keyin (`BACKEND_QUESTIONS.md` Q1, Q3).
