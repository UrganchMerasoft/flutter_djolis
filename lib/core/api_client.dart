import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/token_response.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'session.dart';

/// Refresh urinishining natijasi.
///
/// To'rtta holat ataylab ajratilgan: `transient` ni `rejected` bilan bir xil
/// ko'rish foydalanuvchini tarmoq uzilganda login ekraniga uloqtiradi.
enum RefreshOutcome {
  /// Yangi token olindi, so'rovni qayta urinish mumkin.
  refreshed,

  /// Server tokenni rad etdi (401/403) — sessiya tozalandi, login kerak.
  rejected,

  /// Tarmoq, timeout, 5xx yoki buzuq javob — sessiya tirik, keyin qayta urinish mumkin.
  ///
  /// Q108 javobi (2026-10-22): refresh token **qat'iy bir martalik**, grace
  /// window yo'q; qayta yuborilgan token `401` beradi va boshqa qurilmalarni
  /// chiqarmaydi. Ya'ni javob yo'qolganda eski tokenni saqlab qolish uni
  /// tiriltirmaydi — server allaqachon aylantirgan bo'lsa, u o'lik.
  ///
  /// Shunga qaramay bu holat `rejected` bilan birlashtirilmaydi, chunki ikki
  /// hol bir xil ko'rinadi-yu, oqibati har xil: so'rov **serverga yetmagan**
  /// bo'lsa (haqiqiy tarmoq uzilishi) eski token hamon yaroqli va sessiya
  /// yashashi kerak; server aylantirib, javob yo'qolgan bo'lsa keyingi refresh
  /// `401` beradi va foydalanuvchi o'sha yerda login ekraniga tushadi.
  /// Ya'ni `transient` chiqishni **bir urinishga kechiktiradi**, oldini
  /// olmaydi — va tarmoq uzilgan holatda mijozni behuda chiqarib yubormaydi.
  transient,

  /// Javob qo'llanmadi, chunki sessiyadagi refresh token boshqa. Sabab ikkita:
  /// sessiya almashdi (chiqish yoki boshqa mijoz kirishi) — `epoch` o'zgargan,
  /// so'rov endi begona; yoki token sessiya ichida boshqa tomondan aylantirilgan
  /// — `epoch` o'sha-o'sha, qayta urinish mumkin.
  superseded,
}

/// Kutilayotgan JSON ildiz turi.
enum _Shape {
  any('har qanday'),
  object('obyekt'),
  list('massiv');

  const _Shape(this.label);
  final String label;
}

/// Barcha `/eshop/**` so'rovlari shu yerdan o'tadi.
///
/// Markazlashgan: headerlar, Problem JSON ni xatoga aylantirish, global
/// gate'lar va `401` da single-flight refresh. `426` da qo'shimcha ravishda
/// [onVersionUnsupported] chaqiriladi — `403 ESHOP_DISABLED` esa oddiy xato
/// bo'lib qoladi va uni ekranlar o'zi ishlaydi.
///
/// Xatolar bitta turga keltiriladi: server xatosi, transport nosozligi
/// (timeout, uzilish, TLS) va kutilmagan javob (JSON emas, noto'g'ri ildiz
/// turi) — hammasi [ApiException]; faqat sessiya tugashi [SessionExpired].
///
/// **Ilovada faqat bitta nusxa bo'lishi shart** (singleton). Single-flight
/// refresh nusxa ichida ishlaydi: bitta [Session] ustida ikki `ApiClient`
/// bir vaqtda bir xil refresh token bilan refresh qilsa, server ikkinchisini
/// ishlatilgan tokenning qayta yuborilishi (replay) deb hisoblab, butun token
/// oilasini bekor qilishi mumkin — mijoz sababsiz chiqib ketadi.
class ApiClient {
  ApiClient({
    required Session session,
    required String appVersion,
    required String Function() languageCode,
    http.Client? httpClient,
    String baseUrl = ApiConfig.baseUrl,
    void Function(String message)? logSink,
    void Function(ApiException error)? onVersionUnsupported,
  })  : _session = session,
        _onVersionUnsupported = onVersionUnsupported,
        _appVersion = appVersion,
        _languageCode = languageCode,
        _http = httpClient ?? http.Client(),
        _baseUrl = baseUrl,
        _log = logSink ?? _defaultLogSink;

