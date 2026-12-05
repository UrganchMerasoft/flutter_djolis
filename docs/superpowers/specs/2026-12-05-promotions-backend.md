# Update for the customer e-shop app team (Djolis apps, mobile developers) — promotions «Акции», 2026-12-05

This update is for the customer e-shop app team (the Djolis apps on `/eshop/**`, mobile developers). It carries only
today's change: promotions in the customer app. The full contract stays in `eshop-djolis-app-migration-prompt.md`;
updated there: the new **§25** (this text), §8.1 and §8.2 (the order), §16, the §17 changelog, the §18 checklist and
§19.

**Backend status:** coded and compiled on 2026-12-05, **not deployed** on any server and not run against a live app or
a database. No migration. The owner confirms the deploy. Until then `GET /eshop/promotions` answers `404` and the order
answer has none of the new fields — an app built for this update must keep working on an old server (hide «Акции» on
`404`; absent order fields = no promotions).

---

## 1. What changed and why

The owner's request: the customer sees the company's promotions in the shop app and orders from them, as a sales rep
does in the staff app. Before today an ordinary e-shop order already got the ordinary promotions silently on the
server, but the app showed nothing.

| | Before | From this update |
|---|---|---|
| Promotions list | none | `GET /eshop/promotions` |
| Promotion card with its goods | none | `GET /eshop/promotions/{id}` |
| What the cart gets, before the order | nothing | `POST /eshop/promotions/evaluate` |
| `POST /eshop/orders` body | — | `promotionId`; lines `promoRole` / `promoId` (free lines) |
| `POST /eshop/orders` refusals | — | `409 ESHOP_PROMOTION_ENDED`, `ESHOP_PROMOTION_NOT_FOR_CUSTOMER`, `PROMOTION_LINE_INVALID` |
| Order answer | — | `promotionId`, `promotions[]`, `promotionAdjustments[]`; lines `promoRole`, `promoId`, `free`, `discountAmount`, `amountTotal` |
| `totalAmount` of an order | sum of `amount` (before discounts) | sum of `amountTotal` (what the customer pays); equal without discounts |
| Credit limit / `CASHBACK` check | on the gross total | on the total **after** promotions |

**Notification: none** (owner, Q6: no push about promotions for now).
**Language:** `summary`, `giftText`, `setText`, every `text` and every error `message` come in the request language
(`?lang=` → `Accept-Language` → `ru`); `name` and `description` are typed by the office in one language.
**Privacy and caching:** nothing personal; the list and the card may be cached for the session, but `files[].url` is a
short-lived signed link — never store it. `evaluate` is never cached.

## 2. The order — `POST /eshop/orders` changes

Body:

```json
{
  "clientRequestId": "3f2b9c1e-6a4d-4f7e-9b1a-2c8d5e7f0a12",
  "customerLocationId": 7301,
  "paymentMethod": "CREDIT",
  "creditUntilDate": "2026-12-20",
  "promotionId": 31,
  "items": [
    { "productId": 1001, "qty": 2, "uomId": 902 },
    { "productId": 1002, "qty": 2, "promoRole": "GIFT", "promoId": 31 }
  ]
}
```

| Field | Type | Rules |
|---|---|---|
| `promotionId` | long, nullable | **only** for an order made from a promotion's card; `null` / absent for an ordinary cart. Not running today → `409 ESHOP_PROMOTION_ENDED`; not for this customer → `409 ESHOP_PROMOTION_NOT_FOR_CUSTOMER` |
| `items[].promoRole` | `GIFT` or null | `GIFT` = a free line the customer picked; `DISCOUNT` is ignored |
| `items[].promoId` | long | required with `GIFT` (`409 PROMOTION_LINE_INVALID`) |

Send free lines in the **base unit**. A free product without a sell price is priced 0 (no `ESHOP_NO_PRICE`).

Answer (`201`, only the new parts; 2 boxes of Krem A = 24 pieces, «10 + 1» repeating, one free Krem B sent 2 → cut to…
the example assumes the customer limit allowed only 1 application):

