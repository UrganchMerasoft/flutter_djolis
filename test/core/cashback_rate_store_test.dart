import 'package:flutter_djolis/core/cashback_rate_store.dart';
import 'package:flutter_djolis/core/decimal.dart';
import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_test/flutter_test.dart';

CashbackRate _rate(String value) => CashbackRate(
      enabled: true,
      orderCurrencyId: 'USD',
      cashbackCurrencyId: 'UZS',
      rate: Decimal.tryParse(value),
    );

void main() {
  test('bir necha daqiqa ichida qayta so\'ralmaydi, keyin so\'raladi', () async {
    var now = DateTime(2026, 11, 17, 10);
    var calls = 0;
    final store = CashbackRateStore(() async {
      calls++;
      return _rate('12087.53');
    }, now: () => now);

    await store.refresh();
    await store.refresh();
    expect(calls, 1);
    expect(store.value!.rate.toString(), '12087.53');

    now = now.add(const Duration(minutes: 4));
    await store.refresh();
    expect(calls, 2);
  });

  test('checkout: force bilan har doim qayta so\'raladi', () async {
    var calls = 0;
    final store = CashbackRateStore(() async {
      calls++;
      return _rate('12100');
    }, now: () => DateTime(2026, 11, 17, 10));

    await store.refresh();
    await store.refresh(force: true);
    expect(calls, 2);
  });

  test('kundan kunga o\'tmaydi: yarim tundan keyin qiymat yo\'q', () async {
    var now = DateTime(2026, 11, 17, 23, 59);
    final store = CashbackRateStore(() async => _rate('12100'), now: () => now);

    await store.refresh();
    expect(store.value, isNotNull);

    now = DateTime(2026, 11, 18, 0, 1);
    expect(store.value, isNull);
  });

  test('xato jim: shu kungi eski qiymat qoladi', () async {
    var fail = false;
    var now = DateTime(2026, 11, 17, 10);
    final store = CashbackRateStore(() async {
      if (fail) throw Exception('tarmoq');
      return _rate('12100');
    }, now: () => now);

    await store.refresh();
    fail = true;
    now = now.add(const Duration(minutes: 10));
    await store.refresh();

    expect(store.value!.rate.toString(), '12100');
  });

  test('tinglovchiga javobdan keyin xabar beradi', () async {
    final store = CashbackRateStore(() async => _rate('12100'),
        now: () => DateTime(2026, 11, 17, 10));
    var notified = 0;
    store.addListener(() => notified++);

    await store.refresh();

    expect(notified, 1);
  });

  group('kampaniya nomi (djolis, «shundan Juma bonusi»)', () {
    test('kurs bilan birga so\'raladi va shu kungacha turadi', () async {
      var now = DateTime(2026, 12, 11, 10);
      final store = CashbackRateStore(
        () async => _rate('12100'),
        loadCampaignName: () async => 'Juma bonusi',
        now: () => now,
      );

      await store.refresh();
      expect(store.campaignName, 'Juma bonusi');

      now = DateTime(2026, 12, 12, 0, 1);
      expect(store.campaignName, isNull);
    });

    test('kampaniya so\'rovi yiqilsa kurs baribir keladi, nom null', () async {
      final store = CashbackRateStore(
        () async => _rate('12100'),
        loadCampaignName: () async => throw Exception('500'),
        now: () => DateTime(2026, 12, 11, 10),
      );

      await store.refresh();
      expect(store.value!.rate.toString(), '12100');
      expect(store.campaignName, isNull);
    });
  });
}
