import 'dart:async';

import 'package:flutter_djolis/core/secure_store.dart';

/// Testlar uchun: xato tashlay oladigan va nima bo'lganini yozib boradigan
/// xotira saqlagichi.
///
/// - `failReads` / `failWrites` / `failDeletes` — mos amal `StateError` tashlaydi
///   (haqiqiy plugin ham shunday yiqiladi: masalan Android auto-backup tiklagach
///   Keystore kaliti yo'qolganda).
/// - `writeGate` — o'rnatilsa, yozuv **darrov qo'llanadi** (platforma kanali
///   buyruqlarni tartib bilan bajaradi), lekin chaqiruvchi kafolat berilmaguncha
///   kutadi. Shu bilan "yozuv o'rtasida logout" holati qayta hosil qilinadi.
class FaultySecureStore extends InMemorySecureStore {
  bool failReads = false;
  bool failWrites = false;
  bool failDeletes = false;
  Completer<void>? writeGate;

  /// `writeGate` ning o'qish uchun juftligi: qiymat o'qiladi, lekin chaqiruvchi
  /// kafolat berilmaguncha kutadi.
  Completer<void>? readGate;

  /// Muvaffaqiyatli va muvaffaqiyatsiz urinishlar, tartib bilan.
  final List<(String, String)> writes = [];
  final List<String> deleteAttempts = [];

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('read failed');
    final value = await super.read(key);
    await readGate?.future;
    return value;
  }

  @override
  Future<void> write(String key, String value) async {
    writes.add((key, value));
    if (failWrites) throw StateError('write failed');
    await super.write(key, value);
    await writeGate?.future;
  }

  @override
  Future<void> delete(String key) async {
    deleteAttempts.add(key);
    if (failDeletes) throw StateError('delete failed');
    await super.delete(key);
  }
}