```json
{
  "id": 9013,
  "totalAmount": 252.00,
  "promotionId": 31,
  "promotions": [
    { "promotionId": 31, "code": "AK-10+1", "name": "10 ta olsangiz 1 ta bepul", "times": 1, "giftEntitled": 1,
      "giftQty": 1, "value": 10.50, "currencyId": "UZS" }
  ],
  "promotionAdjustments": [
    { "key": 1, "productId": 1002, "kind": "GIFT_TRIMMED", "promoId": 31, "before": 2, "after": 1,
      "reason": "CUSTOMER_LIMIT_REACHED", "text": "Sovg'a 2 dan 1 donagacha kamaytirildi: mijoz limiti tugagan" }
  ],
  "items": [
    { "productId": 1001, "qty": 2, "unitPrice": 126.00, "amount": 252.00, "uomId": 902, "uomName": "кор",
      "promoRole": null, "promoId": null, "free": false, "discountAmount": 0, "amountTotal": 252.00 },
    { "productId": 1002, "qty": 1, "unitPrice": 10.50, "amount": 10.50, "uomId": null, "uomName": "dona",
      "promoRole": "GIFT", "promoId": 31, "free": true, "discountAmount": 10.50, "amountTotal": 0 }
  ]
}
```

(Texts and figures are illustrations.)

| Field | Type | Null? | Meaning |
|---|---|---|---|
| `promotionId` | long | null = ordinary cart | the promotion the order was made from |
| `promotions[]` | list | never (`[]`) | what the order got: `times` (int ≥ 1), `giftEntitled` / `giftQty` (decimal ≥ 0, base units: earned / on free lines), `value` (decimal ≥ 0, what it gave in `currencyId`). Follows the order: after the office edits or cancels it, the next load shows the new state |
| `promotionAdjustments[]` | list | **null** on list, detail, a `200` replay and when nothing changed | only in this answer: `key` = 0-based index of your `items[]` line, `productId`, `kind` (`GIFT_TRIMMED` / `GIFT_REMOVED`), `promoId`, `before` / `after` (line's unit, decimal ≥ 0), `reason`, `text` (show once) |
| line `promoRole` | `GIFT` / `DISCOUNT` | null = ordinary | `DISCOUNT` = the promotion set this line's discount |
| line `promoId` | long | null | the promotion of a `GIFT` / `DISCOUNT` line |
| line `free` | boolean | null outside orders | `true` → draw «Бесплатно» in bold magenta with a 🎁 mark, **no price, no sum** |
| line `discountAmount` | decimal ≥ 0 | null outside orders | the line's discount (promotion's or office's) |
| line `amountTotal` | decimal ≥ 0 | null outside orders | `amount − discountAmount`; `0` for a free line |
| `totalAmount` | decimal | never | sum of `amountTotal` — what the customer pays (do not compute) |

Reversals: the office may edit or cancel the order on the web (as before). A cancelled order keeps its lines; its
promotion use is released, so `timesLeft` grows again on the next `GET /eshop/promotions`. Ids stay the same. The
customer is not told (no push).

## 3. What it is

The office's trade-marketing staff create promotions on the web («Акции»: «5 + 1», a percent off from 10 pieces, a
promotional price, a gift for a sum …). Until now only the sales reps' app offered them; an ordinary e-shop order
already got the non-standalone ones silently on the server, but the customer never saw them. Now the customer app gets
its own «Акции» screen, the promotion card with its goods, a cart that shows what the promotions give **before** the
order, free gift lines, and an order made from a promotion.

There is **one engine** — the same one that prices a rep's order. The app shows a preview (`evaluate`); the server runs
the engine again on every save and **its answer wins**.

## 4. Which promotions the customer sees

A promotion shows (list, card, `evaluate`, order — all four agree) when **all** of these hold today
(Asia/Tashkent date):

- it is active (not draft, paused or ended), today is inside `dateFrom … dateTo` and today's weekday is in
  `daysOfWeekMask`;
- its audience admits this customer **as an e-shop order would carry him**:
  - **channel** — the office's «Источники» list is **empty** (= every channel, owner's answer Q1) or contains the
    e-shop. A promotion limited to manual orders only (`MANUAL`) never shows;
  - **customer** — the customer, his group / region / type, as the office set it;
  - **sales rep** — the customer's own rep (the one his visit route names), else the company's e-shop rep
    (`defaultSalesRepId`). A promotion limited to some reps shows only if that rep is one of them;
  - **price type** — the customer's price type (else the company's e-shop default);
  - **warehouse** — an e-shop order has no warehouse when the engine runs, so a promotion **limited to warehouses never
    shows** in the e-shop;
- its budget is not used up (a gift budget or a money budget with nothing left → the promotion disappears).

A customer limit that is used up does **not** hide the promotion: it stays in the list with `timesLeft: 0` (show
«Вы уже воспользовались», disable «Заказать по акции»); an order made anyway simply gets no reward.

