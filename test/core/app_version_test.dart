import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/app_version.dart';

void main() {
  group('formatAppVersion', () {
    test('build raqamini qo\'shadi', () {
      expect(formatAppVersion('1.0.5', '5'), '1.0.5+5');
    });

    test('build bo\'sh bo\'lsa faqat versiyani qaytaradi', () {
      expect(formatAppVersion('1.0.5', ''), '1.0.5');
    });

    test('versiyada allaqachon build bo\'lsa takrorlamaydi', () {
      expect(formatAppVersion('1.0.5+5', '5'), '1.0.5+5');
    });
  });

  test('pubspec versiyasi server kutgan shaklda', () async {
    // Server `N.N.N` yoki `N.N.N+N` dan boshqasini **tushunmaydi** va
    // `426` qaytaradi (§21.18 Q181.2.4): `1.0.5-beta`, `v1.0.5`,
    // `1.0.5+abc` — hammasi yaroqsiz. Shuning uchun pubspec'ga qo'shimcha
    // qo'shilsa, do'kondagi build butun mijozlar uchun bloklanib qolardi.
    final pubspec = await File('pubspec.yaml').readAsLines();
    final line = pubspec.firstWhere((l) => l.startsWith('version:'));
    final raw = line.split(':')[1].trim();
    final parts = raw.split('+');
    final header = formatAppVersion(parts.first, parts.length > 1 ? parts[1] : '');

    expect(RegExp(r'^\d+\.\d+\.\d+(\+\d+)?$').hasMatch(header), isTrue,
        reason: '`X-App-Version: $header` serverda yaroqsiz bo\'lardi');
  });
}
