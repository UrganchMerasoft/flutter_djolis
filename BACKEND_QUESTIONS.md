# Djolis (`flutter_djolis`) — open questions for the backend team

**From:** mobile team, Djolis app (Google Play `uz.merasoft.flutter_djolis`, iOS bundle `uz.merasoft.flutterDjolis`,
pubspec `1.0.40+40` → new build `1.0.41+41`)
**About:** moving Djolis from the legacy esale servers (`212.109.199.213:3143` UZ, `:3147` Dubai, Ipak Yo'li service
`176.96.241.199:3199`) to `/eshop` — the same migration Djolis Men already went through
**Date:** 2026-12-01
**Server checked:** `https://api.inwens.djolis.com`, without a token

The app reuses the Djolis Men client code as it is, so everything answered in the Men rounds (Men `BACKEND_QUESTIONS.md`
Q1–Q151 and `BACKEND_*_REQUEST.md` Q152–Q182, backend document §21.10–§21.18) is taken as settled and **not asked
again**. The questions below are only what is different for Djolis, or what we cannot see without a token.

---

## Status 2026-12-01 — what is open

Everything below is open. **P0 = we cannot test anything until it is answered.**

| # | Priority | Short |
|---|---|---|
| Q1 | P0 | Is `djolis` our tenant, and when is eshop switched on |
| Q2 | P0 | Is `dubai` the Djolis Dubai company |
| Q3 | P0 | Test accounts |
| Q4 | P0 | Legacy passwords |
| Q5–Q9 | P1 | Company configuration of the tenant(s) |
| Q10–Q12 | P1 | Legacy data: customers, end customers, saved cards |
| Q13–Q14 | P1 | Cutover |
| Q15 | P3 | End-customer app — for the record only |

---

## 0. How to answer

Inline under each question is fine: `Q1: yes, djolis, enabled on <date>`.

## 1. What we already verified ourselves — no answer needed

`GET /eshop/auth/company`, no token, `X-App-Version: 1.0.41+41`, 2026-12-01:

| `X-Tenant-ID` | Result |
|---|---|
| `men` | `200`, `loginMethods: ["PASSWORD"]` |
| `djolis` | `403 ESHOP_DISABLED` «Eshop o'chirilgan» |
| `dubai` | `403 ESHOP_DISABLED` |
| `main` | `403 ESHOP_DISABLED` |
| `djolis_uz`, `uz`, `uae`, `ae`, `default`, `test`, `demo`, … | `400 ESHOP_UNKNOWN_TENANT` |

`POST /eshop/auth/login` with `X-Tenant-ID: djolis` → `403 ESHOP_DISABLED` (before any body validation).

So three tenants exist with eshop switched off. We guessed the names; we do not know which company each one is.

**Update, later on 2026-12-01:** `djolis` now answers `200` — eshop was switched on — with
`"name":"Moissanite"`, `"address":"Toshkent shahar drujba"`, `loginMethods: ["PASSWORD"]`.
`POST /eshop/auth/login` now validates the body (`400` constraint violation / `401` for wrong credentials).
The company name worries us: the Moissanite app uses its own tenant `mois`, and the Dental app `stom`.
`dubai` and `main` are still `403 ESHOP_DISABLED`. See Q1.

---

## 2. [P0] Tenants and access

