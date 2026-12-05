# Update for the customer e-shop app team (Djolis apps, mobile developers) — answers to Q16–Q29 on promotions «Акции», 2026-12-05

This update is for the customer e-shop app team (the Djolis apps on `/eshop/**`, mobile developers). It answers
`BACKEND_PROMOTIONS_REQUEST.md` (Q16–Q29) about `eshop-djolis-app-update-2026-12-05-promotions.md`, and carries the
four small backend changes those answers needed. The full contract stays in `eshop-djolis-app-migration-prompt.md`
§25 (updated: §25.5, §25.7, §25.8, the new §25.11, §17, §18).

**Backend status:** coded and compiled on 2026-12-05, **not deployed** on any server and not run against a live app or
a database (the same as the promotions update itself — they will be deployed together). No migration. The owner
confirms the deploy date and servers (open).

**What you must change** (the mandatory part):

1. `POST /eshop/promotions/evaluate` now returns `subtotalAmount`, `discountAmount`, `totalAmount`, `currencyId` —
   show `totalAmount` as «К оплате» and check the `CASHBACK` wallet / credit limit against it (Q16).
2. `gifts[].productId` has an exact rule now and `qtyDue` means «to add on top of the free lines already on the cart»
   (Q17). The example of the first update was wrong (`productId: null` → it is set).
3. `POST /eshop/orders` **adds a due free line by itself** when exactly one free item is possible, and says so in
   `promotionAdjustments[]` with the new `kind: GIFT_ADDED`, `reason: AUTO_ADDED` (Q20). Handle that kind.
4. Promotion texts write a USD amount **without** its code (Q28).

**Notification: none.** **Language:** every `text` in the request language (`?lang=` → `Accept-Language` → `ru`), as
before. **Privacy and caching:** unchanged — `evaluate` is never cached.

---

## 1. Q16 — `evaluate` now carries the sums

Owner/backend: **yes, added.** `EshopPromotionEvaluateOut` has four new fields (always present, never null):

