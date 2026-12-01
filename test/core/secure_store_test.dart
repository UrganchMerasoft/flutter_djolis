import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/secure_store.dart';

import '../support/faulty_secure_store.dart';

void main() {
  group('InMemorySecureStore', () {
    test('yozadi va o\'qiydi', () async {
      final store = InMemorySecureStore();
      await store.write('k', 'v');
      expect(await store.read('k'), 'v');
    });

    test('yo\'q kalit uchun null', () async {
      final store = InMemorySecureStore();
      expect(await store.read('yo\'q'), isNull);
    });

    test('o\'chiradi', () async {
      final store = InMemorySecureStore();
      await store.write('k', 'v');
      await store.delete('k');
      expect(await store.read('k'), isNull);
    });
  });

  // `Session` testlari uchun yordamchi: haqiqiy plugin xato tashlaganda ham
  // sessiya ishlashini tekshirish uchun xato tashlay oladigan saqlagich.
  group('FaultySecureStore', () {
    test('xato rejimida o\'qish, yozish va o\'chirish tashlaydi', () async {
      final store = FaultySecureStore();
      await store.write('k', 'v');

      store
        ..failReads = true
        ..failWrites = true
        ..failDeletes = true;

      await expectLater(store.read('k'), throwsStateError);
      await expectLater(store.write('k', 'x'), throwsStateError);
      await expectLater(store.delete('k'), throwsStateError);
    });

    test('muvaffaqiyatsiz yozuv qiymatni o\'zgartirmaydi, lekin urinish qayd etiladi', () async {
      final store = FaultySecureStore();
      await store.write('k', 'v');
      store.failWrites = true;
      await expectLater(store.write('k', 'x'), throwsStateError);

      store.failWrites = false;
      expect(await store.read('k'), 'v');
      expect(store.writes, [('k', 'v'), ('k', 'x')]);
    });

    test('muvaffaqiyatsiz o\'chirish qiymatni qoldiradi, urinish qayd etiladi', () async {
      final store = FaultySecureStore();
      await store.write('k', 'v');
      store.failDeletes = true;
      await expectLater(store.delete('k'), throwsStateError);

      store.failDeletes = false;
      expect(await store.read('k'), 'v');
      expect(store.deleteAttempts, ['k']);
    });

    test('writeGate yozuvni darrov qo\'llaydi, lekin chaqiruvchini kutdiradi', () async {
      final store = FaultySecureStore()..writeGate = Completer<void>();
      var done = false;
      final pending = store.write('k', 'v').then((_) => done = true);

      await Future<void>.delayed(Duration.zero);
      expect(await store.read('k'), 'v');
      expect(done, isFalse);

      store.writeGate!.complete();
      await pending;
      expect(done, isTrue);
    });
  });
}
