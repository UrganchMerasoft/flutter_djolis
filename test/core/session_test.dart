import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/models/token_response.dart';

import '../support/faulty_secure_store.dart';

const _kRefresh = 'eshop_refresh_token';
const _kTenant = 'eshop_tenant';
const _kLogin = 'eshop_login';

/// Login javobi: mijoz maydonlari bor.
TokenResponse _login(String access, String refresh) => TokenResponse(
      accessToken: access,
      refreshToken: refresh,
      accessExpiresInMinutes: 15,
      customerId: 4410,
      customerName: 'Clinic A',
    );

/// Refresh javobi: faqat tokenlar.
TokenResponse _refresh(String access, String refresh) => TokenResponse(
      accessToken: access,
      refreshToken: refresh,
      accessExpiresInMinutes: 15,
    );

/// Tinglovchilar necha marta chaqirilganini sanaydi.
int Function() _countNotifications(Session s) {
  var n = 0;
  s.addListener(() => n++);
  return () => n;
}

void main() {
  group('Session.restore', () {
    test('boshida kirilmagan', () async {
      final s = Session(store: InMemorySecureStore());
      await s.restore();
      expect(s.isLoggedIn, isFalse);
      expect(s.accessToken, isNull);
    });

    test('refresh token va tenant ni secure storage dan oladi', () async {
      final store = InMemorySecureStore();
      await store.write(_kRefresh, 'r9');
      await store.write(_kTenant, 'djolis');

      final s = Session(store: store);
      await s.restore();

      expect(s.isLoggedIn, isTrue);
      expect(s.refreshToken, 'r9');
      expect(s.tenant, 'djolis');
      // Access token xotirada saqlanmaydi — birinchi 401 da yangilanadi.
      expect(s.accessToken, isNull);
    });

    test('saqlangan juftlik bo\'lsa tinglovchilarni xabardor qiladi', () async {
      final store = InMemorySecureStore();
      await store.write(_kRefresh, 'r9');
      await store.write(_kTenant, 'djolis');
      final s = Session(store: store);
      final calls = _countNotifications(s);

      await s.restore();
      expect(calls(), 1);
    });

    test('hech narsa o\'zgarmasa xabar bermaydi', () async {
      final s = Session(store: InMemorySecureStore());
      final calls = _countNotifications(s);

      await s.restore();
      expect(calls(), 0);
    });

    test('faqat refresh token bor, tenant yo\'q — hech narsa tiklanmaydi', () async {
      final store = InMemorySecureStore();
      await store.write(_kRefresh, 'r9');

      final s = Session(store: store);
      await s.restore();

      expect(s.isLoggedIn, isFalse);
      expect(s.refreshToken, isNull);
      expect(s.tenant, isNull);
    });

    test('faqat tenant bor, refresh token yo\'q — hech narsa tiklanmaydi', () async {
      final store = InMemorySecureStore();
      await store.write(_kTenant, 'djolis');

      final s = Session(store: store);
      await s.restore();

      expect(s.isLoggedIn, isFalse);
      expect(s.tenant, isNull);
    });

    test('bo\'sh satrlar yo\'q deb hisoblanadi', () async {
      final store = InMemorySecureStore();
      await store.write(_kRefresh, '');
      await store.write(_kTenant, 'djolis');

      final s = Session(store: store);
      await s.restore();
      expect(s.isLoggedIn, isFalse);

      await store.write(_kRefresh, 'r9');
      await store.write(_kTenant, '');
      await s.restore();
      expect(s.isLoggedIn, isFalse);
    });

    test('o\'qish xato tashlasa — shu ishga tushish uchun chiqib ketgan holat, hech narsa o\'chirilmaydi', () async {
      // iOS da birinchi qulfdan chiqishdan oldingi fon ishga tushirish vaqtinchalik
      // xato beradi: yaroqli refresh tokenni o'chirish mijozni bekorga chiqarib yuborardi.
      final store = FaultySecureStore();
      await store.write(_kRefresh, 'r9');
      await store.write(_kTenant, 'djolis');
      store.failReads = true;

      final s = Session(store: store);
      await s.restore(); // tashlamasligi kerak

      expect(s.isLoggedIn, isFalse);
      expect(s.refreshToken, isNull);
      expect(s.tenant, isNull);
      expect(store.deleteAttempts, isEmpty);

      // Xato o'tib ketgach, qiymatlar joyida.
      store.failReads = false;
      expect(await store.read(_kRefresh), 'r9');
      expect(await store.read(_kTenant), 'djolis');
    });

    test('restore davomida boshlangan signIn restore tomonidan bosib ketilmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      store.readGate = Completer<void>();
      final pending = s.restore();
      await Future<void>.delayed(Duration.zero); // birinchi o'qish qo'llandi

      await s.signIn(_login('aB', 'rB'), tenant: 'djolis');
      store.readGate!.complete();
      await pending;

      expect(s.isLoggedIn, isTrue);
      expect(s.accessToken, 'aB');
      expect(s.refreshToken, 'rB');
      expect(s.customerName, 'Clinic A');
    });

    test('o\'qish xatosi oldingi sessiyani ham tozalaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      store.failReads = true;
      await s.restore();

      expect(s.isLoggedIn, isFalse);
      expect(s.accessToken, isNull);
      expect(s.customerName, isNull);
    });

    test('oldingi signIn dan keyin restore access token va mijozni qoldirmaydi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.restore();

      expect(s.refreshToken, 'r1');
      expect(s.tenant, 'djolis');
      expect(s.accessToken, isNull);
      expect(s.customerId, isNull);
      expect(s.customerName, isNull);
    });

    test('oldingi signIn dan keyin saqlagich bo\'sh bo\'lsa restore chiqarib yuboradi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await store.delete(_kRefresh);
      await store.delete(_kTenant);

      await s.restore();

      expect(s.isLoggedIn, isFalse);
      expect(s.tenant, isNull);
      expect(s.accessToken, isNull);
    });
  });

  group('Session.signIn', () {
    test('tokenlarni saqlaydi va mijozni eslab qoladi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      expect(s.isLoggedIn, isTrue);
      expect(s.accessToken, 'a1');
      expect(s.tenant, 'djolis');
      expect(s.customerId, 4410);
      expect(s.customerName, 'Clinic A');
      expect(await store.read(_kRefresh), 'r1');
      expect(await store.read(_kTenant), 'djolis');
    });

    test('hammasini almashtiradi: oldingi mijoz kimligi o\'tib ketmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      // Boshqa mijoz kiryapti, javobda mijoz maydonlari yo'q.
      await s.signIn(_refresh('a2', 'r2'), tenant: 'djolis');

      expect(s.accessToken, 'a2');
      expect(s.refreshToken, 'r2');
      expect(s.customerId, isNull);
      expect(s.customerName, isNull);
    });

    test('tenant ni almashtira oladi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.signIn(_login('a2', 'r2'), tenant: 'other');

      expect(s.tenant, 'other');
      expect(await store.read(_kTenant), 'other');
    });

    test('tinglovchilarni xabardor qiladi', () async {
      final s = Session(store: InMemorySecureStore());
      final calls = _countNotifications(s);

      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      expect(calls(), 1);
    });

    test('yaroqsiz token ArgumentError tashlaydi va hech narsani o\'zgartirmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final writesBefore = store.writes.length;
      final calls = _countNotifications(s);

      for (final bad in [
        _refresh('', 'r2'),
        _refresh('a2', ''),
        _refresh('', ''),
      ]) {
        await expectLater(s.signIn(bad, tenant: 'other'), throwsArgumentError);
      }

      expect(s.accessToken, 'a1');
      expect(s.refreshToken, 'r1');
      expect(s.tenant, 'djolis');
      expect(s.customerName, 'Clinic A');
      expect(store.writes.length, writesBefore);
      expect(await store.read(_kRefresh), 'r1');
      expect(await store.read(_kTenant), 'djolis');
      expect(calls(), 0);
    });

    test('bo\'sh tenant ArgumentError tashlaydi va hech narsani o\'zgartirmaydi', () async {
      // Bo'sh tenant yozilar edi, lekin keyingi restore juftlikni tashlab
      // yuborardi — tasodifiy logout ko'rinishida.
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final writesBefore = store.writes.length;

      for (final blank in ['', '   ', '\t']) {
        await expectLater(s.signIn(_login('a2', 'r2'), tenant: blank), throwsArgumentError);
      }

      expect(s.accessToken, 'a1');
      expect(s.tenant, 'djolis');
      expect(store.writes.length, writesBefore);
    });

    test('ArgumentError xabari tokenni oshkor qilmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      try {
        await s.signIn(_refresh('secret-access', ''), tenant: 'djolis');
        fail('tashlashi kerak edi');
      } on ArgumentError catch (e) {
        expect(e.toString(), isNot(contains('secret-access')));
      }
    });

    test('saqlagich yozishda yiqilsa ham xotiradagi sessiya ishlaydi va xabar beriladi', () async {
      final store = FaultySecureStore()..failWrites = true;
      final s = Session(store: store);
      final calls = _countNotifications(s);

      await s.signIn(_login('a1', 'r1'), tenant: 'djolis'); // tashlamasligi kerak

      expect(s.isLoggedIn, isTrue);
      expect(s.accessToken, 'a1');
      expect(s.refreshToken, 'r1');
      expect(s.tenant, 'djolis');
      expect(s.customerName, 'Clinic A');
      expect(calls(), 1);
    });

    test('yozuv yiqilsa diskda eski juftlik qoladi, aralash juftlik emas', () async {
      // Refresh yozuvi yiqilsa tenant ham yozilmaydi: diskda yangi tenant +
      // eski refresh token juftligi hosil bo'lmaydi.
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      store.failWrites = true;

      await s.signIn(_login('a2', 'r2'), tenant: 'other');

      expect(await store.read(_kRefresh), 'r1');
      expect(await store.read(_kTenant), 'djolis');
    });

    test('yozuv o\'rtasida clear — tenant yetim bo\'lib yozilmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      store.writeGate = Completer<void>();
      final pending = s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await Future<void>.delayed(Duration.zero); // refresh token yozildi

      await s.clear();
      store.writeGate!.complete();
      await pending;

      expect(s.isLoggedIn, isFalse);
      expect(await store.read(_kRefresh), isNull);
      expect(await store.read(_kTenant), isNull);
    });
  });

  group('Session.rotate', () {
    test('tokenlarni almashtiradi, tenant va mijoz kimligini o\'zgartirmaydi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      expect(await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1'), isTrue);

      expect(s.accessToken, 'a2');
      expect(s.refreshToken, 'r2');
      expect(s.tenant, 'djolis');
      expect(s.customerId, 4410);
      expect(s.customerName, 'Clinic A');
      expect(await store.read(_kRefresh), 'r2');
      expect(await store.read(_kTenant), 'djolis');
    });

    test('ketma-ket rotate mijoz kimligini yo\'qotmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1');
      await s.rotate(_refresh('a3', 'r3'), expectedRefreshToken: 'r2');

      expect(s.customerId, 4410);
      expect(s.customerName, 'Clinic A');
    });

    test('javobdagi boshqa mijoz maydonlari kimlikni o\'zgartirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.rotate(
        TokenResponse(
          accessToken: 'a2',
          refreshToken: 'r2',
          accessExpiresInMinutes: 15,
          customerId: 99,
          customerName: 'Clinic B',
        ),
        expectedRefreshToken: 'r1',
      );

      expect(s.customerId, 4410);
      expect(s.customerName, 'Clinic A');
    });

    test('yaroqsiz token ArgumentError tashlaydi va hech narsani o\'zgartirmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final writesBefore = store.writes.length;

      for (final bad in [
        _refresh('', 'r2'),
        _refresh('a2', ''),
        _refresh('', ''),
      ]) {
        await expectLater(s.rotate(bad, expectedRefreshToken: 'r1'), throwsArgumentError);
      }

      expect(s.accessToken, 'a1');
      expect(s.refreshToken, 'r1');
      expect(store.writes.length, writesBefore);
      expect(await store.read(_kRefresh), 'r1');
    });

    test('yaroqsiz token tizimdan chiqilgan sessiyada ham ArgumentError tashlaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await expectLater(s.rotate(_refresh('', ''), expectedRefreshToken: 'r1'), throwsArgumentError);
    });

    test('oddiy rotate tinglovchilarni bezovta qilmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final calls = _countNotifications(s);

      await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1');
      await s.rotate(_refresh('a3', 'r3'), expectedRefreshToken: 'r2');

      expect(calls(), 0);
    });

    test('saqlagich yozishda yiqilsa ham yangi tokenlar xotirada qoladi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      store.failWrites = true;

      expect(await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1'), isTrue); // tashlamasligi kerak

      expect(s.isLoggedIn, isTrue);
      expect(s.accessToken, 'a2');
      expect(s.refreshToken, 'r2');
      expect(s.tenant, 'djolis');
      expect(s.customerName, 'Clinic A');
    });

    test('clear dan keyin kelgan rotate sessiyani tiriltirmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      // Refresh so'rovi havoda; foydalanuvchi chiqib ketdi; javob endi keldi.
      await s.clear();
      final writesBefore = store.writes.length;
      final calls = _countNotifications(s);
      expect(await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1'), isFalse);

      expect(s.isLoggedIn, isFalse);
      expect(s.accessToken, isNull);
      expect(s.refreshToken, isNull);
      expect(s.tenant, isNull);
      expect(store.writes.length, writesBefore);
      expect(await store.read(_kRefresh), isNull);
      expect(await store.read(_kTenant), isNull);
      expect(calls(), 0);
    });

    test('expectedRefreshToken mos kelmasa (eskirgan javob) hech narsa o\'zgarmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1');
      final writesBefore = store.writes.length;

      // Ikkinchi, eskirgan so'rov hali r1 bilan ketgan edi.
      expect(await s.rotate(_refresh('a-stale', 'r-stale'), expectedRefreshToken: 'r1'), isFalse);

      expect(s.accessToken, 'a2');
      expect(s.refreshToken, 'r2');
      expect(store.writes.length, writesBefore);
      expect(await store.read(_kRefresh), 'r2');
    });

    test('boshqa mijoz kirgandan keyin kelgan eski mijozning javobi hech narsani buzmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      // A kirdi va uning refresh so'rovi r1 bilan havoga ketdi.
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      const sentWith = 'r1';

      // So'rov havoda: A chiqib ketdi, B kirdi.
      await s.clear();
      await s.signIn(
        TokenResponse(
          accessToken: 'aB',
          refreshToken: 'rB',
          accessExpiresInMinutes: 15,
          customerId: 7,
          customerName: 'Clinic B',
        ),
        tenant: 'djolis',
      );
      final writesBefore = store.writes.length;
      final calls = _countNotifications(s);

      // A ning aylantirilgan javobi endi keldi.
      expect(await s.rotate(_refresh('aA2', 'rA2'), expectedRefreshToken: sentWith), isFalse);

      expect(s.accessToken, 'aB');
      expect(s.refreshToken, 'rB');
      expect(s.customerId, 7);
      expect(s.customerName, 'Clinic B');
      expect(store.writes.length, writesBefore);
      expect(await store.read(_kRefresh), 'rB');
      expect(await store.read(_kTenant), 'djolis');
      expect(calls(), 0);
    });

    test('hech qachon kirilmagan sessiyada rotate hech narsa yozmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      expect(await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1'), isFalse);

      expect(s.isLoggedIn, isFalse);
      expect(store.writes, isEmpty);
    });
  });

  group('Session.clear', () {
    test('hammasini o\'chiradi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.clear();

      expect(s.isLoggedIn, isFalse);
      expect(s.accessToken, isNull);
      expect(s.tenant, isNull);
      expect(s.customerId, isNull);
      expect(s.customerName, isNull);
      expect(await store.read(_kRefresh), isNull);
      expect(await store.read(_kTenant), isNull);
    });

    test('clear dan keyin yangi login oldingi mijoz kimligini olib kirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.clear();
      await s.signIn(_refresh('a2', 'r2'), tenant: 'djolis');

      expect(s.customerId, isNull);
      expect(s.customerName, isNull);
    });

    test('kirilgan sessiyada tinglovchilarni xabardor qiladi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final calls = _countNotifications(s);

      await s.clear();
      expect(calls(), 1);
    });

    test('allaqachon chiqilgan sessiyada xabar bermaydi', () async {
      final s = Session(store: InMemorySecureStore());
      final calls = _countNotifications(s);

      await s.clear();
      expect(calls(), 0);
    });

    test('o\'chirish yiqilsa ham xotira tozalanadi va ikkala kalitga urinadi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      store.failDeletes = true;

      await s.clear(); // tashlamasligi kerak

      expect(s.isLoggedIn, isFalse);
      expect(s.accessToken, isNull);
      expect(store.deleteAttempts,
          unorderedEquals([_kRefresh, _kTenant, _kLogin]));
    });
  });

  group('Session.clear(expectedRefreshToken)', () {
    test('mos kelsa chiqaradi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.clear(expectedRefreshToken: 'r1');

      expect(s.isLoggedIn, isFalse);
      expect(store.deleteAttempts,
          unorderedEquals([_kRefresh, _kTenant, _kLogin]));
    });

    test('A chiqdi, B kirdi, A ning eskirgan 401 javobi B ni chiqarib yubormaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      await s.signIn(_login('aA', 'rA'), tenant: 'djolis');
      await s.clear(); // A chiqdi (serverda uning refresh tokeni bekor qilindi)
      await s.signIn(
        TokenResponse(
          accessToken: 'aB',
          refreshToken: 'rB',
          accessExpiresInMinutes: 15,
          customerId: 7,
          customerName: 'Clinic B',
        ),
        tenant: 'djolis',
      );
      final deletesBefore = store.deleteAttempts.length;
      final calls = _countNotifications(s);

      // A ning havodagi refreshi 401 bilan qaytdi va tozalashni so'radi.
      await s.clear(expectedRefreshToken: 'rA');

      expect(s.isLoggedIn, isTrue);
      expect(s.accessToken, 'aB');
      expect(s.refreshToken, 'rB');
      expect(s.customerId, 7);
      expect(s.customerName, 'Clinic B');
      expect(store.deleteAttempts.length, deletesBefore);
      expect(await store.read(_kRefresh), 'rB');
      expect(await store.read(_kTenant), 'djolis');
      expect(calls(), 0);
    });

    test('mos kelmasa, xotirada hech kim bo\'lmasa ham hech narsa qilmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);

      await s.clear(expectedRefreshToken: 'rA');

      expect(store.deleteAttempts, isEmpty);
    });

    test('expectedRefreshToken berilmasa foydalanuvchi chiqishi har doim tozalaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.clear();

      expect(s.isLoggedIn, isFalse);
      expect(await store.read(_kRefresh), isNull);
    });
  });

  // Retry mantig'i Unit D mijozida yashaydi (`_send` so'rovdan oldin `epoch` ni
  // eslab qoladi va 401 da o'zgargan bo'lsa qayta urinmaydi). Bu yerda faqat
  // shu qaror tayanadigan primitiv tekshiriladi: epoch sessiya almashganda
  // o'zgaradi va token aylanishida o'zgarmaydi.
  group('Session.epoch', () {
    test('signIn, clear va haqiqiy restore oshiradi', () async {
      final store = InMemorySecureStore();
      final s = Session(store: store);
      var last = s.epoch;

      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      expect(s.epoch, greaterThan(last));
      last = s.epoch;

      await s.clear();
      expect(s.epoch, greaterThan(last));

      await store.write(_kRefresh, 'r9');
      await store.write(_kTenant, 'djolis');
      last = s.epoch;
      await s.restore();
      expect(s.isLoggedIn, isTrue);
      expect(s.epoch, greaterThan(last));
    });

    test('rotate oshirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final before = s.epoch;

      await s.rotate(_refresh('a2', 'r2'), expectedRefreshToken: 'r1');
      // Tashlab yuborilgan rotate ham.
      await s.rotate(_refresh('a3', 'r3'), expectedRefreshToken: 'r1');

      expect(s.epoch, before);
    });

    test('hech narsa qilmaydigan clear oshirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      final before = s.epoch;

      await s.clear();
      await s.clear(expectedRefreshToken: 'rX');
      expect(s.epoch, before);

      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      final signedIn = s.epoch;
      await s.clear(expectedRefreshToken: 'rX'); // mos kelmaydi
      expect(s.epoch, signedIn);
    });

    test('hech narsa topmagan restore oshirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      final before = s.epoch;

      await s.restore();
      expect(s.epoch, before);
    });

    test('o\'qish xatosi bilan tugagan restore (hech narsa tiklanmadi) oshirmaydi', () async {
      final store = FaultySecureStore()..failReads = true;
      final s = Session(store: store);
      final before = s.epoch;

      await s.restore();
      expect(s.epoch, before);
    });

    test('A so\'rovi ketgandan keyin B kirsa, A ning epochi eskirgan; faqat aylanish bo\'lsa — yo\'q', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('aA', 'rA'), tenant: 'djolis');
      final sentAt = s.epoch; // `_send` shuni eslab qoladi

      // Faqat token aylandi (boshqa so'rov refresh qildi): sessiya o'sha.
      await s.rotate(_refresh('aA2', 'rA2'), expectedRefreshToken: 'rA');
      expect(s.epoch, sentAt, reason: 'to\'g\'ridan-to\'g\'ri qayta urinish mumkin');

      // A chiqdi, B kirdi: A ning so'rovi endi B ning ishonch yorlig'ida ketmasligi kerak.
      await s.clear();
      await s.signIn(_login('aB', 'rB'), tenant: 'djolis');
      expect(s.epoch, isNot(sentAt), reason: 'qayta urinish rad etilishi kerak');
    });
  });

  group('Session — diskka nima tushadi', () {
    test('faqat refresh token va tenant yoziladi; access token hech qayerga tushmaydi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('access-secret', 'r1'), tenant: 'djolis');
      await s.rotate(_refresh('access-secret-2', 'r2'), expectedRefreshToken: 'r1');

      expect(store.writes.map((w) => w.$1).toSet(), {_kRefresh, _kTenant});
      for (final (_, value) in store.writes) {
        expect(value, isNot(contains('access-secret')));
      }
    });

    test('clear ikkala kalitni o\'chiradi', () async {
      final store = FaultySecureStore();
      final s = Session(store: store);
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.clear();

      expect(store.deleteAttempts,
          unorderedEquals([_kRefresh, _kTenant, _kLogin]));
    });
  });

  group('endedNotice (N15)', () {
    test('clear bilan beriladi va tinglovchi uni ko\'radi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      String? seen;
      s.addListener(() => seen = s.endedNotice);

      await s.clear(expectedRefreshToken: 'r1', endedNotice: 'parol o\'zgardi');

      expect(s.isLoggedIn, isFalse);
      expect(seen, "parol o'zgardi");
    });

    test('ochiq chiqish eski matnni o\'chiradi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');
      await s.clear(expectedRefreshToken: 'r1', endedNotice: 'x');
      await s.signIn(_login('a2', 'r2'), tenant: 'djolis');
      expect(s.endedNotice, isNull);

      await s.clear(expectedRefreshToken: 'r2', endedNotice: 'y');
      await s.clear();
      expect(s.endedNotice, isNull);
    });

    test('boshqa sessiyaning clear i matn qoldirmaydi', () async {
      final s = Session(store: InMemorySecureStore());
      await s.signIn(_login('a1', 'r1'), tenant: 'djolis');

      await s.clear(expectedRefreshToken: 'eski', endedNotice: 'x');

      expect(s.isLoggedIn, isTrue);
      expect(s.endedNotice, isNull);
    });
  });
}
