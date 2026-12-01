import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n.dart';
import '../../core/update_gate.dart';
import 'eshop_theme.dart';

/// «Ilovani yangilang» — butun ilova o'rnini egallaydigan to'siq.
///
/// Server `426 APP_VERSION_UNSUPPORTED` qaytargach ko'rsatiladi. Orqaga
/// qaytish yo'li **ataylab yo'q**: server endi hech bir so'rovni qabul
/// qilmaydi, ya'ni mijozni ilovaga qaytarish uni bir xil xatolar oqimiga
/// olib borardi.
///
/// Login ekranidagi `426` holati o'z joyida qoladi: u kirishdan **oldin**
/// ishlaydi va formani almashtiradi. Bu ekran esa kirgandan keyin,
/// istalgan so'rovdan kelgan javob uchun.
class EshopUpdatePage extends StatelessWidget {
  const EshopUpdatePage({super.key, this.launcher, this.platform});

  /// Testda almashtiriladi.
  final Future<bool> Function(Uri uri)? launcher;

  /// Testda almashtiriladi; `null` — qurilmaning o'zi.
  final TargetPlatform? platform;

  Future<void> _openStore(BuildContext context) async {
    final uri = Uri.parse(storeUrl(platform: platform));
    final open = launcher ?? (u) => launchUrl(u, mode: LaunchMode.externalApplication);
    final ok = await open(uri);
    if (ok || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'payment_bank_not_opened'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Serverning matni afzal: u mijoz tilida va kerakli versiyani ham
    // aytishi mumkin. Bo'lmasa — ilovaning o'z matni.
    final message = updateGate.message?.trim();
    return EshopScaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: GlassCard(
              stretch: true,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.system_update, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    tr(context, 'login_update_app'),
                    key: const Key('update-title'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message == null || message.isEmpty
                        ? tr(context, 'app_update_warning')
                        : message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.grey.shade800,
                        ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 45,
                    child: ElevatedButton(
                      key: const Key('update-open-store'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).primaryColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      onPressed: () => _openStore(context),
                      child: Text(
                        tr(context, 'update_app'),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
