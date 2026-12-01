import 'package:flutter/material.dart';
import 'package:flutter_djolis/core/update_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('require bir marta xabar beradi, takroriysi bezovta qilmaydi', () {
    // `426` o'nlab so'rovdan kelishi mumkin — har biri qayta chizishni
    // boshlab yuborsa, ekran bekorga tebranardi.
    final gate = UpdateGate();
    var notes = 0;
    gate.addListener(() => notes++);

    expect(gate.required, isFalse);

    gate.require(message: 'Ilovani yangilang');
    gate.require(message: 'Ilovani yangilang');

    expect(gate.required, isTrue);
    expect(gate.message, 'Ilovani yangilang');
    expect(notes, 1);
  });

  test('matn yangilansa yana xabar beradi', () {
    final gate = UpdateGate()..require(message: 'birinchi');
    var notes = 0;
    gate.addListener(() => notes++);

    gate.require(message: 'ikkinchi');

    expect(gate.message, 'ikkinchi');
    expect(notes, 1);
  });

  test('bo\'sh matn saqlanganini o\'chirmaydi', () {
    final gate = UpdateGate()..require(message: 'serverning matni');
    gate.require();
    expect(gate.message, 'serverning matni');
  });

  test('do\'kon havolasi platformaga qarab tanlanadi', () {
    expect(
      storeUrl(platform: TargetPlatform.iOS),
      'https://apps.apple.com/app/id6736938912',
    );
    expect(
      storeUrl(platform: TargetPlatform.android),
      'https://play.google.com/store/apps/details?id=uz.merasoft.flutter_djolis',
    );
  });
}
