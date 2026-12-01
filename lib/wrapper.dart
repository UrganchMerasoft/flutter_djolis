import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/session.dart';
import 'core/update_gate.dart';
import 'screens/eshop/eshop_login_page.dart';
import 'screens/eshop/eshop_shell.dart';
import 'screens/eshop/eshop_update_page.dart';

/// Ilovaning ildiz yo'naltiruvchisi.
///
/// Endi `/eshop` sessiyasiga qaraydi, eski `settings.token` ga emas. Eski
/// token `prefs` dan o'chirilgan (`migrateLegacyPrefs`) va eski server bilan
/// gaplashadigan kod qolmadi — ya'ni ikkita sessiya tushunchasi yo'q.
///
/// [Session] ildizda bir marta tiklanadi (`main.dart`) va `ChangeNotifier`
/// sifatida tarqatiladi: kirish yoki chiqish darhol shu yerda ko'rinadi,
/// qo'lda `Navigator` bilan almashtirish kerak emas.
///
/// Mijoz (end-customer) tarmog'i yo'q: yangi backendda bu oqim 5-fazada
/// butunlay boshqacha quriladi (Q135).
class Wrapper extends StatelessWidget {
  const Wrapper({super.key});

  @override
  Widget build(BuildContext context) {
    // Yangilash to'sig'i hammasidan ustun: server `426` qaytargan bo'lsa,
    // na shell, na login ekranining ma'nosi bor — ularning har bir
    // so'rovi o'sha javobga uriladi.
    if (context.watch<UpdateGate>().required) return const EshopUpdatePage();

    final session = context.watch<Session>();
    if (session.isLoggedIn) return const EshopShell();
    // Ofis sessiyani yopgan bo'lsa (N15) login ekrani sababini aytadi.
    return EshopLoginPage(sessionEndedNotice: session.endedNotice);
  }
}