- **Q1 [P0]** Is `djolis` the tenant for Djolis `+998` customers (today's legacy server `:3143`)? If not, which id?
  When will eshop be switched on for it? Until then every request answers `403 ESHOP_DISABLED` and we can test nothing.
  *(Update: switched on later the same day, but `/eshop/auth/company` names the company **"Moissanite"**. Is `djolis`
  really the Djolis company with a wrong display name, or a Moissanite company — in which case which tenant is Djolis?
  The app shows this name on the login screen, so it must be right before release.)*
- **Q2 [P0]** Is `dubai` the tenant for Djolis `+971` customers (today's legacy server `:3147`)? Will it be switched
  on at the same time? Djolis Men had no Dubai tenant and shows «invalid number» for `+971` (Men N1); Djolis has
  live Dubai customers, so if there is no Dubai tenant at cutover they lose access. What is `main`?
- **Q3 [P0]** Test accounts: one customer on `djolis` and, if Q2 is yes, one on `dubai`. Ideally with a debt, a
  credit limit, at least one order, and end customers enabled — the same shape as the Men test account.
- **Q4 [P0]** Legacy passwords. Djolis customers log in today with phone + code on `:3143/:3147`
  (`/api-djolis/login`). Will these be imported so the same code works on `/eshop/auth/login`, or does every
  customer get a new password? (Men Q6.)

## 3. [P1] Company configuration — values we cannot read without a token

- **Q5 [P1]** `loginMethods` for `djolis` / `dubai`. Is QR login (`/eshop/auth/qr-login`) on?
- **Q6 [P1]** `GET /eshop/payment-providers` for a test customer on each tenant. We expect `IPAK_YULI` on `djolis`
  (today Djolis pays through Ipak Yo'li at `:3199/api-djolis/new-ipak`) and `NGENIUS` on `dubai` (today
  `/new-ngenius`). Please also give `cardApi`, `savedCards`, `currencyId`, `minAmount`.
- **Q7 [P1]** Cashback: is `cashbackCurrency` set, and are cashback percentages configured in the ERP? Today Djolis
  shows cashback in the cart and on the product page. (On Men it was not set, so cashback did not show.)
  **2026-12-07:** cashback does not show in the new build — details and sub-questions C1–C5 (incl. the Friday
  step bonus) in `BACKEND_CASHBACK_REQUEST.md`.
  **Q7: answered 2026-12-07.** `cashbackCurrency = UZS`, 138 products have rates of 7/10 %, and opening balances were
  loaded on 12-03. Not yet verified with a customer token. Open items for the owner: C4 top-up and the C5 Friday
  bonus. See `BACKEND_CASHBACK_REQUEST.md`.
- **Q8 [P1]** `GET /eshop/cash-payment-qr/config` — `mode` for each tenant.
- **Q9 [P1]** End customers: is the feature enabled (`GET /eshop/end-customers` → `200`, not
  `409 END_CUSTOMER_DISABLED`), and what is the limit? Today the legacy limit is `allowedMijozCount`. Consignment
  (`/eshop/consignment/*`) — on or off?
- **Q9a [P1]** Company contacts (`phone`, `email`, …) — on Men they were `null`, and the app falls back to «contact
  your sales representative».

## 4. [P1] Legacy data

- **Q10 [P1]** Customers and products: are the Djolis legacy customers and the catalogue already in the ERP? Product
  ids differ, so we clear the old cart; we only need to know the data is there.
- **Q11 [P1]** End customers ("mijozlar"). Today each Djolis customer manages their own clients on the legacy server
  (`/api-djolis/mijoz-get|add|edit`). Will these records be moved to `/eshop/end-customers`, or does every customer
  start with an empty list?
- **Q12 [P1]** Saved bank cards. The legacy server stores customers' cards (`/api-djolis/cards-get` returns the full
  PAN and expiry, and an earlier app version displayed a CVV that came from the server). Will any of these be moved,
  or do customers add cards again through the bank? Separately: the legacy store holds PAN/CVV, which should be
  deleted after cutover.

## 5. [P1] Cutover

- **Q13 [P1]** The old Djolis builds have a remote kill switch: `getall.settings.min_version` compared with the
  **patch** number of the app version. At cutover we set `min_version = 41` on `:3143` and `:3147`. Who sets it,
  and can it be set back for a rollback?
- **Q14 [P1]** `minAppVersion` on `djolis` / `dubai`: please keep it **unset** until both stores serve `1.0.41+41`;
  we will send the date (same rule as Men Q181). **2026-12-07:** Google Play had already used build `41`, so the
  Android build is `1.0.41+42`. When it is raised, set `minAppVersion` to `1.0.41` (or `1.0.41+41`), never `+42`: that
  would lock out an iOS build `41`.

## 6. [P3] For the record

- **Q15 [P3]** Djolis today has a mode where the end customer logs in by themselves, orders, and pays with an
  Ipak Yo'li card (`login-mijoz`, `/api-djolis-mijoz/new-ipak`). We know from Men Q135 that the end-customer app
  (stages 3–5) is not built. The owner has decided to **drop this mode** in the new build. If there is a date for
  stages 3–5, we would like to know it; nothing is blocked on it.