  final Session _session;
  final String _appVersion;
  final String Function() _languageCode;
  final http.Client _http;
  final String _baseUrl;

  /// `426 APP_VERSION_UNSUPPORTED` kelganda chaqiriladi.
  ///
  /// Bu xatoni ekranlar emas, ilova ildizi ishlaydi: server endi **hech
  /// bir** so'rovni qabul qilmaydi, ya'ni javob qaysi ekrandan kelgani
  /// ahamiyatsiz. Xato baribir odatdagidek tashlanadi — chaqiruvchi o'z
  /// holatini tozalay olsin.
  final void Function(ApiException error)? _onVersionUnsupported;

  /// Log chiqishi. Standart — `debugPrint` (release da ham logcat va iOS
  /// konsoliga tushadi); AppMetrica kabi manzil tashqaridan ulanadi.
  final void Function(String message) _log;

  static void _defaultLogSink(String message) => debugPrint(message);

  Session get session => _session;

  static const _authPrefix = '/eshop/auth/';
  static const _refreshPath = '/eshop/auth/refresh';

  /// Server `ar` ni qo'llamaydi — arabcha UI uchun `en` yuboriladi.
  String get _acceptLanguage {
    final code = _languageCode();
    return (code == 'uz' || code == 'ru' || code == 'en') ? code : 'en';
  }

