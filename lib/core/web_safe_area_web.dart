import 'package:flutter/painting.dart';
import 'package:web/web.dart' as web;

web.HTMLDivElement? _probe;

/// Brauzerning `env(safe-area-inset-*)` qiymatlarini piksellarda o'qiydi.
///
/// `env()` ni JS dan to'g'ridan-to'g'ri o'qib bo'lmaydi, shuning uchun
/// ko'rinmas `div` ga padding sifatida beriladi va hisoblangan qiymat
/// olinadi.
EdgeInsets readCssSafeAreaInsets() {
  final body = web.document.body;
  if (body == null) return EdgeInsets.zero;
  _ensureViewportFitCover();

  var probe = _probe;
  if (probe == null) {
    probe = web.document.createElement('div') as web.HTMLDivElement;
    final style = probe.style;
    style.setProperty('position', 'fixed');
    style.setProperty('top', '0');
    style.setProperty('left', '0');
    style.setProperty('visibility', 'hidden');
    style.setProperty('pointer-events', 'none');
    style.setProperty('padding-top', 'env(safe-area-inset-top)');
    style.setProperty('padding-right', 'env(safe-area-inset-right)');
    style.setProperty('padding-bottom', 'env(safe-area-inset-bottom)');
    style.setProperty('padding-left', 'env(safe-area-inset-left)');
    _probe = probe;
  }
  if (!probe.isConnected) body.append(probe);

  final computed = web.window.getComputedStyle(probe);
  double px(String property) =>
      double.tryParse(
        computed.getPropertyValue(property).replaceAll('px', '').trim(),
      ) ??
      0;

  return EdgeInsets.fromLTRB(
    px('padding-left'),
    px('padding-top'),
    px('padding-right'),
    px('padding-bottom'),
  );
}

/// `viewport-fit=cover` ni viewport tegiga qaytaradi.
///
/// Flutter web ishga tushganda `index.html` dagi `<meta name="viewport">`
/// ni **o'chirib**, o'zinikini qo'yadi — unda `viewport-fit=cover` yo'q
/// (`full_page_embedding_strategy.dart`, `_applyViewportMeta`). Busiz iOS
/// barcha `env(safe-area-inset-*)` uchun `0` qaytaradi va pastki panel
/// home indicator ostida qoladi. Shuning uchun qiymat Flutter qo'ygan tegga
/// qo'shiladi; qolgan sozlamalariga tegilmaydi.
void _ensureViewportFitCover() {
  final metas = web.document.querySelectorAll('meta[name="viewport"]');
  for (var i = 0; i < metas.length; i++) {
    final meta = metas.item(i) as web.Element?;
    if (meta == null) continue;
    final content = meta.getAttribute('content') ?? '';
    if (!content.contains('viewport-fit')) {
      meta.setAttribute(
        'content',
        content.isEmpty ? 'viewport-fit=cover' : '$content, viewport-fit=cover',
      );
    }
  }
}
