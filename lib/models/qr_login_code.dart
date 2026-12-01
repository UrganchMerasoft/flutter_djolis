/// Skanerlangan matnni o'qib bo'lmaganda — sababi (§4.1.2).
enum QrLoginProblem {
  /// `INWENSLOGIN:` bilan boshlanmaydi — umuman kirish kodi emas.
  notALoginCode,

  /// `INWENSPAY:` — bu **to'lov** kodi (§9.6), kirish uchun emas.
  ///
  /// Alohida ajratilgan, chunki ikkala QR ham shu ilovada uchraydi va
  /// «bu kirish kodi emas» degan umumiy matn mijozni chalg'itardi.
  paymentCode,

  /// Kod boshqa kompaniya uchun. Bu ilova faqat bitta tenantni biladi,
  /// shuning uchun bunday kod bilan **chaqiruv ham qilinmaydi**.
  otherTenant,
}

/// `INWENSLOGIN:<tenant>:<token>` — xodim ko'rsatadigan bir martalik kod
/// (§4.1.2).
///
/// Kod **120 soniya** yashaydi va **bir marta** ishlaydi. Ilova uni hech
/// qachon saqlamaydi: chiqib ketilsa yoki ilova qayta o'rnatilsa, mijoz
/// yangi kod so'raydi.
class QrLoginCode {
  const QrLoginCode({
    required this.tenant,
    required this.token,
    required this.raw,
  });

  /// Kompaniya id'si — `X-Tenant-ID` bo'lib ketadi.
  final String tenant;

  /// 22 ta belgi: `A–Z a–z 0–9 _ -`.
  final String token;

  /// Skanerlangan matn **o'zgarishsiz**: server aynan shuni kutadi
  /// («`token` = the scanned text as it is»).
  final String raw;

  static const String _loginPrefix = 'INWENSLOGIN:';
  static const String _payPrefix = 'INWENSPAY:';

  /// Serverga yuboriladigan uzunlik chegarasi (§4.1.2): 300 belgidan
  /// uzunini server `400` bilan rad etadi, shuning uchun u yergacha
  /// bormaymiz.
  static const int _maxLength = 300;

  static final RegExp _token = RegExp(r'^[A-Za-z0-9_-]{22}$');

  /// Matnni o'qiydi. Birinchi element — kod, ikkinchisi — sabab; faqat
  /// bittasi `null` bo'lmaydi.
  ///
  /// [expectedTenant] — shu build ishlaydigan kompaniya. Kod boshqasini
  /// aytsa [QrLoginProblem.otherTenant] qaytadi va **so'rov ketmaydi**.
  static (QrLoginCode?, QrLoginProblem?) parse(
    String raw, {
    required String expectedTenant,
  }) {
    final text = raw.trim();
    if (text.startsWith(_payPrefix)) {
      return (null, QrLoginProblem.paymentCode);
    }
    if (!text.startsWith(_loginPrefix) || text.length > _maxLength) {
      return (null, QrLoginProblem.notALoginCode);
    }

    final rest = text.substring(_loginPrefix.length);
    final colon = rest.indexOf(':');
    if (colon <= 0) return (null, QrLoginProblem.notALoginCode);

    final tenant = rest.substring(0, colon);
    final token = rest.substring(colon + 1);
    if (!_token.hasMatch(token)) {
      return (null, QrLoginProblem.notALoginCode);
    }
    if (tenant != expectedTenant) {
      return (null, QrLoginProblem.otherTenant);
    }
    return (
      QrLoginCode(tenant: tenant, token: token, raw: text),
      null,
    );
  }
}