| Field | Type | Meaning |
|---|---|---|
| `subtotalAmount` | decimal ≥ 0, 2 dp | the paid lines (every line **without** `promoRole: GIFT`) at the server's price, **before** promotional discounts |
| `discountAmount` | decimal ≥ 0, 2 dp | the promotional discounts on those lines (`DISCOUNT_PERCENT`, `FIXED_PRICE`) |
| `totalAmount` | decimal ≥ 0, 2 dp | `subtotalAmount − discountAmount` = **what the customer pays**. Free lines count 0 |
| `currencyId` | string | the e-shop currency (the company's e-shop `defaultCurrencyId`) — the currency of all three sums and of the order |

```json
{
  "applied": [ … ], "notApplied": [], "hints": [ … ], "lines": [ … ], "adjustments": [], "gifts": [ … ],
  "subtotalAmount": 252.00,
  "discountAmount": 0.00,
  "totalAmount": 252.00,
  "currencyId": "UZS"
}
```

- Show `totalAmount` in the cart and on «Итог» («К оплате»), `discountAmount` as «Скидка по акции» when it is > 0.
  The worth of free goods is **not** in `discountAmount` — it is `applied[].value` (Q25).
- **`CASHBACK` check and credit limit:** `POST /eshop/orders` checks both against exactly this `totalAmount` (the
  server computes it the same way before saving). Compare the wallet with `totalAmount`, not with the gross sum.
- Each line is rounded to 2 decimals (HALF_UP) as the order line is. The order answer's `totalAmount` stays the truth;
  if the cart changed (or the office edits the order), the order answer wins.
- The same `409` refusals as before (`ESHOP_NO_PRICE` …) — no sums when the cart cannot be priced.

## 2. Q17 — the exact rule of `gifts[].productId`

The example in the first update was wrong. The rule, as coded now:

`qtyDue` = free pieces (base units) still to put on the cart **on top of** the cart's free lines of this promotion
(= `applied.giftUnclaimed`). `productId` is set, checked **in this order**:

1. the promotion allows exactly **one** free product (`LIST` with one product, or a `SAME_SET` whose goods are one
   product) → that product;
2. the cart already has free lines of this promotion and they are **all of one product** → that product (the
   customer's own pick is topped up — never a second product next to it);
3. the cart has **no** free line of this promotion yet and exactly **one** allowed product is bought → that product;
4. `SAME_PRODUCT` → always the bought product (one row per product, as before);
5. otherwise **null** → «Выбрать подарок».

Free lines the engine removes (`after: 0`) do not count as «on the cart».

Your example: Krem A bought, the customer already picked a free Krem B, 1 more due → rule 2 → `productId: 1002`
(Krem B), `qtyDue: 1`. The app adds 1 to the Krem B free line — it never adds a free Krem A. If the customer had picked
one Krem A and one Krem B, `productId` is null and the customer picks where the last piece goes.

What the app does with `productId` set: add `qtyDue` to its free line of that product and promotion (base unit), or
create one (`promoRole: GIFT`, `promoId`, base unit) when there is none. Then call `evaluate` again.

## 3. Q18 — a paid line and a free line of the same product in the same unit

**Accepted as two lines**, by `evaluate` and by `POST /eshop/orders`. The server never merges lines and never refuses
two lines of one product and unit; each keeps its own role (the paid one is priced and counts for the conditions, the
free one gets 100 % off). Key your cart by product + unit + `promoRole` + `promoId`. (`ESHOP_ORDER_DUPLICATE` compares
whole orders without `clientRequestId`, not lines — always send `clientRequestId`.)

## 4. Q19 — free line with an explicit base `uomId`

**Accepted.** The base unit's own id (the `units[]` row with `base: true`) is the same as `uomId: null` — factor 1.
`uomId` does not have to be null on a free line. (A larger unit is accepted too — converted to base pieces and it
must be whole — but stay with the base unit: `qtyDue` and `lines[].qty` are in base pieces.)

## 5. Q20 — a gift the customer did not pick (owner's decision)

Owner, 2026-12-05: **the server adds it when it can.**

- **`gifts[].productId` set** (one possible item, §2 above): `POST /eshop/orders` adds a free line of `qtyDue` base
  pieces of that product by itself, after your lines. The order answer then has it in `items[]` (`free: true`,
  `promoRole: GIFT`) and a row in `promotionAdjustments[]`:

  ```json
  { "key": 2, "productId": 1002, "kind": "GIFT_ADDED", "promoId": 31, "before": 0, "after": 1,
    "reason": "AUTO_ADDED", "text": "Sovg'a qo'shildi: Krem B, 1 dona" }
  ```

  `key` = the index of the added line after **your** `items[]` (you sent 2 lines → the first added line is `2`).
  Show `text` once, like the other adjustments. The save may still cut it (budget, limit) — then a `GIFT_TRIMMED` /
  `GIFT_REMOVED` row with the same `key` follows. **Handle `kind: GIFT_ADDED`**; as before, an unknown `kind` or
  `reason` → show `text`, never fail.
- **`productId` null** (the customer must choose): the server adds nothing. Before «Оформить заказ» warn «Вы не
  выбрали подарок» with «Выбрать» / «Без подарка»; do not block. Sent without it, **the gift is lost** and the
  promotion **still counts against the customer's limit** (the order applied it; only the free goods are missing).
  The office can still add the free line when it makes the invoice.

## 6. Q21 — the customer deletes a gift the app added

Since the order adds it anyway (Q20), **add it back** on the next `evaluate` — remembering the deletion would only make
the cart differ from the order. The customer cannot refuse a one-choice gift. (The customer can still lower its
quantity; the order then adds the missing pieces back to the same product.)

## 7. Q22 — ordinary cart with goods + «Заказать по акции» (owner's decision)

Owner, 2026-12-05: **one cart, ask the customer.** Dialog «Перенести товары из корзины в заказ по акции?»:

- «Перенести» → keep the goods, set `promotionId` on the same cart;
- «Начать заново» → empty the cart, then set `promotionId`.

A promotion cart **may** hold goods outside the card's `products[]`: `evaluate` and the order accept them as ordinary
lines (priced, saved on the order). They count for no condition of that promotion. With a **standalone** promotion
they get no other promotion either (every other one is `NOT_COMBINABLE`).

## 8. Q23 — «locked» lines at checkout

A **screen rule only**: checkout shows the «Итог» lines read-only, so what is sent matches the `evaluate` the customer
just saw. To change a quantity or delete a line — a free line included — the customer goes back to «Итог». The server
does not need the lines unchanged: it runs the engine again on the order and its answer wins.

## 9. Q24 — `evaluate` fails (no network, timeout, `5xx`)

**Your proposal is fine.** Let the customer order; show the quiet line «Акции будут рассчитаны при оформлении».
Free lines picked earlier stay; the order cuts them if needed and adds a one-choice gift itself (Q20). Without the
sums of Q16 show the gross sum as «≈», and skip your own `CASHBACK` pre-check — the server checks the total after
promotions and answers `409 ESHOP_CASHBACK_NOT_ENOUGH` if needed. A `4xx` from `evaluate` (`409 ESHOP_PROMOTION_ENDED`,
`ESHOP_NO_PRICE` …) is **not** a failure: handle it as §8 of the first update says.

## 10. Q25 — `applied.value` / `promotions[].value`

**What is already on free lines**, not what was earned: the free pieces the engine keeps on the cart's / order's free
lines (`giftGiven`, `giftQty`) × **that free line's own price** = the customer's sell price of the free product (its
price type, the e-shop currency; 0 when the product has no price). Unclaimed pieces add nothing. For a discount
promotion `value` = the discount money. The first update's `evaluate` example (`value: 126.00`) was wrong — with one
free Krem B on the cart it is `10.50`; fixed in the main document.

«Ваша выгода» = the sum of `applied[].value` whose `currencyId` equals the answer's `currencyId` (a promotion priced
in another currency may value in it — then leave that row out of the sum). After the order, use `promotions[].value`.

## 11. Q26 — `free` / `discountAmount` / `amountTotal` «null outside orders»

«Outside orders» = the lines of **invoices, returns and reconciliation documents** (`GET /eshop/mixed-invoice/{id}`,
`GET /eshop/reconciliation/documents/{docId}/items`): there the five promotion fields of a line are null. **Every order answer carries them**: `POST /eshop/orders`, the list
`GET /eshop/orders`, `GET /eshop/orders/{id}`.

Orders saved before the deploy: `promoRole: null`, `promoId: null`, `free: false`, `discountAmount` = the stored line
discount (`0` when none — never null), `amountTotal` = the stored line total (= `amount − discountAmount`). So an old
order with an **office** discount now shows `totalAmount` after that discount (before the deploy it showed the gross
sum) — expected.

## 12. Q27 — test promotions on the Djolis tenant

**Open (owner):** the office sets up the five promotions (`GIFT` + `LIST`, `GIFT` + `SAME_PRODUCT`,
`DISCOUNT_PERCENT`, one standalone, one with «Лимит на клиента» 1 per month) for your test customer after the deploy;
the owner sends the deploy date and the server.

## 13. Q28 — currency in server texts (owner's decision)

Server texts write money as the **number + ISO code**, no thousands separator: «120000 UZS», never «у.е» or a symbol.
Owner, 2026-12-05: **e-shop promotion texts leave the code out when it is USD** — «Aksiya narxi: birligi 0.6» instead
of «… 0.6 USD»; other currencies keep their code. This covers `summary`, `giftText`, `conditions[].setText`,
`applied[].text`, `hints[].text`, `adjustments[].text` and the order's `promotionAdjustments[].text`. The structured
fields (`hints[].hint.missing[].currencyId`, `applied.currencyId`) still carry `USD` — hide them as you hide every
`currencyId`. `name` and `description` are typed by the office as they want.

## 14. Q29 — the unfinished sentence of §2

**You read it right.** 2 boxes of Krem A = 24 pieces earn 2 free pieces («10 + 1», repeating), the customer limit
allows only 1 more application, so the free line of 2 is cut to 1 (`GIFT_TRIMMED`, `CUSTOMER_LIMIT_REACHED`) and the
order gets `times: 1`, `giftEntitled: 1`.

## 15. How to verify (on a deployed server, with the web panel)

1. A `GIFT` `LIST` promotion «10 + 1» with Krem A and Krem B as free goods. `evaluate` with 10 pieces of Krem A →
   `gifts[0].productId` = Krem A (rule 3: only Krem A is bought), `subtotalAmount` = `totalAmount` = 10 × price,
   `discountAmount: 0`.
2. Add a free Krem B line (1 piece) and 20 pieces of Krem A → `gifts[0].productId` = Krem B, `qtyDue: 1` (rule 2);
   `applied.value` = the price of 1 Krem B.
3. A `DISCOUNT_PERCENT` 5 % promotion reached → `discountAmount` = 5 % of the counted lines,
   `totalAmount = subtotalAmount − discountAmount`; the order's `totalAmount` is the same.
4. A `LIST` promotion with one free product: `POST /eshop/orders` with the condition goods and **no** free line →
   `201`, `items[]` ends with the free line (`free: true`), `promotionAdjustments[]` has `GIFT_ADDED` / `AUTO_ADDED`
   with `key` = the number of lines you sent. Web: the order shows the free line.
5. A `LIST` promotion with two free products, neither bought → order without a free line → saved without one; with «Лимит
   на клиента» set, the list shows `timesLeft` one less (the promotion was applied, Q20).
6. A `FIXED_PRICE` promotion priced in USD → `summary` has no «USD»; in UZS it keeps «UZS».
7. Two lines of one product and unit (paid + `GIFT`) → `evaluate` `lines[]` has the free one by its `key`; the order
   keeps two lines.

## 16. Change list

| What | Change | V-number | Request |
|---|---|---|---|
| `EshopPromotionEvaluateOut` | + `subtotalAmount`, `discountAmount`, `totalAmount`, `currencyId` | none | Q16 |
| `EshopPromotionGiftDue` | `productId` rule (1)–(5); `qtyDue` = on top of the cart's free lines | none | Q17 |
| `POST /eshop/orders` | adds a due one-choice free line; `promotionAdjustments[]` `kind: GIFT_ADDED`, `reason: AUTO_ADDED` (new values) | none | Q20 |
| `/eshop/promotions/**` texts, order `promotionAdjustments[].text` | a USD amount without its code | none | Q28 |
| Docs | §25 example corrected (`value`, `productId`, texts) | — | Q17, Q25 |

## 17. Open

- **Open (owner):** the deploy date and servers (with the promotions update).
- **Open (owner):** the test promotions on the Djolis tenant (Q27).
