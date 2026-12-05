import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/promotions_api.dart';
import '../models/cart_line.dart';
import '../models/promotion_evaluation.dart';
import 'api_exception.dart';
import 'cart_store.dart';
import 'parsing.dart';
import 'promotion_cart_sync.dart';
import 'promotions_store.dart';

/// Savatdagi aksiya hisobining holati.
enum PromotionCartStatus {
  /// So'rov yo'q: savat bo'sh yoki hali faollashtirilmagan.
  idle,

  /// So'rov ketgan yoki debounce kutilmoqda.
  loading,

  /// [PromotionCartController.result] bor ([PromotionCartController.isFresh]
  /// bilan joriy savatnikimi tekshiriladi).
  ready,

  /// Tarmoq / timeout / `5xx` (javoblar §9): buyurtma baribir mumkin, aksiya
  /// buyurtmada hisoblanadi.
  failed,

  /// Kodsiz `404`: server hali deploy qilinmagan, sessiya davomida qayta
  /// so'ralmaydi.
  unsupported,

  /// Boshqa `4xx` (`ESHOP_NO_PRICE`, `ESHOP_NO_ROUTE_WAREHOUSE`,
  /// `403 CUSTOMER_BLOCKED`, ...): sabab [PromotionCartController.rejection] da.
  rejected,
}

/// Savatdagi aksiya hisobini (`POST /eshop/promotions/evaluate`) yangi holda
/// ushlab turadi.
///
/// Faol ([activate]) bo'lganda savatning har o'zgarishi [debounce] dan keyin
/// bitta so'rov beradi. Javob kelganda savat boshqa bo'lib qolgan bo'lsa (yangi
/// so'rov allaqachon navbatda) — **tashlanadi**: `gifts[].qtyDue` mavjud bepul
/// qatorlar **ustiga** qo'shiladi (javoblar §2), eski javobni qo'llash sovg'ani
/// ikkilantirib yuboradi.
///
/// Bitta tovarli sovg'a (`gifts[].productId`) ilovaning o'zi tomonidan
/// qo'shiladi va o'chirilsa qayta qo'shiladi (javoblar §5–§6). Server har safar
/// yana nimadir so'rasa cheksiz sikl bo'lmasligi uchun ketma-ket
/// avto-o'zgarishlar [_maxAutoChanges] bilan cheklangan.
///
/// Hech qanday xato tashqariga chiqmaydi: holat [status] da.
class PromotionCartController extends ChangeNotifier {
  PromotionCartController({
    required CartStore cart,
    required PromotionsApi api,
    required PromotionsStore promotions,
    Duration debounce = const Duration(milliseconds: 500),
  })  : _cart = cart,
        _api = api,
        _promotions = promotions,
        _debounce = debounce;

  /// Ketma-ket avto-o'zgarishlar chegarasi (sikl himoyasi).
  static const int _maxAutoChanges = 3;

  final CartStore _cart;
  final PromotionsApi _api;
  final PromotionsStore _promotions;
  final Duration _debounce;

  PromotionCartStatus _status = PromotionCartStatus.idle;
  PromotionEvaluation? _result;
  int? _resultRevision;
  ApiException? _rejection;
  String? _notice;

  int _activeCount = 0;
  Timer? _timer;
  bool _disposed = false;

  /// Har yangi so'rovda oshadi: eski so'rovning javobi tanib olinadi.
  int _seq = 0;

  /// Ketma-ket avto-o'zgarishlar soni.
  int _autoChanges = 0;

  /// Oxirgi o'z `replaceLines` imizdan keyingi `cart.revision`. Javob boshqa
  /// revision uchun kelgan bo'lsa, savatni oradan kimdir boshqa o'zgartirgan:
  /// [_autoChanges] nollanadi.
  int? _ownRevision;

  /// [_onCartChanged] oxirgi ko'rgan `cart.revision`. `revision` oshmagan
  /// xabar (masalan [CartStore.beginOrder]) qatorlarni o'zgartirmagan — yangi
  /// so'rov kerak emas.
  int? _seenRevision;

  /// Ruling B: kartochkasi shu sessiyada allaqachon so'ralgan aksiyalar.
  /// Kartochka sovg'a tovarini bermasa (yoki yiqilsa) ham har `evaluate` da
  /// qayta so'ralmaydi. Aksiya tugaganda (`forget`) id chiqariladi.
  final Set<int> _detailTried = {};

  PromotionCartStatus get status => _status;

  /// Oxirgi muvaffaqiyatli javob ([resultRevision] dagi savat uchun). Keyingi
  /// so'rov yiqilsa ham saqlanadi; joriy savatnikimi — [isFresh].
  PromotionEvaluation? get result => _result;
  int? get resultRevision => _resultRevision;

