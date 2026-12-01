import 'package:http/testing.dart';
import 'package:flutter_djolis/core/api_client.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/models/token_response.dart';

/// Kirgan sessiya (xotira saqlagichi bilan).
Future<Session> loggedInSession({
  String access = 'eski',
  String refresh = 'r1',
  String tenant = 'djolis',
  SecureStore? store,
}) async {
  final s = Session(store: store ?? InMemorySecureStore());
  await s.signIn(
    TokenResponse(
      accessToken: access,
      refreshToken: refresh,
      accessExpiresInMinutes: 15,
    ),
    tenant: tenant,
  );
  return s;
}

/// Sovuq start: faqat refresh token va tenant tiklangan, access token yo'q.
Future<Session> coldStartSession({String refresh = 'r1', String tenant = 'djolis'}) async {
  final store = InMemorySecureStore();
  await store.write('eshop_refresh_token', refresh);
  await store.write('eshop_tenant', tenant);
  final s = Session(store: store);
  await s.restore();
  return s;
}

/// `MockClient` ustidagi klient. [logs] berilsa log shu ro'yxatga tushadi —
/// `debugPrint` ni almashtirib qo'yish kerak emas.
ApiClient makeClient(
  Session session,
  MockClientHandler handler, {
  List<String>? logs,
  String Function()? languageCode,
}) =>
    ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: languageCode ?? () => 'uz',
      httpClient: MockClient(handler),
      logSink: logs?.add,
    );

/// Kutilmagan future'ni kuzatadi: tugadimi va qanday xato bilan.
({bool Function() done, Object? Function() error}) track(Future<dynamic> f) {
  var done = false;
  Object? error;
  f.then<void>((_) => done = true, onError: (Object e) {
    error = e;
    done = true;
  });
  return (done: () => done, error: () => error);
}
