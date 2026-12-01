import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'web_safe_area_stub.dart'
    if (dart.library.js_interop) 'web_safe_area_web.dart';

/// iPhone'ning pastki "home indicator" zonasini Flutter web'ga yetkazadi.
///
/// ## Nega kerak
///
/// Flutter web brauzerning xavfsiz zonasini (`env(safe-area-inset-*)`)
/// o'qimaydi: `MediaQuery.padding` webda doim nol. Natijada asosiy ekranga
/// qo'shilgan PWA'da pastki panel ekranning eng chetiga, home indicator
/// chizig'ining ostiga tushib qoladi. Ilovadagi `SafeArea` lar (masalan
/// `EshopBottomBar`) to'g'ri yozilgan — ularga shunchaki raqam yetmaydi.
///
/// Bu widget CSS qiymatini o'qib, `MediaQuery` ga qo'shadi; shundan keyin
/// har bir `SafeArea` webda ham mobil ilovadagidek ishlaydi.
///
/// ## Nega tepa olinmaydi
///
/// `index.html` da status bar `black` (shaffof emas): iOS sahifani status
/// bar'ning **ostidan** boshlaydi, ya'ni tepa allaqachon xavfsiz. Tepani
/// ham qo'shish sarlavha ustida ikkinchi bo'sh joy qoldirishi mumkin edi.
///
/// Faqat webda o'raladi (`main.dart` dagi `builder`); mobil ilovaga tegmaydi.
class WebSafeAreaInsets extends StatefulWidget {
  const WebSafeAreaInsets({super.key, required this.child});

  final Widget child;

  @override
  State<WebSafeAreaInsets> createState() => _WebSafeAreaInsetsState();
}

class _WebSafeAreaInsetsState extends State<WebSafeAreaInsets>
    with WidgetsBindingObserver {
  EdgeInsets _css = EdgeInsets.zero;

  final List<Timer> _rereads = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _css = readCssSafeAreaInsets();
    // `viewport-fit=cover` qo'yilgandan keyin brauzer `env()` ni darhol
    // emas, keyingi layoutda yangilaydi; ilova ochilishida esa o'lcham
    // o'zgarmaydi va `didChangeMetrics` kelmaydi. Shuning uchun bir necha
    // marta qayta o'qiladi.
    for (final ms in const [50, 250, 750, 2000]) {
      _rereads.add(Timer(Duration(milliseconds: ms), _reread));
    }
  }

  @override
  void dispose() {
    for (final t in _rereads) {
      t.cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Telefon burilganda yoki oyna o'lchami o'zgarganda zona ham o'zgaradi.
  @override
  void didChangeMetrics() => _reread();

  void _reread() {
    if (!mounted) return;
    final next = readCssSafeAreaInsets();
    if (next != _css) setState(() => _css = next);
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: withCssSafeArea(MediaQuery.of(context), _css),
      child: widget.child,
    );
  }
}

/// [css] dagi pastki va yon zonalarni [data] ga qo'shadi.
///
/// Flutter qoidasi saqlanadi: `padding = viewPadding - viewInsets`. Ya'ni
/// klaviatura ochiq bo'lsa pastki `padding` nolga tushadi va panel bilan
/// klaviatura orasida bo'sh chiziq qolmaydi.
@visibleForTesting
MediaQueryData withCssSafeArea(MediaQueryData data, EdgeInsets css) {
  final view = EdgeInsets.fromLTRB(
    math.max(data.viewPadding.left, css.left),
    data.viewPadding.top,
    math.max(data.viewPadding.right, css.right),
    math.max(data.viewPadding.bottom, css.bottom),
  );
  final insets = data.viewInsets;
  return data.copyWith(
    viewPadding: view,
    padding: EdgeInsets.fromLTRB(
      math.max(0.0, view.left - insets.left),
      data.padding.top,
      math.max(0.0, view.right - insets.right),
      math.max(0.0, view.bottom - insets.bottom),
    ),
  );
}
