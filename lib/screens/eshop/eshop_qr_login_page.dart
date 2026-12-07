import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../api/auth_api.dart';
import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/qr_login_code.dart';
import 'eshop_theme.dart';

/// QR orqali kirish — kodni skanerlash ekrani (§4.1.2).
///
/// Xodim o'z ilovasida bir martalik kod ko'rsatadi, mijoz uni shu yerda
/// skanerlaydi. Parol ham, SMS ham kerak emas.
///
/// ## Kod saqlanmaydi
///
/// U **120 soniya** yashaydi va **bir marta** ishlaydi. Shuning uchun matn
/// hech qayerda — na xotirada uzoq, na diskda — saqlanmaydi: chiqib
/// ketilgandan keyin mijoz yangi kod so'raydi.
///
/// ## Yaroqsiz kod bilan qayta urinilmaydi
///
/// Server `401` ni **har qanday** yomon kod uchun beradi va sababini
/// ataylab aytmaydi (muddati o'tgan, ishlatilgan, bekor qilingan…).
/// Demak o'sha matnni qayta yuborish ma'nosiz — ekran yangi skanerlashni
/// taklif qiladi.
class EshopQrLoginPage extends StatefulWidget {
  const EshopQrLoginPage({
    super.key,
    this.api,
    this.tenant = ApiConfig.tenantUz,
    this.scannerBuilder,
  });

  /// Testda almashtiriladi.
  final AuthApi? api;

  /// Shu build ishlaydigan kompaniya: boshqa tenantli kod rad etiladi.
  final String tenant;

  /// Kamera o'rnini bosuvchi — **faqat testlar uchun**. Berilmasa haqiqiy
  /// skaner chiziladi; test esa kamera ochmasdan «skanerlandi» deb ayta
  /// oladi.
  final Widget Function(void Function(String raw) onScan)? scannerBuilder;

  @override
  State<EshopQrLoginPage> createState() => _EshopQrLoginPageState();
}

class _EshopQrLoginPageState extends State<EshopQrLoginPage> {
  MobileScannerController? _controller;
  AuthApi? _api;

  /// Bitta kod ishlanayotganda keyingilari e'tiborsiz qoldiriladi: kamera
  /// soniyasiga o'nlab marta o'qiydi.
  bool _busy = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    if (widget.scannerBuilder == null) {
      _controller = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
        formats: const [BarcodeFormat.qrCode],
      );
    }
    _prepare();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = AuthApi(eshop.client);
    }
    if (!mounted) return;
    setState(() => _api = api);
  }

  /// Skanerlangan matnni ishlaydi. Muvaffaqiyatda ekran `true` bilan
  /// yopiladi — login sahifasi shundan keyin odatdagidek davom etadi.
  Future<void> _onScan(String raw) async {
    final api = _api;
    if (_busy || api == null) return;

    final (code, problem) = QrLoginCode.parse(raw, expectedTenant: widget.tenant);
    if (problem != null) {
      setState(() => _failure = _problemText(problem));
      return;
    }

    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await api.qrLogin(scanned: code!.raw, tenant: code.tenant);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = _errorText(e);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = tr(context, 'qr_login_failed');
      });
    }
  }

  String _problemText(QrLoginProblem problem) => switch (problem) {
        QrLoginProblem.paymentCode => tr(context, 'qr_login_payment_code'),
        QrLoginProblem.otherTenant => tr(context, 'qr_login_other_tenant'),
        QrLoginProblem.notALoginCode => tr(context, 'qr_login_not_code'),
      };

  /// Serverning javobi bo'yicha matn.
  ///
  /// `401` da **o'z matnimiz**: server sababini aytmaydi, uning umumiy
  /// matni esa mijozga nima qilishni ko'rsatmaydi.
  String _errorText(ApiException e) {
    if (e.status == 401) return tr(context, 'qr_login_invalid');
    if (e.status == 404) return tr(context, 'qr_login_unavailable');
    // Ilovadagi kompaniya kodi serverda yo'q (N17) — kod emas, build xatosi:
    // «bu kirish kodi emas» deyish mijozni chalg'itardi.
    if (e.isUnknownTenant) return e.message;
    if (e.status == 400) return tr(context, 'qr_login_not_code');
    return e.message;
  }

  void _again() {
    setState(() => _failure = null);
    _controller?.start();
  }

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      backgroundColor: Colors.black,
      appBar: eshopAppBar(context, title: tr(context, 'qr_login_title')),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(child: _scanner()),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: _bottom(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scanner() {
    final builder = widget.scannerBuilder;
    if (builder != null) return builder(_onScan);
    return MobileScanner(
      controller: _controller,
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final raw = barcode.rawValue;
          if (raw != null && raw.isNotEmpty) {
            _onScan(raw);
            return;
          }
        }
      },
      errorBuilder: (context, error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                // Webda ruxsat ilovaga emas, brauzerga (Safari) beriladi va
                // rad etilgandan keyin qayta so'ralmaydi: mijozga qayerdan
                // yoqishni aytamiz.
                tr(context, kIsWeb ? 'qr_login_camera_failed_web' : 'qr_login_camera_failed'),
                key: const Key('qr-login-camera-failed'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              // Brauzerda ruxsat sahifadan chiqmasdan berilishi mumkin;
              // tugmasiz mijoz shu ekranda qolib ketardi.
              if (kIsWeb) ...[
                const SizedBox(height: 12),
                TextButton(
                  key: const Key('qr-login-camera-retry'),
                  onPressed: _retryCamera,
                  child: Text(
                    tr(context, 'gl_retry'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _retryCamera() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      // Xato holatidan `start()` qayta ishga tushirishi uchun avval to'xtatiladi.
      await controller.stop();
      await controller.start();
    } catch (_) {
      // Yana rad etilsa `errorBuilder` o'zi qayta chiziladi.
    }
  }

  Widget _bottom() {
    final failure = _failure;
    if (_busy) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (failure == null) {
      return GlassCard(
        stretch: true,
        child: Text(
          tr(context, 'qr_login_hint'),
          key: const Key('qr-login-hint'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return GlassCard(
      stretch: true,
      tint: Colors.red.withValues(alpha: 0.08),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            failure,
            key: const Key('qr-login-failure'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('qr-login-again'),
            onPressed: _again,
            child: Text(tr(context, 'qr_login_rescan')),
          ),
        ],
      ),
    );
  }
}
