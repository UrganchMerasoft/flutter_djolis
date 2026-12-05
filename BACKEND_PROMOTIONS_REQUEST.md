# Djolis (`flutter_djolis`) — questions on the promotions update («Акции»)

**From:** mobile team, Djolis app
**About:** `eshop-djolis-app-update-2026-12-05-promotions.md` (main document §25)
**Date:** 2026-12-05
**Server checked:** none — the update is not deployed yet, so everything below comes from reading the document and
our own code.

Numbering continues `BACKEND_QUESTIONS.md` (Q1–Q15). Section numbers (§2 … §14) refer to the update document.

---

## Status 2026-12-05 (evening) — answered

Answers: `eshop-djolis-app-update-2026-12-05-promotions-answers.md` (main document §25.11). Backend changes for them
are coded and **not deployed**; they will be deployed together with the promotions update.

| # | Answer |
|---|---|
| Q16 | `evaluate` + `subtotalAmount`, `discountAmount`, `totalAmount`, `currencyId`; check the `CASHBACK` wallet and the credit limit against `totalAmount` |
| Q17 | The example was wrong. `productId` rule (1)–(5); `qtyDue` = to add **on top of** the free lines already on the cart |
| Q18 | Two lines are accepted, never merged. Cart key = product + unit + `promoRole` + `promoId` |
| Q19 | Explicit base `uomId` is accepted |
| Q20 | Owner: the order **adds** a one-choice gift itself (`GIFT_ADDED` / `AUTO_ADDED`). If the customer must choose and does not, the gift is lost and the limit is still used → warn «Вы не выбрали подарок» (do not block) |
| Q21 | Add the gift back; the customer cannot refuse a one-choice gift |
| Q22 | Owner: one cart, dialog «Перенести» / «Начать заново». Goods outside `products[]` are allowed as ordinary lines |
| Q23 | Screen rule only: checkout lines are read-only; changes are made on «Итог» |
| Q24 | Our proposal accepted. Gross sum with «≈», no own `CASHBACK` pre-check; a `4xx` is not a failure |
| Q25 | `value` = what is already on free lines × the free line's price. «Ваша выгода» = sum of `applied[].value` in the answer's currency |
| Q26 | Every order answer (create, list, detail) carries the fields. Old orders: `free: false`, `discountAmount` = stored discount, `totalAmount` after the office discount |
| Q27 | **Open (owner)** — after the deploy |
| Q28 | Owner: USD amounts are written without the code; other currencies as «120000 UZS» |
| Q29 | Read right |

Still open: the deploy date and server, and the test promotions (Q27).

---

## Status 2026-12-05 — what was open (as sent)

**P1 = it changes how we build the cart or the order; we need it before we write that part.**

| # | Priority | Short |
|---|---|---|
| Q16 | P1 | `evaluate` has no total — what does the «Итог» step show |
| Q17 | P1 | `gifts[].productId`: the example contradicts the rule |
| Q18 | P1 | A paid line and a free line of the same product in the same unit |
| Q19 | P1 | Free line with an explicit base `uomId` |
| Q20 | P1 | An unclaimed gift at checkout — lost, or added by the server |
| Q21 | P1 | The customer deletes a gift the app added by itself |
| Q22 | P1 | An ordinary cart that is not empty + «Заказать по акции» |
| Q23 | P1 | What «locked» lines at checkout mean |
| Q24 | P1 | `evaluate` fails (network, 5xx) — may the customer still order |
| Q25 | P2 | `applied.value` — earned or given |
| Q26 | P2 | `free` / `discountAmount` / `amountTotal` «null outside orders» |
| Q27 | P2 | Test promotions on the Djolis tenant after the deploy |
| Q28 | P3 | Currency in server texts |
| Q29 | P3 | §2: unfinished sentence |

## 0. How to answer

Inline under each question is fine: `Q16: yes, we add totalAmount to evaluate`.

---

## 1. [P1] The cart and the «Итог» step

- **Q16 [P1]** `POST /eshop/promotions/evaluate` gives `applied[]`, `lines[]`, `adjustments[]` and `gifts[]`, but
  **no total**: no sum before promotions, no discount sum, no sum to pay. §9 rule 1 says never to compute a discount
  or a total on the phone, but the cart and the «Итог» step must show what the customer will pay. We also need this
  sum before sending the order:
  - the `CASHBACK` payment check (we compare the wallet with the cart sum; §1 says the server now checks the sum
    **after** promotions, so with the gross sum we would block an order the server would accept);
  - the credit limit.

  Can `evaluate` return `totalAmount` (after promotions), the discount sum and `currencyId`, the same way the
  order answer does? If not, which figure should the app show in the cart?

