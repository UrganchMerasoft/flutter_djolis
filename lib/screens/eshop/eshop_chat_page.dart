import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import 'eshop_theme.dart';

/// Chat bo'limi — eski ilovadagi holida: **hali ishga tushmagan** bo'lim.
///
/// Eski `my_chat_page.dart` da ham shunchaki "tez orada" yozuvi turgan,
/// hech qanday backend chaqiruvi bo'lmagan. Shuning uchun `/eshop` ga
/// o'tishda bu bo'lim hech narsani yo'qotmaydi: u na eski, na yangi
/// serverga bog'lanadi.
///
/// Bo'lim o'zi pastki panelda turibdi, chunki eski ilovada ham o'sha
/// joyda edi — tab panelidan olib tashlansa, qolgan bo'limlarning tartibi
/// ham o'zgarib ketardi.
class EshopChatPage extends StatelessWidget {
  const EshopChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(context, title: tr(context, 'home_akt'), centerTitle: true),
      body: Center(
        child: GlassCard(
          key: const Key('chat-soon'),
          margin: const EdgeInsets.symmetric(horizontal: 32),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          borderRadius: 20,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chat_bubble_outline,
                size: 36,
                color: Colors.grey.shade600,
              ),
              const SizedBox(height: 12),
              Text(
                tr(context, 'soon'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color.fromRGBO(26, 58, 93, 1),
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
