# Djolis — cashback does not show: please check the `djolis` configuration

**From:** mobile team, Djolis app (`uz.merasoft.flutter_djolis`, new build `1.0.41+41`)
**Tenant:** `djolis` (UZ, `+998`) on `https://api.inwens.djolis.com`
**Date:** 2026-12-07
**Expands:** `BACKEND_QUESTIONS.md` Q7. Answer here or inline under Q7, whichever is easier.

**One request, self-contained.**

---

## ANSWERED 2026-12-07 — the request below is kept as the record of what we asked

Source: backend update `eshop-djolis-app-update-2026-12-07-djolis-cashback-config.md`. The backend read it on the
live server with an office account. No code change and no migration on their side.

**Our hypothesis was wrong: cashback *is* configured on `djolis`.** The cause of «cashback does not show» is
still unknown. Neither side has seen a real catalog answer for a `djolis` customer yet.

| # | Answer |
|---|---|
| C1 | `cashbackCurrency = "UZS"`, so cashback is on. `cashbackOrderSources = ["ESHOP"]`: only invoices made from app orders earn cashback, while hand-typed `MANUAL` invoices do not. `maxCashbackRedeemPercent = 100`. Catalog and orders are in `USD` (`defaultCurrencyId`), while the wallet is in so'm. The legacy «у.е» label was wrong. |
| C2 | 138 of 150 active products have a rate (`7` or `10`). 5 are deliberately `0`, and 7 have no rate, so they count as `0`. There are no subcategory or customer rates. So `cashbackPercent` = the product rate for every customer. |
| C3 | Expected: about 138 items with `cashbackPercent > 0`, the rest `0`. **The key is never absent.** This was **not checked with a customer token**: there is no `djolis` test customer yet (Q3, owner). |
| C4 | Opening balances were **already loaded on 2026-12-03** for 2 097 customers, as `CASHBACK_ADJUSTMENT` / `OPENING` in history. Open (office / owner): whether they match legacy `settings.cashback`, and a top-up for cashback earned in legacy after 12-03. |
| C5 | **Decided 2026-12-07** (second backend update, `eshop-djolis-app-update-2026-12-07-djolis-friday-campaign.md`): the step bonus is **not** ported. Instead the office created campaign `id: 1` «Juma bonusi», `WEEKLY`, `daysOfWeek: [5]`, `extraPercent: 2`. From Friday 2026-12-11 the catalog will carry `7 → 9`, `10 → 12`, products with no rate get `2`, and products set to `0` get `0`. `/eshop/cashback/campaigns` returns the campaign on Fridays and `[]` on other days. Never hard-code the `2` or the name. |

**App:** nothing mandatory. The wallet is already labelled by `currencyId` through `currencyLabel()`, so it shows
`UZS`, not «у.е». The `409 ESHOP_CASHBACK_NOT_ENOUGH` figures are in so'm and are shown unconverted, as now.

**Verified 2026-12-07 (iOS simulator, real `djolis` customer, debug build):** `GET /eshop/products/all` returned
150 items: 138 with `cashbackPercent > 0`, 12 with `0`, none absent, and `cashbackExtraPercent = 0` everywhere.
`/eshop/products/13` returned `cashbackPercent: 7`. In the app, the dashboard wallet shows `1 218 012 UZS`, the
product page shows «Cashback 7%», the cart line shows `7%`, and checkout offers «Payment with cashback
(1 218 012 UZS)». **Cashback works end to end.** What the new build does *not* show is a cashback **amount** (the
legacy cart, catalog and product «Cashback 9 000»). The checkout summary prints `—` there. That is by design, not a
bug: the preview endpoint (§21.10) does not exist, and the USD → UZS rate is not exposed to the app.

**Update, same day, from the Friday-campaign file:** the rate *is* exposed now, through `GET /eshop/cashback/rate`
(2026-11-17, §22.17). Per line, cashback = `round(round(qty × unitPrice, 4) × rate × cashbackPercent ÷ 100, 2,
half-up)`. The Friday part uses the same formula with `cashbackExtraPercent` and is shown as «shundan <campaign
name>» **inside** the total. If the endpoint gives `404` or `rate: null`, only percentages are shown. The backend
left open whether the endpoint is deployed on `api.inwens.djolis.com`. It is: Moissanite uses the same server and
verified it live on 2026-11-17 (`flutter_moissanite` `8d9fe9a`, `76e7102`). Djolis does not implement it yet. Porting
it from Moissanite is the remaining app work. Legacy `juma` code is already gone (removed in `490a749`).

**Ported and verified 2026-12-07 (iOS simulator, real `djolis` customer, debug build).** `/eshop/cashback/rate`
answers on `djolis` with a rate of 12 100. For a 45 USD product at 7 %: the product page shows «Cashback: 38 115 UZS», the
cart line badge `38 115`, the cart total «Cashback: 38 115 UZS», and checkout «Cashback: 38 115 UZS». Choosing «Payment
with cashback» replaces it with «No cashback on an order paid with cashback». The Friday «shundan Juma bonusi» line is
covered by tests only; the first live Friday is 2026-12-11. Djolis-only rules: gift lines earn nothing, and while a
promotion gives a discount the cart shows percentages only, because `evaluate` returns no per-line discount.