  Map<String, String> _headers({
    required bool auth,
    required String accept,
    String? tenant,
  }) {
    // Bo'sh override jimgina bo'sh `X-Tenant-ID` bo'lib ketardi (masalan
    // `ApiConfig.tenantDubai` hali `''`): server uni rad etadi, mijozga esa
    // tushunarsiz xato chiqadi. `null` — "override yo'q", bu boshqa holat.
    if (tenant != null && tenant.trim().isEmpty) {
      throw ArgumentError('tenant bo\'sh bo\'lmasligi kerak', 'tenant');
    }
    final headers = <String, String>{
      'X-Tenant-ID': tenant ?? _session.tenant ?? ApiConfig.tenantUz,
      'X-App-Version': _appVersion,
      'Accept-Language': _acceptLanguage,
      'Accept': accept,
    };
    final token = _session.accessToken;
    if (auth && token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    if (query == null || query.isEmpty) return uri;
    final params = <String, dynamic>{};
    query.forEach((k, v) {
      if (v == null) return;
      if (v is Iterable) {
        // Bo'sh ro'yxat ("filtr tanlanmagan") parametr emas; qoldirilsa
        // `params` bo'sh bo'lmaydi-yu, URL baribir ortiqcha `?` bilan tugaydi.
        if (v.isEmpty) return;
        params[k] = v.map((e) => '$e').toList();
      } else {
        params[k] = '$v';
      }
    });
    // Bo'sh `queryParameters` URL oxiriga ortiqcha `?` qo'shib qo'yadi.
    if (params.isEmpty) return uri;
    return uri.replace(queryParameters: params);
  }

  // --- Ochiq metodlar -------------------------------------------------------
  //
  // `auth` berilmasa `/eshop/auth/**` uchun o'chiq, qolganida yoqiq: login
  // so'rovida `auth: false` ni unutish noto'g'ri parol `401` ini refresh va
  // chiqishga aylantirardi. `tenant` sessiyadagi qiymatni bu so'rov uchun
  // almashtiradi (login hali `signIn` dan oldin ketadi).

  /// Ildiz turi har xil bo'lishi mumkin bo'lgan JSON. Bo'sh 2xx — `null`.
  Future<dynamic> getJson(
    String path, {
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) =>
      _json('GET', path, query: query, auth: auth, timeout: timeout, tenant: tenant);

  Future<dynamic> postJson(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) =>
      _json('POST', path,
          body: body, query: query, auth: auth, timeout: timeout, tenant: tenant);

  Future<dynamic> putJson(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) =>
      _json('PUT', path,
          body: body, query: query, auth: auth, timeout: timeout, tenant: tenant);

  Future<dynamic> deleteJson(
    String path, {
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) =>
      _json('DELETE', path, query: query, auth: auth, timeout: timeout, tenant: tenant);

  /// JSON obyekt. Boshqa ildiz tur (yoki bo'sh tana) — [ApiException] 503:
  /// aks holda chaqiruvchida `as Map<String, dynamic>` xom `TypeError` bo'lardi.
  Future<Map<String, dynamic>> getObject(
    String path, {
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async =>
      await _json('GET', path,
          query: query, auth: auth, timeout: timeout, tenant: tenant, shape: _Shape.object)
          as Map<String, dynamic>;

  Future<Map<String, dynamic>> postObject(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async =>
      await _json('POST', path,
          body: body,
          query: query,
          auth: auth,
          timeout: timeout,
          tenant: tenant,
          shape: _Shape.object) as Map<String, dynamic>;

  /// JSON massiv; qoidalar [getObject] dagidek.
  Future<List<dynamic>> getList(
    String path, {
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async =>
      await _json('GET', path,
          query: query, auth: auth, timeout: timeout, tenant: tenant, shape: _Shape.list)
          as List<dynamic>;

  Future<List<dynamic>> postList(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async =>
      await _json('POST', path,
          body: body,
          query: query,
          auth: auth,
          timeout: timeout,
          tenant: tenant,
          shape: _Shape.list) as List<dynamic>;

  /// Ikkilik javob (masalan PDF). [accept] — kutilgan media turi.
  Future<Uint8List> getBytes(
    String path, {
    Map<String, dynamic>? query,
    String accept = '*/*',
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async {
    final response = await _send('GET', path,
        query: query, accept: accept, auth: auth, timeout: timeout, tenant: tenant);
    return response.bodyBytes;
  }

  Future<dynamic> _json(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool? auth,
    Duration? timeout,
    String? tenant,
    _Shape shape = _Shape.any,
  }) async {
    final response = await _send(method, path,
        body: body, query: query, auth: auth, timeout: timeout, tenant: tenant);
    return _decode(response, method: method, logPath: _logPath(path), shape: shape);
  }

  // --- Yuborish -------------------------------------------------------------

  /// Bir vaqtda faqat bitta refresh ketadi; qolgan chaqiruvlar shuni kutadi.
  Future<RefreshOutcome>? _refreshing;

  /// Faqat 2xx javobni qaytaradi; qolgani [ApiException] yoki [SessionExpired].
  ///
  /// Har urinishda yangi `http.Request` quriladi (so'rovni ikki marta
  /// yuborib bo'lmaydi), shuning uchun headerlar, tana, log yo'li va metod
  /// bitta joydan chiqadi va bir-biridan farq qila olmaydi.
  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    String accept = 'application/json',
    bool? auth,
    Duration? timeout,
    String? tenant,
  }) async {
    final useAuth = auth ?? !path.startsWith(_authPrefix);
    final to = timeout ?? ApiConfig.defaultTimeout;
    final uri = _uri(path, query);
    final logPath = uri.path;
    final bodyText = body == null ? null : jsonEncode(body);
    // So'rov qaysi sessiya va qaysi token bilan ketganini eslab qolamiz.
    // `epoch` kirish / chiqish / restore da oshadi, token yangilanishida esa yo'q.
    final sentEpoch = _session.epoch;
    final sentWith = _session.accessToken;

    // Transport xatosi (timeout, uzilgan ulanish, TLS) xom holda chiqib
    // ketmaydi: har ekran bir necha xil istisnoni ushlashi va o'z matnini
    // o'ylab topishi kerak bo'lmasin. `HandshakeException` va
    // `CertificateException` `SocketException` emas, `IOException` ning
    // o'zi — klient ularni o'ramaydi. Sessiyaga tegishli `SessionExpired`
    // bu yerda ushlanmaydi.
    Future<http.Response> attempt() async {
      final request = http.Request(method, uri)
        ..headers.addAll(_headers(auth: useAuth, accept: accept, tenant: tenant));
      if (bodyText != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = bodyText;
      }
      try {
        return await (() async {
          final streamed = await _http.send(request);
          return http.Response.fromStream(streamed);
        })()
            .timeout(to);
      } on TimeoutException catch (e) {
        throw _transportFault(e, method: method, logPath: logPath);
      } on http.ClientException catch (e) {
        throw _transportFault(e, method: method, logPath: logPath);
      } on IOException catch (e) {
        throw _transportFault(e, method: method, logPath: logPath);
      }
    }

    var response = await attempt();

    if (response.statusCode == 401 && useAuth) {
      // Sessiya almashgan bo'lsa (chiqish yoki boshqa mijoz kirishi), bu so'rov
      // endi mavjud bo'lmagan sessiyaga tegishli. Qayta urinish uni BOSHQA
      // mijozning nomidan bajarib yuborardi — GET da uning ma'lumotini
      // ko'rsatadi, POST da esa buyurtmani uning hisobiga yozadi.
      if (_session.epoch != sentEpoch) throw const SessionExpired();

      if (_session.accessToken != sentWith) {
        // Boshqa so'rov allaqachon yangiladi — refresh qilmay, qayta uramiz.
        response = await attempt();
      } else {
        switch (await _refreshOnce(sentEpoch, _sessionEndedMessage(response))) {
          case RefreshOutcome.refreshed:
            break;
          case RefreshOutcome.superseded:
            // Epoch o'zgargan bo'lsa quyidagi tekshiruv `SessionExpired`
            // tashlaydi. O'zgarmagan bo'lsa token sessiya ichida boshqa
            // tomondan aylantirilgan: sessiya tirik, yangi token bilan qayta
            // uramiz — tirik sessiyani login ekraniga uloqtirmaymiz.
            break;
          case RefreshOutcome.rejected:
            // Token haqiqatan yaroqsiz — login ekrani.
            throw const SessionExpired();
          case RefreshOutcome.transient:
            // Sessiya tirik, muammo tarmoqda yoki serverda. Foydalanuvchini
            // login ekraniga uloqtirmaymiz: oddiy "qayta urinib ko'ring" xatosi.
            throw _serverFault('Token yangilanmadi (vaqtinchalik nosozlik)');
        }
        // Refresh davomida ham sessiya almashgan bo'lishi mumkin.
        if (_session.epoch != sentEpoch) throw const SessionExpired();
        response = await attempt();
      }
    }

    // Javob (muvaffaqiyatli bo'lsa ham, xato bo'lsa ham) yo'lda turganda
    // sessiya almashgan bo'lishi mumkin: A ning `GET /profile` i A chiqib, B
    // kirgandan keyin qaytsa, uning tanasi B ning ekraniga yoziladi.
    if (useAuth && _session.epoch != sentEpoch) throw const SessionExpired();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwFor(response, method: method, logPath: logPath);
    }
    return response;
  }

  /// `401` javobi `ESHOP_SESSION_ENDED` bo'lsa serverning matni, aks holda
  /// `null` (N15). Tana bu yerda faqat o'qiladi, logga tushmaydi.
  static String? _sessionEndedMessage(http.Response response) {
    final error = ApiException.fromResponse(
      response.statusCode,
      utf8.decode(response.bodyBytes, allowMalformed: true),
      keepDetail: false,
    );
    if (!error.isSessionEnded) return null;
    final message = error.message.trim();
    return message.isEmpty ? null : message;
  }

  /// [_refreshing] qaysi sessiya (epoch) uchun ketayotgani.
  int? _refreshingEpoch;

  /// Bitta sessiya uchun bitta refresh. Boshqa sessiyaning so'rovi (A chiqib,
  /// B kirgan) A ning havodagi refresh'iga **qo'shilmaydi**: uning natijasi
  /// (A ning tokeni rad etildi yoki `superseded`) B ga tegishli emas va B ga
  /// soxta `SessionExpired` olib kelardi. B o'z tokeni bilan o'z refresh'ini
  /// boshlaydi.
  ///
  /// [endedNotice] — birinchi `401` dagi `ESHOP_SESSION_ENDED` matni (N15).
  /// Refresh rad etilsa sessiya shu matn bilan tozalanadi. Havodagi flight'ga
  /// qo'shilgan chaqiruvning matni ishlatilmaydi: u birinchisinikidan farq
  /// qilmaydi.
  Future<RefreshOutcome> _refreshOnce(int epoch, String? endedNotice) {
    final inFlight = _refreshing;
    if (inFlight != null && _refreshingEpoch == epoch) return inFlight;

    late final Future<RefreshOutcome> flight;
    flight = _doRefresh(endedNotice).whenComplete(() {
      // Orada boshqa sessiya o'z refresh'ini boshlagan bo'lsa, uni o'chirmaymiz.
      if (identical(_refreshing, flight)) {
        _refreshing = null;
        _refreshingEpoch = null;
      }
    });
    _refreshing = flight;
    _refreshingEpoch = epoch;
    return flight;
  }

  /// Sessiyani **faqat aniq rad etishda** tozalaydi.
  ///
  /// Tarmoq uzilishi, timeout va 5xx — vaqtinchalik nosozlik: token diskda qoladi va
  /// keyingi urinishda yana ishlatiladi. Faqat `/auth/refresh` ning `401` / `403`
  /// javobi tokenning haqiqatan yaroqsizligini bildiradi.
  ///
  /// Har bir vaqtinchalik nosozlik logga yoziladi (faqat status yoki istisno
  /// turi — refresh javobi kiritilgan tokenni qaytarishi mumkin).
  Future<RefreshOutcome> _doRefresh(String? endedNotice) async {
    final token = _session.refreshToken;
    final tenant = _session.tenant;
    if (token == null || token.isEmpty || tenant == null) {
      await _session.clear(endedNotice: endedNotice);
      return RefreshOutcome.rejected;
    }

    final http.Response response;
    try {
      response = await _http
          .post(
            _uri(_refreshPath),
            headers: {
              'X-Tenant-ID': tenant,
              'X-App-Version': _appVersion,
              'Accept-Language': _acceptLanguage,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refreshToken': token}),
          )
          .timeout(ApiConfig.defaultTimeout);
    } on TimeoutException catch (e) {
      // Tarmoq yoki timeout — sessiya saqlanadi.
      _logTransport(e, method: 'POST', logPath: _refreshPath);
      return RefreshOutcome.transient;
    } on http.ClientException catch (e) {
      _logTransport(e, method: 'POST', logPath: _refreshPath);
      return RefreshOutcome.transient;
    } on IOException catch (e) {
      _logTransport(e, method: 'POST', logPath: _refreshPath);
      return RefreshOutcome.transient;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Faqat status: tana `_logFailure` da `/eshop/auth/` uchun tashlanadi.
      _logFailure(response.statusCode, '', method: 'POST', logPath: _refreshPath);
    }

    // `426` — versiya darvozasi, tokenning aybi emas.
    //
    // Bu yo'l alohida ishlanadi, chunki refresh `_throwFor` dan o'tmaydi:
    // u xato tashlamaydi, `RefreshOutcome` qaytaradi. Darvoza shu yerda
    // yoqilmasa, eng keng tarqalgan ssenariyda ilova to'silmay qolardi —
    // tokeni eskirgan mijozning so'rovi `401` oladi, ilova refresh qiladi,
    // refresh esa `426` qaytaradi (§21.18 Q181.3.4).
    //
    // Natija baribir `transient`: sessiya tozalanmaydi, chunki token
    // yaroqsiz emas. Mijoz yangilagach u o'sha tokeni bilan davom etadi.
    if (response.statusCode == 426) {
      final error = ApiException.fromResponse(
        426,
        utf8.decode(response.bodyBytes, allowMalformed: true),
        keepDetail: false,
      );
      if (error.isAppVersionUnsupported) _onVersionUnsupported?.call(error);
      return RefreshOutcome.transient;
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      // Shartli: A chiqib, B kirgan bo'lsa, A ning rad etilgan refresh'i
      // B ni chiqarib yubormasligi kerak.
      await _session.clear(
          expectedRefreshToken: token, endedNotice: endedNotice);
      return RefreshOutcome.rejected;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return RefreshOutcome.transient; // 5xx va boshqalar.
    }

    final TokenResponse fresh;
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      fresh = TokenResponse.fromJson(json);
    } on FormatException {
      _logFailure(response.statusCode, '',
          method: 'POST', logPath: _refreshPath, note: 'JSON emas');
      return RefreshOutcome.transient; // Buzuq tana — o'chirish uchun asos emas.
    } on TypeError {
      _logFailure(response.statusCode, '',
          method: 'POST', logPath: _refreshPath, note: 'JSON obyekt emas');
      return RefreshOutcome.transient;
    }

    // Bo'sh token saqlansa, foydalanuvchi jimgina chiqib ketadi.
    if (!fresh.isUsable) {
      _logFailure(response.statusCode, '',
          method: 'POST', logPath: _refreshPath, note: 'token yaroqsiz');
      return RefreshOutcome.transient;
    }

    // compare-and-swap: javob eskirgan sessiyaga tegishli bo'lsa, tashlanadi
    // va `false` qaytadi. Chaqiruvchi `epoch` ga qarab ajratadi: o'zgargan
    // bo'lsa so'rov begona, o'zgarmagan bo'lsa token ichkaridan aylantirilgan.
    final applied = await _session.rotate(fresh, expectedRefreshToken: token);
    return applied ? RefreshOutcome.refreshed : RefreshOutcome.superseded;
  }

  // --- Javobni o'qish va xatolar -------------------------------------------

  /// Faqat 2xx tanani JSON sifatida o'qiydi (non-2xx `_send` da tashlangan).
  dynamic _decode(
    http.Response response, {
    required String method,
    required String logPath,
    _Shape shape = _Shape.any,
  }) {
    if (response.bodyBytes.isEmpty) {
      if (shape == _Shape.any) return null;
      throw _unexpectedBody(response,
          method: method, logPath: logPath, note: 'kutilgan ${shape.label}, kelgan bo\'sh tana');
    }

    final dynamic json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // 2xx, lekin JSON emas: mehmonxona/kafe Wi-Fi sining kirish sahifasi
      // yoki operator qo'ygan HTML. Bu ham server nosozligi, xom istisno emas.
      //
      // Tananing boshi faqat JSON'ga o'xshamasa yoziladi: uzilgan ulanishda
      // kesilgan `{"name":"..."` ham JSON emas, lekin ichida mijoz ma'lumoti bor.
      final head = utf8.decode(response.bodyBytes, allowMalformed: true);
      final jsonLike = _jsonLike.hasMatch(head);
      throw _unexpectedBody(response,
          method: method,
          logPath: logPath,
          note: jsonLike ? 'JSON emas: tugallanmagan yoki buzuq, tana yashirildi' : 'JSON emas',
          logBody: !jsonLike);
    }

    final matches = switch (shape) {
      _Shape.any => true,
      _Shape.object => json is Map<String, dynamic>,
      _Shape.list => json is List,
    };
    if (!matches) {
      throw _unexpectedBody(response,
          method: method,
          logPath: logPath,
          note: 'kutilgan ${shape.label}, kelgan ${_shapeName(json)}');
    }
    return json;
  }

  /// `{`, `[` yoki `"` bilan boshlanadi: JSON'ga o'xshaydi (kesilgan bo'lsa ham).
  static final _jsonLike = RegExp(r'^\s*[\[{"]');

  static String _shapeName(Object? json) => switch (json) {
        null => 'null',
        Map() => 'obyekt',
        List() => 'massiv',
        String() => 'satr',
        num() => 'son',
        bool() => 'mantiqiy qiymat',
        _ => 'noma\'lum',
      };

  /// 2xx, lekin tana kutilganday emas: log + umumiy 503.
  ///
  /// Muvaffaqiyatli javob mijozning shaxsiy ma'lumotini (ism, telefon, manzil,
  /// karta, buyurtma) tashiydi, shuning uchun to'g'ri JSON ning noto'g'ri
  /// turida tana log va [ApiException.detail] ga **tushmaydi** — faqat turlar.
  /// Tana ([logBody]) faqat JSON'ga o'xshamaydigan holatda yoziladi (HTML sahifa):
  /// unda mijoz ma'lumoti yo'q, tashxis esa faqat o'shaning boshidan chiqadi.
  ApiException _unexpectedBody(
    http.Response response, {
    required String method,
    required String logPath,
    required String note,
    bool logBody = false,
  }) {
    _logFailure(
      response.statusCode,
      logBody ? utf8.decode(response.bodyBytes, allowMalformed: true) : '',
      method: method,
      logPath: logPath,
      note: note,
    );
    return _serverFault('Javob tanasi kutilganday emas: $note');
  }

  /// Non-2xx javobni log qilib, Problem JSON dan [ApiException] tashlaydi.
  Never _throwFor(http.Response response, {required String method, required String logPath}) {
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    _logFailure(response.statusCode, body, method: method, logPath: logPath);
    // Log bilan bir xil qoida: `/eshop/auth/**` ning texnik matni istisnoga ham o'tmaydi.
    final error = ApiException.fromResponse(response.statusCode, body,
        keepDetail: !logPath.contains(_authPrefix));
    if (error.isAppVersionUnsupported) _onVersionUnsupported?.call(error);
    throw error;
  }

  /// Foydalanuvchiga umumiy "server vaqtincha javob bermayapti" matni, sabab
  /// esa faqat `detail` da (log uchun).
  ApiException _serverFault(String detail) => ApiException.serverFault(detail);

  /// Istisnoning faqat turi yoziladi: xabar matnida URL (query bilan) bo'lishi
  /// mumkin.
  ApiException _transportFault(Object e, {required String method, required String logPath}) {
    _logTransport(e, method: method, logPath: logPath);
    return _serverFault('Ulanish xatosi: ${e.runtimeType}');
  }

  void _logTransport(Object e, {required String method, required String logPath}) =>
      _log('ApiClient: $method $logPath -> ulanish xatosi (${e.runtimeType})');

  String _logPath(String path) => _uri(path).path;

  /// `/eshop/auth/` ostida tanasi log qilinadigan yagona yo'l: tokensiz, sirsiz
  /// GET, login'dan oldin olinadi va ilova uning shakliga tayanadi — shartnoma
  /// o'zgarishini aynan shu log ushlaydi. Aniq tenglik: o'xshash yo'llar yopiq.
  static const _bodyLoggedAuthPaths = {'/eshop/auth/company'};

  /// Tana logda shuncha belgigacha ko'rsatiladi.
  static const _logBodyLimit = 500;

  /// Non-2xx (yoki kutilmagan 2xx) javobning statusi va xom tanasining
  /// boshini log qiladi.
  ///
  /// `ApiException` ataylab "inert": buzuq maydonni jimgina yo'q deb
  /// hisoblaydi, shuning uchun 502 HTML sahifasi bilan shartnomasi o'zgargan
  /// JSON javobni keyin faqat shu log ajratib beradi.
  ///
  /// Log qilinmaydi: so'rov tanasi, headerlar (token ular ichida) va query.
  /// [logPath] — `Uri.path`, chaqiruvchining xom satri emas: unga `?x=`
  /// qo'shilsa, xom satr bo'yicha tekshiruv redaksiyani o'tkazib yuborardi.
  /// `/eshop/auth/**` ning tanasi yozilmaydi (kiritilgan ma'lumotni qaytarishi
  /// mumkin; yangi auth endpointlar ro'yxatga qo'shilmasdan ham himoyalanadi),
  /// faqat [_bodyLoggedAuthPaths] dagi istisno bundan mustasno.
  void _logFailure(
    int status,
    String body, {
    required String method,
    required String logPath,
    String? note,
  }) {
    final buffer = StringBuffer('ApiClient: $method $logPath -> $status');
    if (note != null) buffer.write(' ($note)');
    final redacted = logPath.contains(_authPrefix) && !_bodyLoggedAuthPaths.contains(logPath);
    if (body.isNotEmpty && !redacted) {
      buffer.write(' | ${body.substring(0, math.min(body.length, _logBodyLimit))}');
    }
    _log(buffer.toString());
  }
}