  /// [PromotionCartStatus.rejected] sababi (`message` UI'da ko'rsatiladi).
  ApiException? get rejection => _rejection;

  /// Bir martalik matn (`ESHOP_PROMOTION_ENDED` xabari); UI ko'rsatgach
  /// [clearNotice] chaqiradi.
  String? get notice => _notice;

  /// [result] aynan hozirgi savatniki.
  bool get isFresh =>
      _status == PromotionCartStatus.ready && _resultRevision == _cart.revision;

  /// Savatni ko'rsatadigan ekran ochildi (savat tab, «Итог», checkout).
  /// Hisoblagichli: har [activate] ga bitta [deactivate]. Birinchisi darhol
  /// so'raydi.
  void activate() {
    if (_disposed) return;
    _activeCount++;
    if (_activeCount != 1) return;
    _seenRevision = _cart.revision;
    _cart.addListener(_onCartChanged);
    unawaited(_evaluate());
  }

  /// Ekran yopildi. Oxirgisidan keyin savat o'zgarishi so'rov bermaydi; yo'ldagi
  /// javob baribir (eskirmagan bo'lsa) qabul qilinadi.
  void deactivate() {
    if (_disposed || _activeCount == 0) return;
    _activeCount--;
    if (_activeCount != 0) return;
    _cart.removeListener(_onCartChanged);
    _timer?.cancel();
    _timer = null;
  }

  /// Debounce siz darhol so'raydi (masalan «Qayta urinish»). Xato tashlamaydi.
  Future<void> refreshNow() => _evaluate();

  void clearNotice() {
    if (_notice == null) return;
    _notice = null;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_activeCount > 0) _cart.removeListener(_onCartChanged);
    _activeCount = 0;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onCartChanged() {
    if (_disposed || _status == PromotionCartStatus.unsupported) return;
    if (_cart.revision == _seenRevision) return;
    _seenRevision = _cart.revision;
    _timer?.cancel();
    _timer = null;
    if (_cart.isEmpty) {
      _setIdle();
      return;
    }
    _timer = Timer(_debounce, () {
      _timer = null;
      unawaited(_evaluate());
    });
    if (_status != PromotionCartStatus.loading) {
      _status = PromotionCartStatus.loading;
      _notify();
    }
  }

  void _setIdle() {
    _seq++; // yo'ldagi javob endi kerak emas
    _status = PromotionCartStatus.idle;
    _result = null;
    _resultRevision = null;
    _rejection = null;
    _notify();
  }

  /// Javob hali kerakmi: undan keyin yangi so'rov ketmagan va savat o'sha-o'sha.
  bool _isCurrent(int seq, int revision) =>
      !_disposed && seq == _seq && _cart.revision == revision;

  /// So'rov yuboradi va javobni qo'llaydi. Hech qachon xato tashlamaydi.
  Future<void> _evaluate() async {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _status == PromotionCartStatus.unsupported) return;
    if (_cart.isEmpty) {
      _setIdle();
      return;
    }

    final seq = ++_seq;
    final revision = _cart.revision;
    final sent = List<CartLine>.of(_cart.lines);
    final promotionId = _cart.promotionId;
    if (_status != PromotionCartStatus.loading) {
      _status = PromotionCartStatus.loading;
      _notify();
    }

