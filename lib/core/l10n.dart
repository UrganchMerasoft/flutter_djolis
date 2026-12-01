import 'package:flutter/widgets.dart';

import '../app_localizations.dart';

/// Tarjima uchun qisqa yozuv.
///
/// Ekranlarda matn ko'p, va har safar
/// `AppLocalizations.of(context).translate('kalit')` deb yozilsa, qator
/// ikkiga bo'linib ketadi va matnning o'zi ko'rinmay qoladi. Shuning
/// uchun `tr(context, 'kalit')`.
String tr(BuildContext context, String key) =>
    AppLocalizations.of(context).translate(key);

/// O'rinbosarli tarjima: `tr` ning `{nom}` larni almashtiradigan varianti.
///
/// Bo'laklarni kodda ulash o'rniga shu ishlatiladi — so'z tartibi tilga
/// qarab o'zgaradi va u tarjima faylida hal qilinishi kerak.
String trp(BuildContext context, String key, Map<String, Object?> params) =>
    AppLocalizations.of(context).translateWith(key, params);