## 5. List — `GET /eshop/promotions`

Customer JWT + `X-Tenant-ID` as everywhere. Optional `?lang=uz|ru|en` (else `Accept-Language`, else `ru`) — the
language of `summary` and `giftText`. Order: the office's priority, then id. Nothing → `[]` (never `404`). No paging
(a company runs a handful of promotions at a time).

```json
[
  {
    "id": 31,
    "code": "AK-10+1",
    "name": "10 ta olsangiz 1 ta bepul",
    "summary": "10 dona → 1 dona bepul",
    "rewardKind": "GIFT",
    "giftText": "Krem A, Krem B dan bittasi",
    "dateFrom": "2026-12-01",
    "dateTo": "2026-12-31",
    "daysOfWeekMask": null,
    "standalone": false,
    "imageUrl": "/files/promotion/31/main.jpg",
    "imageThumbnailUrl": "/files/promotion/31/main_thumb.jpg",
    "imageMediumUrl": "/files/promotion/31/main_medium.jpg",
    "limitPerCustomer": 1,
    "limitPeriod": "MONTH",
    "timesUsed": 0,
    "timesLeft": 1
  }
]
```

`EshopPromotionItem`:

| Field | Type | Null? | Meaning / range |
|---|---|---|---|
| `id` | long | never | the promotion; use it for the card, `evaluate` and the order |
| `code` | string | never | the office's code; may be shown small |
| `name` | string | never | the title (the office types it; one language) |
| `summary` | string | never | what it gives, in the request language — **show as it comes** |
| `rewardKind` | enum | never | `GIFT` (free goods), `DISCOUNT_PERCENT` (percent off), `FIXED_PRICE` (promotional price). Unknown value → treat as a plain card, show `summary` |
| `giftText` | string | null unless `GIFT` | the free goods in words |
| `dateFrom`, `dateTo` | date `yyyy-MM-dd` | never | first and **last** day (inclusive) |
| `daysOfWeekMask` | int 0–127 | null = every day | bit 0 = Monday … bit 6 = Sunday (e.g. `16` = Friday only) |
| `standalone` | boolean | never | «Только по выбору, не суммируется»: applies **only** to an order made from this card, and alone there (§9 rule 4). You may mark it «Только при заказе из акции» |
| `imageUrl`, `imageThumbnailUrl`, `imageMediumUrl` | string (URL) | null = no photo | the main photo in three sizes: thumbnail for the list, medium for the card, original on a tap. Stored like the product photos: **server-relative** — prefix with the base URL (main document §6.3); the URL changes when the office replaces the photo |
| `limitPerCustomer` | int ≥ 1 | null = no limit | how many times one customer may get it per `limitPeriod` |
| `limitPeriod` | enum | null = no limit | `PROMOTION` (the whole run), `MONTH`, `WEEK`, `DAY` (calendar periods) |
| `timesUsed` | int ≥ 0 | null = no limit | this customer's uses in the current period (saved orders and invoices) |
| `timesLeft` | int ≥ 0 | null = no limit | `limitPerCustomer − timesUsed`, never negative; `0` = used up (still listed) |

The promotion's rule and audience are **never** sent. Do not compute anything from the card: ask `evaluate`.

## 6. Card — `GET /eshop/promotions/{id}`

Same headers and `?lang=`. Answers `EshopPromotionDetail`:

```json
{
  "promotion": { "id": 31, "code": "AK-10+1", "name": "10 ta olsangiz 1 ta bepul", "summary": "10 dona → 1 dona bepul",
                 "rewardKind": "GIFT", "giftText": "Krem A, Krem B dan bittasi", "dateFrom": "2026-12-01",
                 "dateTo": "2026-12-31", "daysOfWeekMask": null, "standalone": false, "imageUrl": null,
                 "imageThumbnailUrl": null, "imageMediumUrl": null, "limitPerCustomer": 1, "limitPeriod": "MONTH",
                 "timesUsed": 0, "timesLeft": 1 },
  "description": "Dekabr oyi davomida har 10 dona krem uchun 1 dona sovg'a.",
  "currencyId": null,
  "conditions": [ { "index": 0, "measure": "QTY", "min": 10, "setText": "Tovarlar: Krem A, Krem B" } ],
  "repeat": true,
  "maxTimesPerDocument": 3,
  "giftQty": 1,
  "giftChoice": "LIST",
  "giftProductIds": [1001, 1002],
  "budgetGiftLeft": 480,
  "budgetAmountLeft": null,
  "products": [
    { "conditionIndexes": [0], "giftAllowed": true,
      "product": { "id": 1001, "code": "A-1001", "name": "Krem A", "unitPrice": 126.00, "currencyId": "UZS",
                   "stock": 240, "baseUomName": "dona", "units": [ { "uomId": 902, "name": "кор", "factor": 12 } ] } }
  ],
  "productsTruncated": false,
  "files": [ { "id": 77, "name": "aksiya.pdf", "mimeType": "application/pdf", "size": 182044, "kind": "FILE",
               "url": "https://…signed…" } ]
}
```