    try {
      final result = await _api.evaluate(promotionId: promotionId, lines: sent);
      if (!_isCurrent(seq, revision)) return _staleDropped(seq);

      await _loadMissingGiftProducts(result);
      if (!_isCurrent(seq, revision)) return _staleDropped(seq);

      _result = result;
      _resultRevision = revision;
      _rejection = null;
      _status = PromotionCartStatus.ready;

      final next = applyPromotionResult(
        sent: sent,
        current: List<CartLine>.of(_cart.lines),
        result: result,
        product: _promotions.giftProduct,
      );
      if (next != null) await _applyOwnChange(revision, next);
      _notify();
    } on ApiException catch (e) {
      if (!_isCurrent(seq, revision)) return _staleDropped(seq);
      await _onApiError(e, revision, promotionId);
    } catch (e) {
      // `SessionExpired` (login oqimi o'zi ishlaydi) yoki kutilmagan xato:
      // aksiya buyurtmada baribir hisoblanadi.
      if (!_isCurrent(seq, revision)) return _staleDropped(seq);
      debugPrint('PromotionCartController: evaluate yiqildi ($e)');
      _status = PromotionCartStatus.failed;
      _rejection = null;
      _notify();
    }
  }

  /// Eskirgan javob tashlandi. Faol bo'lsak yangi so'rov allaqachon navbatda
  /// (savat tinglovchisi); faol bo'lmasak hech narsa kutilmaydi.
  void _staleDropped(int seq) {
    if (_disposed || seq != _seq || _timer != null) return;
    if (_activeCount == 0) {
      _status = PromotionCartStatus.idle;
      _notify();
    }
  }

  /// Ruling B: `productId` li sovg'a tovari keshda yo'q bo'lsa, aksiya
  /// kartochkasi sessiyada bir marta so'raladi (xatosi e'tiborsiz, [_detailTried]).
  /// Baribir topilmasa, o'sha sovg'a o'tkazib yuboriladi — buyurtmada server
  /// uni o'zi qo'shadi.
  Future<void> _loadMissingGiftProducts(PromotionEvaluation result) async {
    final missing = <int>{
      for (final g in result.gifts)
        if (g.productId case final int productId
            when g.qtyDue > 0 &&
                !_detailTried.contains(g.promotionId) &&
                _promotions.giftProduct(g.promotionId, productId) == null)
          g.promotionId,
    };
    for (final id in missing) {
      _detailTried.add(id);
      try {
        await _promotions.detail(id);
      } catch (e) {
        debugPrint(
            'PromotionCartController: aksiya $id kartochkasi olinmadi ($e)');
      }
    }
  }

  /// Buyurtma yo'lda (`clientRequestId` olingan, javob hali yo'q yoki
  /// yo'qolgan): savatga yozib bo'lmaydi. Qatorlar o'zgarsa barmoq izi ham
  /// o'zgaradi, retry yangi UUID oladi va saqlangan buyurtma ikkilanadi.
  bool get _orderPending => _cart.pendingOrderId != null;

  /// Javobni savatga yozadi — ketma-ket [_maxAutoChanges] martagacha.
  /// Buyurtma yo'lda bo'lsa yozmaydi ([_orderPending]); natija baribir
  /// [result] da ko'rsatiladi.
  Future<void> _applyOwnChange(int revision, List<CartLine> next) async {
    if (_orderPending) {
      debugPrint('PromotionCartController: buyurtma yo\'lda — savat '
          'o\'zgartirilmaydi');
      return;
    }
    if (revision != _ownRevision) _autoChanges = 0;
    if (_autoChanges >= _maxAutoChanges) {
      debugPrint(
          'PromotionCartController: ketma-ket $_autoChanges avto-o\'zgarish — '
          'savat endi o\'zgartirilmaydi (sikl himoyasi)');
      return;
    }
    _autoChanges++;
    try {
      await _cart.replaceLines(next);
      _ownRevision = _cart.revision;
    } catch (e) {
      debugPrint('PromotionCartController: savatga yozilmadi ($e)');
    }
  }

  Future<void> _onApiError(
      ApiException e, int revision, int? sentPromotionId) async {
    if (e.isEndpointMissing) {
      _status = PromotionCartStatus.unsupported;
      _rejection = null;
      _timer?.cancel();
      _timer = null;
      _notify();
      return;
    }

    if (e.isPromotionGone) {
      final id = parseIntField(e.extra['promotionId']) ?? sentPromotionId;
      // Buyurtma yo'lda: aksiyani savatdan olmaymiz (barmoq izi o'zgaradi).
      // Buni buyurtma javobi hal qiladi (checkout'dagi `409` ishlovi).
      if (id != null && !_orderPending) {
        try {
          await _cart.dropPromotion(id);
        } catch (err) {
          debugPrint('PromotionCartController: aksiya olib tashlanmadi ($err)');
        }
        _promotions.forget(id);
        _detailTried.remove(id);
      }
      _notice = e.message;
      if (_disposed) return;
      if (_cart.revision != revision) {
        // Savat o'zgardi (aksiya va sovg'alari ketdi) — qayta hisoblaymiz.
        await _evaluate();
        return;
      }
      // Olib tashlanadigan narsa topilmadi: qayta so'rasak o'sha javob
      // keladi va sikl bo'ladi.
      _status = PromotionCartStatus.rejected;
      _rejection = e;
      _notify();
      return;
    }

    if (e.status >= 500 || e.isRateLimited) {
      // `ApiClient` timeout / ulanish xatosini `503` ga aylantiradi. `429` —
      // vaqtinchalik cheklov, savatning xatosi emas: `rejected` emas, `failed`.
      _status = PromotionCartStatus.failed;
      _rejection = null;
    } else {
      _status = PromotionCartStatus.rejected;
      _rejection = e;
    }
    _notify();
  }
}
