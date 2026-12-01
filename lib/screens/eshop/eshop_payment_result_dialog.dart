import 'package:flutter/material.dart';

import '../../core/l10n.dart';

/// To'lov natijasi — uchta holat, uchta rang.
enum PaymentResultKind {
  /// Pul yechildi (`PAID` / `AUTHORISED` / `BOOKING_FAILED`).
  paid,

  /// Bank rad etdi yoki muddat o'tdi.
  failed,

  /// Natija hali noma'lum: hech qachon «to'landi» deb ko'rsatilmaydi (§19).
  pending,
}

extension on PaymentResultKind {
  MaterialColor get color => switch (this) {
        PaymentResultKind.paid => Colors.green,
        PaymentResultKind.failed => Colors.red,
        PaymentResultKind.pending => Colors.blue,
      };

  IconData get icon => switch (this) {
        PaymentResultKind.paid => Icons.check_rounded,
        PaymentResultKind.failed => Icons.close_rounded,
        PaymentResultKind.pending => Icons.hourglass_bottom_rounded,
      };
}

/// To'lov natijasini ko'rsatadigan dialog.
///
/// **Nega dialog kerak:** muvaffaqiyatdan keyin chaqiruvchi (dashboard,
/// buyurtma ekrani) `onPaid` da ekranni **darhol yopadi** va qarzni qayta
/// o'qiydi. Natijani ekranning o'zida blok qilib chizish shu sababli
/// ishlamaydi — mijoz to'lov o'tganini ko'rmay qolardi. Dialog yopilgandan
/// **keyin** chaqiruvchiga xabar beriladi.
///
/// Rangi holatga bog'langan ([PaymentResultKind]): yashil — o'tdi, qizil —
/// o'tmadi, ko'k — hali noma'lum. Oxirgisi ataylab yashil emas: natijasi
/// aniq bo'lmagan to'lovni «to'landi» deb ko'rsatish §19 ning qattiq
/// qoidasini buzardi.
///
/// [actionLabel] berilsa qo'shimcha tugma chiqadi (masalan «Chek»).
Future<void> showPaymentResultDialog(
  BuildContext context, {
  required PaymentResultKind kind,
  required String title,
  required String body,
  String? actionLabel,
  Future<void> Function()? onAction,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, _, __) => _ResultDialog(
      kind: kind,
      title: title,
      body: body,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
    transitionBuilder: (context, animation, _, child) {
      // Pastdan ko'tarilib, kattalashib chiqadi — «qalqib chiqdi» hissi.
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _ResultDialog extends StatefulWidget {
  const _ResultDialog({
    required this.kind,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final PaymentResultKind kind;
  final String title;
  final String body;
  final String? actionLabel;
  final Future<void> Function()? onAction;

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.kind.color;
    final action = widget.onAction;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _AnimatedBadge(
                  controller: _controller,
                  color: color,
                  icon: widget.kind.icon,
                ),
                const SizedBox(height: 20),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: color.shade900,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.body,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade800,
                      ),
                ),
                const SizedBox(height: 24),
                if (action != null && widget.actionLabel != null) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 45,
                    child: OutlinedButton(
                      key: const Key('payment-result-action'),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: color.shade700),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      onPressed: () => action(),
                      child: Text(
                        widget.actionLabel!,
                        style: TextStyle(color: color.shade900),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 45,
                  child: ElevatedButton(
                    key: const Key('payment-result-close'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: color.shade700,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      tr(context, 'gl_close'),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rangli doira ichidagi belgi: doira yoyilib chiqadi, belgi esa biroz
/// kechikib «sakrab» paydo bo'ladi.
class _AnimatedBadge extends StatelessWidget {
  const _AnimatedBadge({
    required this.controller,
    required this.color,
    required this.icon,
  });

  final AnimationController controller;
  final MaterialColor color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ring = CurvedAnimation(
      parent: controller,
      curve: const Interval(0, 0.6, curve: Curves.easeOutBack),
    );
    final glyph = CurvedAnimation(
      parent: controller,
      curve: const Interval(0.35, 1, curve: Curves.elasticOut),
    );

    return ScaleTransition(
      scale: ring,
      child: Container(
        height: 88,
        width: 88,
        decoration: BoxDecoration(
          color: color.shade50,
          shape: BoxShape.circle,
          border: Border.all(color: color.shade200, width: 2),
        ),
        child: Center(
          child: ScaleTransition(
            scale: glyph,
            child: Icon(icon, size: 52, color: color.shade700),
          ),
        ),
      ),
    );
  }
}