(`product` is cut short above — it is the full `EshopProductOutDTO` of the main document §6.3.)

| Field | Type | Null? | Meaning |
|---|---|---|---|
| `promotion` | `EshopPromotionItem` | never | the list card (§5), so the card can open from a deep link alone |
| `description` | string | null = none | the office's long text; plain text with line breaks |
| `currencyId` | string | null | the currency of money conditions and the money budget; null = the order's currency |
| `conditions[]` | list | never (may be `[]`) | what must be bought; **all** conditions must hold. `index` (0-based), `measure` = `QTY` (pieces in the **base** unit) / `AMOUNT` (sum in `currencyId`) / `DISTINCT_PRODUCTS` (different products), `min` (decimal > 0), `setText` (which goods, in words — show as it comes) |
| `repeat` | boolean | never | `true` = the reward repeats for each `min` reached (20 pieces → 2 free) |
| `maxTimesPerDocument` | int ≥ 1 | null = no cap | the most applications in one order |
| `giftQty` | decimal | null unless `GIFT` | free pieces per application, base unit |
| `giftChoice` | enum | null unless `GIFT` | `SAME_SET` (any product of the first condition's goods), `LIST` (one of `giftProductIds`), `SAME_PRODUCT` («каждый»: the free item is the bought product itself, counted per product) |
| `giftProductIds` | long[] | never (`[]` unless `LIST`) | `LIST`: the free goods to choose from |
| `budgetGiftLeft` | decimal ≥ 0 | null = no gift budget | free pieces the company still gives in total (all customers) |
| `budgetAmountLeft` | decimal ≥ 0 | null = no money budget | discount money left, in `currencyId` |
| `products[]` | list | never | the promotion's goods: every condition's goods + the listed free goods, **at most 500**. `conditionIndexes` = the conditions the product counts for (`[]` = only a free item), `giftAllowed` = may be picked as the free item, `product` = exactly the `GET /eshop/products` item (same price type, currency, route-warehouse stock, units, cashback). A product without an e-shop item is left out |
| `productsTruncated` | boolean | never | `true` = a condition's goods are more than 500; only 500 are listed (say «и другие товары», `setText` names the whole set) |
| `files[]` | list | never | photos and files: `id`, `name`, `mimeType`, `size` (bytes, may be null), `kind`, `url`. **`url` is a short-lived signed link** — open it at once, never store or cache it; reload the card to get a fresh one |

A product with `unitPrice: null` (no price for this customer) is listed but cannot be added to the cart, as in the
catalog (main document §7). A product with `giftAllowed: true` and no price can still be the free item.

## 7. Cart check — `POST /eshop/promotions/evaluate`

Runs the engine on the cart exactly as the order will, with the e-shop order's context, and **saves nothing**. Call it
when the cart or the «Итог» step opens and after each change (debounce ~500 ms; it is a read, safe to repeat).

Request `EshopPromotionEvaluateIn`:

```json
{
  "promotionId": 31,
  "items": [
    { "key": 1, "productId": 1001, "qty": 2, "uomId": 902 },
    { "key": 2, "productId": 1002, "qty": 1, "promoRole": "GIFT", "promoId": 31 }
  ]
}
```

| Field | Type | Rules |
|---|---|---|
| `promotionId` | long, nullable | **only** for the cart of an order made from a promotion's card (§9 rule 5); null for an ordinary cart |
| `items[]` | list, 1–500 | the cart lines, the same as the order's `items[]` |
| `items[].key` | int, nullable | your own line key, echoed in `lines[]` / `adjustments[]`; default = the line's index (0-based); must be unique (`400`) |
| `items[].productId` | long, required | |
| `items[].qty` | decimal > 0, required | in the line's unit |
| `items[].uomId` | long, nullable | null = base unit; same rules as the order (main document §7) |
| `items[].promoRole` | `GIFT` or null | `GIFT` = a free line the customer picked; send it in the **base unit**. `DISCOUNT` is ignored |
| `items[].promoId` | long | required with `promoRole: GIFT` |

Prices are the server's (as for the order: the same `409 ESHOP_NO_PRICE` / `ESHOP_UNIT_NOT_ALLOWED` /
`ESHOP_QTY_NOT_WHOLE_UNIT`; a free product without a price counts as 0, no error).

