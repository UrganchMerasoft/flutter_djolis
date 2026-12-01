import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/models/token_response.dart';
import 'package:flutter_test/flutter_test.dart';

TokenResponse _token() => TokenResponse(
      accessToken: 'a',
      refreshToken: 'r',
      accessExpiresInMinutes: 15,
    );

void main() {
  test('login sessiya bilan saqlanadi va tiklanadi', () async {
    // Ilova saqlangan sessiya bilan ochilganda login ekrani umuman
    // chizilmaydi — raqam shu yerdan kelishi kerak.
    final store = InMemorySecureStore();
    final first = Session(store: store);
    await first.signIn(_token(), tenant: 'djolis', login: '+998977406675');

    expect(first.login, '+998977406675');

    final restored = Session(store: store);
    await restored.restore();

    expect(restored.login, '+998977406675');
  });

  test('chiqishda login ham o\'chadi', () async {
    final store = InMemorySecureStore();
    final s = Session(store: store);
    await s.signIn(_token(), tenant: 'djolis', login: '+998977406675');

    await s.clear();
    expect(s.login, isNull);

    final restored = Session(store: store);
    await restored.restore();
    expect(restored.login, isNull);
  });

  test('login berilmasa sessiya avvalgidek ishlaydi', () async {
    final s = Session(store: InMemorySecureStore());
    await s.signIn(_token(), tenant: 'djolis');

    expect(s.login, isNull);
    expect(s.isLoggedIn, isTrue);
  });
}
