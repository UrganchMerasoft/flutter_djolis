import 'package:awesome_dialog/awesome_dialog.dart';
import 'package:flutter/material.dart';

import '../app_localizations.dart';
import 'bank_result.dart';

/// Foydalanuvchiga ko'rsatiladigan xato matni.
///
/// Tartib: kodga xos tarjima -> `reason` tarjimasi -> bankning `message` i ->
/// umumiy matn. Hech qachon bo'sh matn qaytmaydi.
///
/// `e`, `response.body`, URL va IP bu yerga umuman kirmaydi — [BankResult]
/// ularni saqlamaydi.
String paymentErrorText(BuildContext context, BankResult result) {
  final l10n = AppLocalizations.of(context);

  final code = result.codeAsInt;
  if (code != null) {
    final byCode = _translateOrNull(l10n, 'pay_err_code_$code');
    if (byCode != null) return byCode;
  }

  final reason = result.reason;
  if (reason != null) {
    final byReason = _translateOrNull(l10n, 'pay_err_$reason');
    if (byReason != null) return byReason;
  }

  // Notanish `reason` yoki eski server buildi — bankning o'z matni
  // (u BankResult ichida allaqachon maskalangan).
  if (result.message.isNotEmpty) return result.message;

  return l10n.translate('unknown_error');
}

/// Pul yechilgan, lekin bazaga yozilmagan holat.
///
/// Bu dialogda qayta to'lash tugmasi **bo'lmaydi** — retry kartadan ikkinchi
/// marta yechadi. `transferId` supportga murojaat qilish uchun ko'rsatiladi.
void showPaidNotSavedDialog(
  BuildContext context,
  BankResult result, {
  String? transferId,
}) {
  final l10n = AppLocalizations.of(context);

  final buffer = StringBuffer(paymentErrorText(context, result));
  final id = transferId ?? result.transferId;
  if (id != null && id.isNotEmpty) {
    buffer.write('\n\n${l10n.translate("transfer_id_label")}: $id');
  }

  AwesomeDialog(
    context: context,
    dialogType: DialogType.warning,
    animType: AnimType.rightSlide,
    dismissOnTouchOutside: false,
    title: l10n.translate('payment_support_title'),
    desc: buffer.toString(),
    descTextStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
    btnOkOnPress: () {},
  ).show();
}

/// Oddiy to'lov xatosi dialogi (qayta urinish mumkin bo'lgan holatlar).
void showPaymentErrorDialog(BuildContext context, BankResult result) {
  final l10n = AppLocalizations.of(context);

  AwesomeDialog(
    context: context,
    dialogType: DialogType.error,
    animType: AnimType.rightSlide,
    title: l10n.translate('payment_error_title'),
    desc: paymentErrorText(context, result),
    descTextStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
    btnOkOnPress: () {},
  ).show();
}

/// `translate` topilmagan kalit uchun "???" qaytaradi — uni yo'q deb hisoblaymiz.
String? _translateOrNull(AppLocalizations l10n, String key) {
  final value = l10n.translate(key);
  if (value.isEmpty || value == '???') return null;
  return value;
}