Answer `EshopPromotionEvaluateOut` (example: 24 pieces of Krem A bought, one free Krem B picked, `repeat` true →
2 free due):

```json
{
  "applied": [
    { "applied": { "promotionId": 31, "version": 2, "code": "AK-10+1", "name": "10 ta olsangiz 1 ta bepul",
                   "type": "BUY_X_GET_Y", "rewardKind": "GIFT", "times": 2, "giftEntitled": 2, "giftGiven": 1,
                   "giftUnclaimed": 1, "giftChoice": "LIST", "giftProductIds": [1001, 1002], "giftSet": null,
                   "discountPercent": null, "value": 126.00, "currencyId": "UZS", "lineKeys": [1, 2],
                   "fixed": false, "giftByProduct": [] },
      "text": "«10 ta olsangiz 1 ta bepul»: 2 dona bepul, yana 1 dona tanlang" }
  ],
  "notApplied": [],
  "hints": [
    { "hint": { "promotionId": 44, "code": "SK-5", "name": "5% chegirma", "kind": "QUALIFY",
                "missing": [ { "conditionIndex": 0, "measure": "AMOUNT", "missing": 120000, "currencyId": "UZS",
                               "productId": null } ], "nextGiftQty": null, "nextPercent": 5 },
      "text": "Yana 120 000 so'mlik xarid qiling — 5% chegirma" }
  ],
  "lines": [
    { "key": 2, "promoRole": "GIFT", "promoId": 31, "promoVersion": 2, "discountType": "PERCENTAGE",
      "discountValue": 100, "qty": 1 }
  ],
  "adjustments": [],
  "gifts": [
    { "promotionId": 31, "giftChoice": "LIST", "qtyDue": 1, "productId": null, "allowedProductIds": [1001, 1002],
      "boughtProductIds": [1001] }
  ]
}
```

(The texts above are illustrations; the real `text` comes from the server in the request language.)

| Field | What the app does with it |
|---|---|
| `applied[]` | the promotions the cart gets. Show `text` as it comes (one row each in the «Акции» panel). `applied.times` = applications, `giftEntitled` / `giftGiven` / `giftUnclaimed` = free pieces earned / already on free lines / still to pick (base units), `value` = what it gives in `currencyId`, `discountPercent` for a percent promotion, `lineKeys` = your lines it counted. Other fields are for the engine; ignore them |
| `notApplied[]` | promotions that were considered and not given: `promotionId`, `code`, `name`, `reason`, `blockedByPromotionId`. Show at most a quiet line «… не применена» for `CUSTOMER_LIMIT_REACHED` / `BUDGET_EXHAUSTED` if you like. **`NOT_SELECTED` never comes for an ordinary cart** (the server filters it — the owner wants an ordinary cart to say nothing about a standalone promotion). With `promotionId` set, the other promotions come as `NOT_COMBINABLE` (`blockedByPromotionId` = yours): do not show them as a problem |
| `hints[]` | near misses: show `text` as it comes («добавьте 1 шт. … — получите 1 бесплатно»). `hint.kind` = `QUALIFY` (not reached yet), `NEXT_LEVEL` (one more application is close), `NEXT_TIER` (a higher discount tier). `missing[]` (`conditionIndex`, `measure`, `missing` amount, `currencyId`, `productId` for a `SAME_PRODUCT` gap) may drive an «add» button. At most three per `SAME_PRODUCT` promotion. No hint when the customer limit is used up |
| `lines[]` | what each of your lines becomes, by `key`: `promoRole` / `promoId` (`GIFT` = free, `DISCOUNT` = promotional discount, null = ordinary), `discountType` (`NONE` / `PERCENTAGE` / `FIXED_AMOUNT`) and `discountValue`, and for a `GIFT` line `qty` = the allowed quantity **in the line's unit** (`0` = the line will be removed). A line not listed stays as it is |
| `adjustments[]` | free lines the engine cut or removed: `key`, `productId`, `kind` (`GIFT_TRIMMED` / `GIFT_REMOVED`), `promoId`, `before`, `after` (the line's unit), `reason`, `text` (ready to show). Reasons: `OVER_ENTITLEMENT` (more than earned), `CUSTOMER_LIMIT_REACHED`, `BUDGET_EXHAUSTED`, `OVER_ORDER` (the order's cap), `NOT_QUALIFIED` (conditions no longer met), `PRODUCT_NOT_ALLOWED` (not a free item of this promotion), `NOT_EARNED_FOR_PRODUCT` (`SAME_PRODUCT`: this product did not reach the threshold), `NOT_A_GIFT_PROMOTION`, `PROMOTION_NOT_AVAILABLE`, `NOT_SELECTED` / `NOT_COMBINABLE` (standalone rule). **An unknown reason** → show `text`, never fail. Apply them to the cart (set the free line to `after`, drop it at `0`) |
| `gifts[]` | free items still to put on the cart, per promotion (`SAME_PRODUCT`: per product): `promotionId`, `giftChoice`, `qtyDue` (base units), `productId`, `allowedProductIds`, `boughtProductIds`. **`productId` set** = exactly one item is possible (one allowed product, or exactly one of them is bought, or `SAME_PRODUCT`) → the app adds / updates that free line **by itself** with `qtyDue` (the customer may change it when more are allowed). **`productId` null** → show «Выбрать подарок» and let the customer pick from `allowedProductIds` (`LIST`) or from the card's `products[]` with `giftAllowed: true` (`SAME_SET`, where `allowedProductIds` is null); `boughtProductIds` may go first |