---

## In short

Cashback does not appear anywhere in the new Djolis build: not on the product page, not on the cart lines, not as
the «pay with cashback» method. The app shows it only when the server sends it, and we believe the server is not
sending it because cashback is not configured for `djolis` yet. We cannot confirm this ourselves: we have no token
for `djolis` (Q3). **Please check the four items in «What we need» and tell us which are set.**

## What the app expects (unchanged from the Men answer of 2026-10-24)

The rules below came from your answer to the Men cashback request and are **settled**. The Djolis app uses the same
code, so we are not asking about them again:

- the company switch is **`cashbackCurrency`**. While it is empty, catalog items carry **no `cashbackPercent` key**
  and a `CASHBACK` order gets `409 CASHBACK_CURRENCY_NOT_CONFIGURED`;
- if the switch is on but the office has entered no rates, items come back with `cashbackPercent: 0`;
- `cashbackPercent` = the larger of the product (or subcategory) rate and the customer rate, plus today's campaign;
  `cashbackExtraPercent` is already included in it;
- `GET /eshop/cashback` → `[]` is a valid answer for a customer who has never earned cashback, so `[]` alone says
  nothing;
- the `CASHBACK` payment method is offered only when the catalog has `cashbackPercent` **and** the wallet has
  `available > 0`.

What the app draws:

| Place | Shown when |
|---|---|
| Product page — «Cashback N%» badge, «+N% today» badge | `cashbackPercent > 0`, `cashbackExtraPercent > 0` |
| Cart line — percentage | the same product in the catalog has `cashbackPercent > 0` |
| Checkout — «Pay with cashback» and its balance | `cashbackPercent` present in the catalog and wallet `available > 0` |
| Dashboard — cashback card | always; the amount comes from `GET /eshop/cashback` |
| Dashboard — campaign banner | `GET /eshop/cashback/campaigns` is not empty |

We ran the app's test suite with a catalog that includes `cashbackPercent: 7`, `cashbackExtraPercent: 2`, and every
place above draws it. So when the field arrives, it shows.

## What we verified ourselves (no token, 2026-12-05 … 12-07)

| Request, `X-Tenant-ID: djolis` | Result |
|---|---|
| `GET /eshop/auth/company` | `200`, `name: "Djolis"`, `loginMethods: ["PASSWORD"]` — eshop is now **on** (was `403 ESHOP_DISABLED` on 12-01) |
| `GET /eshop/products/all`, `/eshop/cashback`, `/eshop/cashback/campaigns` | `401` — need a token |

So we can see the tenant is live, but not what the catalog returns.

## What we need

- **C1 — the switch.** Is `cashbackCurrency` set for `djolis`? If yes, to which currency? The legacy Djolis app is
  ambiguous: the wallet balance is labelled `у.е`, but cart amounts go through the exchange rate and are rounded to
  500, so they look like so'm with a `у.е` label. We do not know which currency the company means.
  If it is not set, please set it, or tell us who on the owner's side should decide the currency.
- **C2 — the rates.** Are cashback percentages entered in the ERP for Djolis products / subcategories and
  customers? The legacy server sends them per product as `cashbackProcent` in `/api-djolis/getall`. They do not come
  across by themselves (Men answer), so if nobody entered them, every item will show `cashbackPercent: 0`.
- **C3 — one sample.** Once C1 and C2 are done: for any `djolis` test customer, how many items in
  `GET /eshop/products/all` have `cashbackPercent > 0`? One number is enough for us to know it works. A test account
  (Q3) would let us check it ourselves.
- **C4 — legacy wallet balances.** Legacy Djolis shows each customer a balance (`settings.cashback` in
  `/api-djolis/getall`) and lets them pay with it. For Men you told us opening balances are not migrated. Is that the
  same for Djolis? If yes, the customer's balance becomes `0` at cutover, which the owner has to decide on before
  release.

## One Djolis-specific difference: the Friday ("juma") campaign

This one is **not** a configuration question, and it is different from Men.

The legacy Djolis server sends a `juma` list in `/api-djolis/getall` (`name`, `week_day`, `savdo_summ`, `summ`). The
legacy app turns it into a **fixed amount per sales step**, not a percentage:

```
juma_bonus = floor(cart_total / savdo_summ) × summ
```

and shows it in the cart as «Cashback (<name>) <amount>».

The new `GET /eshop/cashback/campaigns` and `cashbackExtraPercent` are **percentages** added to the rate. A
«`summ` for every `savdo_summ` of turnover» rule cannot be written as a percentage.

- **C5.** Can the ERP express this step bonus? If not, does the Friday campaign move to a percentage (and the owner
  agrees), or is it dropped at cutover? We will not compute the step bonus in the app: it is a money rule and belongs
  on the server.

## What we do in the meantime

Nothing in the app changes. As soon as the catalog carries `cashbackPercent`, the badges, the cart percentage and the
«pay with cashback» method appear on their own.