- **Q17 [P1]** §7, `gifts[]`. The rule says `productId` is set when «exactly one of them is bought». In the
  example, `allowedProductIds: [1001, 1002]`, `boughtProductIds: [1001]` (exactly one is bought), yet
  `productId: null`. Which one is right? If the rule is right, the app would add a free Krem A by itself, while the
  customer has already picked a free Krem B. Is `productId` null because a free line already exists for this
  promotion? Please state the exact rule.

- **Q18 [P1]** The customer buys Krem A in pieces (base unit) and the free item is also Krem A in pieces. Then
  `items[]` has two lines with the same `productId` and the same `uomId`, one paid and one with
  `promoRole: GIFT`. Does the server accept this in `evaluate` and in `POST /eshop/orders`, or does it merge or
  refuse lines with the same product and unit? (Our cart is keyed by product + unit today, so we must change it
  either way. We need to know whether the server treats them as two lines.)

- **Q19 [P1]** Free lines «in the base unit». We always send `uomId` explicitly, also for the base unit (the base
  unit's own id from `units[]`). Is a `GIFT` line with an explicit base `uomId` accepted, or must `uomId` be null /
  absent on a free line?

## 2. [P1] Gifts the customer did not pick

- **Q20 [P1]** `evaluate` says `giftUnclaimed: 1` and the customer sends the order without picking the gift. Is the
  gift simply **lost** (the order is saved without it), or does the server add a free line itself when exactly one
  item is possible (`gifts[].productId` set)? If it is lost, should the app warn before «Оформить заказ» («Вы не
  выбрали подарок»), or block the order?

- **Q21 [P1]** When `gifts[].productId` is set, §7 / §9 rule 2 say the app adds the free line by itself. The
  customer then deletes it. On the next `evaluate` the same row comes back. Should the app add it again (the customer
  cannot get rid of it), or remember that the customer removed it and only show «Выбрать подарок»? We would prefer the
  second option. Is that fine for the owner?

## 3. [P1] The promotion cart

- **Q22 [P1]** §9 rule 5 covers a cart started from **another promotion** (ask whether to replace it). What should
  happen when the customer has an **ordinary** cart with goods in it and taps «Заказать по акции»?
  1. Replace the cart (the ordinary goods are lost).
  2. Keep the goods and set `promotionId` on the same cart.
  3. Keep two carts (ordinary and promotion) separately.

  Also: may a promotion cart (with `promotionId`) contain goods **outside** the card's `products[]`? Does the server
  accept them, and do they go on the order as ordinary lines?

- **Q23 [P1]** §10.2.3: «Оформить заказ» opens checkout «with these lines **locked**». Does this mean the customer
  cannot change quantities or delete lines at checkout and must go back to «Итог» to do it? Or does the server need
  the lines unchanged for some reason? Can the customer still change the quantity of a free line at checkout?

- **Q24 [P1]** `evaluate` fails: no network, timeout, `5xx`. May the customer still send the order? (The order runs
  the engine anyway.) Our proposal: allow it, and show a quiet line «Акции будут рассчитаны при оформлении». A free
  line the customer picked earlier stays in the cart and the order cuts it if needed. Is that fine?

## 4. [P2] Fields

- **Q25 [P2]** `applied.value` (§7) and `promotions[].value` (§2): «what it gave». In the `evaluate` example
  `giftEntitled: 2`, `giftGiven: 1` and `value: 126.00`, while in the order example one free Krem B gives
  `value: 10.50`. Is `value` counted on what was **earned** or on what is **already on free lines**? And at which
  price (the gift product's price for this customer)? We want to show «Ваша выгода: …».

- **Q26 [P2]** §2: line `free`, `discountAmount` and `amountTotal` are «null outside orders». Which answers are
  «outside orders»? Do the order **list** (`GET /eshop/orders`) and the order detail carry them? Orders saved before
  the deploy: will they come with `free: false`, `discountAmount: 0` and `amountTotal = amount`, or with null?

## 5. [P2] Testing

- **Q27 [P2]** After the deploy, can the office set up the §12 test promotions on the Djolis tenant for our test
  customer, one of each:
  - `GIFT` + `LIST`
  - `GIFT` + `SAME_PRODUCT`
  - `DISCOUNT_PERCENT`
  - one standalone promotion
  - one with «Лимит на клиента» 1 per month

  Please send the deploy date and the server (§14).

## 6. [P3] Small

- **Q28 [P3]** The app never shows USD on screen (owner's rule; we hide it through `currencyId`). Server texts
  (`text`, `summary`, hints such as «Yana 120 000 so'mlik xarid qiling») are shown as they come. How is the currency
  written in them? Can a text name USD or «у.е»? If so, can the server leave the currency out of the text for USD?

- **Q29 [P3]** §2, before the order answer example: «one free Krem B sent 2 → cut to…» — the sentence is
  unfinished. Do we read it right? 24 pieces earn 2 free pieces, the customer limit allows 1 application, so the
  free line of 2 is cut to 1 (`GIFT_TRIMMED`, `CUSTOMER_LIMIT_REACHED`).