## 8. Refusals (list, card, evaluate, order with promotions)

| HTTP | Code | When | What the app does |
|---|---|---|---|
| 404 | `errorCode: ESHOP_PROMOTION_NOT_AVAILABLE` (+ `promotionId`) | `GET /eshop/promotions/{id}`: the promotion is unknown, ended, paused, not on today's weekday, its budget is used up, or not for this customer / not on the e-shop | Drop the card, show `message` («Эта акция больше недоступна»), reload the list |
| 409 | `businessRule: ESHOP_PROMOTION_ENDED` (+ `promotionId`) | `evaluate` / `POST /eshop/orders` with a `promotionId` that is not running today (ended, paused, unknown) | Show `message`; remove `promotionId` from the cart (keep the lines and drop its free lines), reload the list |
| 409 | `businessRule: ESHOP_PROMOTION_NOT_FOR_CUSTOMER` (+ `promotionId`) | the same, with a `promotionId` that runs but is not for this customer or not on the e-shop | Same as above |
| 409 | `businessRule: PROMOTION_LINE_INVALID` (+ `key` on `evaluate`) | a line with `promoRole: GIFT` and no `promoId` | An app bug: always send `promoId` with a free line |
| 400 | `VALIDATION_FAILED` / plain `400` | `evaluate`: empty `items`, more than 500, `qty ≤ 0`, missing `productId`, a repeated `key` | An app bug; fix the request |
| 409 | `ESHOP_NO_PRICE`, `ESHOP_UNIT_NOT_ALLOWED`, `ESHOP_QTY_NOT_WHOLE_UNIT` | `evaluate` — same rules and extra fields as the order (main document §8.1) | As for the order |
| 409 | `ESHOP_NO_ROUTE_WAREHOUSE` | card or `evaluate` when the customer has no warehouse (as for products, main document §6) | Show `message` + Call us |
| 403 | `errorCode: CUSTOMER_BLOCKED` | every promotion call while the office blocks the customer (main document §3) | The lock screen (main document §10.2.1) |
| 404 (no body code) | — | **before the deploy**: the paths do not exist | Hide «Акции» |

**Not refused (owner's answers Q4 / Q9):** a used-up customer limit, a used-up budget, a free line the engine does not
allow (wrong product, too many pieces) — `evaluate` and the order **cut or remove** the free line and say why in
`adjustments[]` / `promotionAdjustments[]`; the order is saved.

## 9. Rules the app must keep

1. **The server's answer wins.** Show `evaluate`'s and the order's texts as they come (`summary`, `setText`,
   `giftText`, `text`). Never compute a discount, a free quantity or a total on the phone as the final figure; the
   order answer's totals are the truth (main document §7).
2. **Free items are picked by the customer.** `SAME_SET` / `LIST`: a free line is its own cart line, **base unit**,
   `promoRole: "GIFT"`, `promoId` = the promotion. The app adds a free line **by itself only** when `gifts[].productId`
   is set (one possible item, or `SAME_PRODUCT`), and keeps it at `qtyDue`.
3. **`SAME_PRODUCT` («каждый»).** The free item is the bought product itself; its free line follows that product's paid
   quantity (`gifts[]` gives one row per product). Threshold, `repeat`, `maxTimesPerDocument`, the customer limit and
   the budget are handed out in product order — show what the server says.
4. **Standalone («Только по выбору, не суммируется»).** It applies **only** to an order made from its own card (with
   `promotionId`), and then **alone** — every other promotion is `NOT_COMBINABLE`. On an ordinary cart it never applies
   and the server **says nothing about it** (no `notApplied` row, no hint). A free line of it on an ordinary cart is
   removed (`NOT_SELECTED`).
5. **`promotionId` only from the card.** Send `promotionId` (on `evaluate` and on the order) **only** for a cart started
   with «Заказать по акции» on that promotion's card. An ordinary cart never sends it (it still gets the ordinary
   promotions automatically). One cart = at most one `promotionId`; if the customer starts another promotion, ask
   whether to replace the cart.
6. **Limits.** `timesLeft: 0` = the customer limit is used up: no reward, no next-level hint. Unsent orders count only
   once they are saved.
7. **Blocked customer** → `403 CUSTOMER_BLOCKED` on every call, as everywhere.

## 10. Screens (the target)

1. **«Акции» list** (a home entry or tab): cards with the medium photo (thumbnail in a compact list), `name`,
   `summary`, «до {dateTo}», a «Только при заказе из акции» mark for `standalone`, «Вы уже воспользовались» when
   `timesLeft == 0`; «Подробнее» opens the card. Optional: a full-screen gallery of the photos. Empty list → «Сейчас
   акций нет».
2. **Card**, three steps with «Далее»:
   1. **«Акция»** — photo (original on a tap), `name`, `description`, `summary`, the conditions (`setText` + `min`), the
      days (`dateFrom`–`dateTo`, `daysOfWeekMask`), the limit (`timesLeft` of `limitPerCustomer` per `limitPeriod`),
      the budget left when not null, the files.
   2. **«Товары»** — `products[]` drawn as catalog tiles (price, stock, units) tapped into the cart. Group by category /
      subcategory only when there are more than 10 and more than one group. `giftAllowed`-only products (empty
      `conditionIndexes`) go under «Подарки», without an add button.
   3. **«Итог»** — the cart lines with the «Акции» panel under them, filled from `evaluate` with `promotionId`: what
      applied (`applied[].text`), free items due with «Выбрать подарок» (`gifts[]`), hints, adjustments.
      «Оформить заказ» opens the usual checkout (main document §8.1) with these lines **locked** and `promotionId` set.
3. **Ordinary cart**: the same «Акции» panel from `evaluate` **without** `promotionId`.
4. **Free lines** everywhere (cart, order, order history): «Бесплатно» in bold magenta instead of the price and the
   sum, the quantity with a gift mark 🎁. Sent lines come back with `free: true` (§2 above).

## 11. Answers to Q1–Q9

| # | Question | Answer |
|---|---|---|
| Q1 | Which promotions does the e-shop show? | Owner, 2026-12-05: an **empty** «Источники» list = every channel, the e-shop too; a list that names the e-shop also shows; `MANUAL` only = never. List, card, `evaluate` and the order use the same rule (§4) |
| Q2 | Does an ordinary e-shop cart get the non-standalone promotions automatically? | Yes: `POST /eshop/orders` runs the engine on save as for a rep's order (checked in the code; not run on a database yet). `evaluate` without `promotionId` shows the same in advance |
| Q3 | Whose rep do the budget and limit count against? | The order's sales rep = the customer's own rep (his visit route), else the company's e-shop rep. A promotion limited to some reps shows / applies only if that rep is among them. The customer limit counts per customer whatever the rep; the budget is the promotion's total |
| Q4 | Free items: base unit only? | Yes, send free lines in the **base unit**; the engine counts free pieces in base units. A free line over the limit or budget is **cut and saved** (owner), never refused |
| Q5 | Do cashback and a promotion stack? | Yes, on what is paid: cashback is counted on the line's sum **after** the discount, so a free line earns no cashback and a discounted line earns on the reduced sum. A `CASHBACK` payment and the credit limit are checked against the total after promotions |
| Q6 | Push about promotions? | Owner: **not for now.** Notification: none |
| Q7 | Do price groups change a promotion's prices? | No separate rule: the card's goods use exactly the `GET /eshop/products` price (the customer's price type; a price group writes its price type onto the customer). An `AMOUNT` condition counts those same prices |
| Q8 | Is anything of the sales app's offline sync needed? | No: the list and the card carry the texts, photos and files; `evaluate` replaces the offline engine |
| Q9 | A free line the engine does not allow on the order: cut or refused? | Owner: **cut** (or removed) with an adjustment, the order is saved; the answer's `promotionAdjustments[]` says what and why |

## 12. How to verify (on a deployed server, with the web panel)

1. Web «Акции»: create a `BUY_X_GET_Y` promotion «10 + 1», «Источники» empty, gift `LIST` of two products, active
   today. `GET /eshop/promotions` with a test customer's token → it is listed with `rewardKind: GIFT`.
2. Set «Источники» to manual orders only → the list no longer has it; `GET /eshop/promotions/{id}` → `404
   ESHOP_PROMOTION_NOT_AVAILABLE`. Put it back (empty).
3. `GET /eshop/promotions/{id}` → `products[]` has the condition goods with the same `unitPrice` / `stock` as
   `GET /eshop/products`; `giftProductIds` = the two products.
4. `POST /eshop/promotions/evaluate` with 10 pieces of a condition product → `applied[]` has it, `gifts[]` one row with
   `qtyDue: 1`; with 9 pieces → `hints[]` «1 more».
5. Add a free line of a product outside the gift list (`promoRole: GIFT`, `promoId`) → `adjustments[]` `GIFT_REMOVED`,
   `PRODUCT_NOT_ALLOWED`.
6. `POST /eshop/orders` with 10 + 1 free → `201`; `promotions[]` has the promotion, the free line comes back with
   `free: true`, `amountTotal: 0`; `totalAmount` = the paid lines only. Web: the order shows the free line.
7. Make the promotion standalone: an ordinary `evaluate` → nothing about it (no `notApplied`); with `promotionId` →
   applied, other promotions `NOT_COMBINABLE`.
8. Pause it: `evaluate` / order with its `promotionId` → `409 ESHOP_PROMOTION_ENDED`.
9. Set «Лимит на клиента» 1 per month; after one order → the list shows `timesLeft: 0`; a second order with a free line
   → saved, free line removed, `promotionAdjustments[]` `CUSTOMER_LIMIT_REACHED`.

## 13. Change list

| What | Change | V-number | Request |
|---|---|---|---|
| `GET /eshop/promotions` | new → `EshopPromotionItem[]` | none (no migration) | promotions plan 2026-12-05 |
| `GET /eshop/promotions/{id}` | new → `EshopPromotionDetail` (`EshopPromotionCondition`, `EshopPromotionProduct`, `PromotionCatalogFile`) | none | same |
| `POST /eshop/promotions/evaluate` | new: `EshopPromotionEvaluateIn` → `EshopPromotionEvaluateOut` (`EshopPromotionGiftDue`) | none | same |
| `POST /eshop/orders` | body `promotionId`; line `promoRole`, `promoId` | none | same |
| `EshopOrderOutDTO` | `promotionId`, `promotions[]` (`EshopOrderPromotionDTO`), `promotionAdjustments[]`; `totalAmount` after discounts | none | same |
| `EshopOrderItemOutDTO` | `promoRole`, `promoId`, `free`, `discountAmount`, `amountTotal` | none | same |
| Error codes | 404 `errorCode ESHOP_PROMOTION_NOT_AVAILABLE`; 409 `businessRule ESHOP_PROMOTION_ENDED`, `ESHOP_PROMOTION_NOT_FOR_CUSTOMER`; 409 `PROMOTION_LINE_INVALID` reaches the e-shop | none | same |
| Enums sent | `PromotionRewardKind` (`GIFT`, `DISCOUNT_PERCENT`, `FIXED_PRICE`), `PromotionLimitPeriod` (`PROMOTION`, `MONTH`, `WEEK`, `DAY`), `PromotionMeasure` (`QTY`, `AMOUNT`, `DISTINCT_PRODUCTS`), `PromotionGiftChoice` (`SAME_SET`, `LIST`, `SAME_PRODUCT`), `PromoRole` (`GIFT`, `DISCOUNT`) | none | same |
| Notification types | none | — | Q6 |

## 14. Open

- **Open (owner):** the deploy date and servers.
- **Open (owner):** a push about a new promotion or one ending soon — not now (Q6); it would come as a separate update.
