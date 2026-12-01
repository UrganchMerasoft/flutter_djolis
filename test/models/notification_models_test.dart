import 'dart:convert';

import 'package:flutter_djolis/models/app_notification.dart';
import 'package:flutter_djolis/models/story.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

/// `GET /eshop/notifications` qatori: §1 dagi hamma maydon bilan.
const _fullNotification = '''
{"id":1201,"type":"BROADCAST","title":"Yangi aksiya","body":"Oktyabr oyida…",
 "imageUrl":"/files/broadcast/1201.jpg","mediaUrl":"/files/broadcast/1201.mp4",
 "mediaType":"VIDEO","referenceType":"BROADCAST","referenceId":55,
 "isRead":true,"insertAt":"2026-10-22T10:15:00","readAt":"2026-10-22T11:00:00"}
''';

/// Hamma ixtiyoriy maydoni `null` bo'lgan qator: `id` / `type` / `isRead`
/// qoladi.
const _nullNotification = '''
{"id":1202,"type":"GENERAL","title":null,"body":null,"imageUrl":null,
 "mediaUrl":null,"mediaType":null,"referenceType":null,"referenceId":null,
 "isRead":false,"insertAt":null,"readAt":null}
''';

/// Ixtiyoriy kalitlarning **o'zi yo'q** qator (uchinchi holat).
const _sparseNotification = '{"id":1203,"type":"ORDER_CREATED"}';

/// `GET /eshop/stories` elementi: §7 dagi hamma maydon bilan.
const _fullStory = '''
{"id":12,"caption":"Yangi mahsulot","mediaType":"IMAGE",
 "mediaUrl":"/files/stories/12.jpg","thumbnailUrl":"/files/stories/12-thumb.jpg",
 "durationSeconds":5,"expiresAt":"2026-10-25T23:59:00"}
''';

const _nullStory = '''
{"id":13,"caption":null,"mediaType":null,"mediaUrl":null,"thumbnailUrl":null,
 "durationSeconds":null,"expiresAt":null}
''';

const _sparseStory = '{"id":14}';

void main() {
  group('AppNotification — to\'liq javob', () {
    test('hamma maydonni o\'qiydi', () {
      final n = AppNotification.fromJson(_json(_fullNotification));

      expect(n.id, 1201);
      expect(n.type, 'BROADCAST');
      expect(n.title, 'Yangi aksiya');
      expect(n.body, 'Oktyabr oyida…');
      expect(n.imageUrl, '/files/broadcast/1201.jpg');
      expect(n.mediaUrl, '/files/broadcast/1201.mp4');
      expect(n.mediaType, 'VIDEO');
      expect(n.referenceType, 'BROADCAST');
      expect(n.referenceId, 55);
      expect(n.isRead, isTrue);
      expect(n.insertAt, DateTime.utc(2026, 10, 22, 10, 15));
      expect(n.readAt, DateTime.utc(2026, 10, 22, 11, 0));
    });

    test('nisbiy havola o\'zgartirilmay saqlanadi (prefiks ekranning ishi)', () {
      final n = AppNotification.fromJson(_json(_fullNotification));

      expect(n.imageUrl, startsWith('/files/'));
    });
  });

  group('AppNotification — hammasi null', () {
    test('ixtiyoriy maydonlar null bo\'lib qoladi', () {
      final n = AppNotification.fromJson(_json(_nullNotification));

      expect(n.id, 1202);
      expect(n.type, 'GENERAL');
      expect(n.title, isNull);
      expect(n.body, isNull);
      expect(n.imageUrl, isNull);
      expect(n.mediaUrl, isNull);
      expect(n.mediaType, isNull);
      expect(n.referenceType, isNull);
      expect(n.referenceId, isNull);
      expect(n.insertAt, isNull);
      expect(n.readAt, isNull);
    });

    test('isRead: false — o\'qilmagan', () {
      expect(AppNotification.fromJson(_json(_nullNotification)).isRead, isFalse);
    });
  });

  group('AppNotification — ixtiyoriy kalitlar umuman yo\'q', () {
    test('yo\'q satr maydonlari bo\'sh satr emas, null', () {
      final n = AppNotification.fromJson(_json(_sparseNotification));

      expect(n.title, isNull);
      expect(n.body, isNull);
      expect(n.imageUrl, isNull);
      expect(n.mediaUrl, isNull);
      expect(n.mediaType, isNull);
      expect(n.referenceType, isNull);
    });

    test('referenceId yo\'q bo\'lsa 0 emas, null (0 bilan navigatsiya 404 bo\'lardi)',
        () {
      final n = AppNotification.fromJson(_json(_sparseNotification));

      expect(n.referenceId, isNull);
      expect(n.referenceId, isNot(0));
    });

    test('insertAt / readAt yo\'q bo\'lsa null, sana fabrikatsiya qilinmaydi', () {
      final n = AppNotification.fromJson(_json(_sparseNotification));

      expect(n.insertAt, isNull);
      expect(n.readAt, isNull);
    });

    test('isRead yo\'q bo\'lsa false: qator o\'qilmagan bo\'lib qoladi', () {
      // Teskarisi (`true` default) qatorni jimgina yashirib qo'yardi.
      expect(AppNotification.fromJson(_json(_sparseNotification)).isRead, isFalse);
    });

    test('isRead satr bo\'lib kelsa ham false ("true" qabul qilinmaydi)', () {
      final n = AppNotification.fromJson(_json('{"id":1,"type":"GENERAL","isRead":"true"}'));

      expect(n.isRead, isFalse);
    });
  });

  group('AppNotification — buzuq javob exception tashlamaydi', () {
    test('noto\'g\'ri turdagi maydonlar yiqitmaydi', () {
      final n = AppNotification.fromJson(_json(
        '{"id":7,"type":5,"title":true,"referenceId":"55","isRead":1,'
        '"insertAt":123,"imageUrl":[]}',
      ));

      expect(n.id, 7);
      // `type` satr emas → bo'sh satr; noma'lum tur sifatida qaraladi.
      expect(n.type, '');
      expect(n.isKnownType, isFalse);
      expect(n.title, isNull);
      // Satr bo'lib kelgan id raqamga aylantirilmaydi.
      expect(n.referenceId, isNull);
      expect(n.isRead, isFalse);
      expect(n.insertAt, isNull);
      expect(n.imageUrl, isNull);
    });

    test('kasr referenceId jimgina yaxlitlanmaydi', () {
      final n = AppNotification.fromJson(_json('{"id":7,"type":"GENERAL","referenceId":55.5}'));

      expect(n.referenceId, isNull);
    });
  });

  group('AppNotification.tryParse', () {
    test('to\'g\'ri qator o\'qiladi', () {
      expect(AppNotification.tryParse(_json(_fullNotification)), isNotNull);
    });

    test('obyekt bo\'lmagan element null', () {
      expect(AppNotification.tryParse('qator'), isNull);
      expect(AppNotification.tryParse(42), isNull);
      expect(AppNotification.tryParse(null), isNull);
    });

    test('idsiz qator null: uni o\'qilgan qilib bo\'lmaydi', () {
      expect(AppNotification.tryParse(_json('{"type":"GENERAL"}')), isNull);
    });

    test('id 0 yoki manfiy bo\'lsa null', () {
      expect(AppNotification.tryParse(_json('{"id":0,"type":"GENERAL"}')), isNull);
      expect(AppNotification.tryParse(_json('{"id":-3,"type":"GENERAL"}')), isNull);
    });

    test('faqat id va type bo\'lgan qator baribir qaytariladi', () {
      final n = AppNotification.tryParse(_json(_sparseNotification));

      expect(n, isNotNull);
      expect(n!.id, 1203);
      expect(n.type, 'ORDER_CREATED');
    });
  });

  group('AppNotification — type helperlari', () {
    test('hujjat sanagan 11 ta qiymat taniladi (§13)', () {
      expect(AppNotification.knownTypes, hasLength(11));
      for (final type in AppNotification.knownTypes) {
        final n = AppNotification.fromJson(_json('{"id":1,"type":"$type"}'));
        expect(n.isKnownType, isTrue, reason: type);
      }
    });

    test('noma\'lum kelajak turi yiqitmaydi, faqat isKnownType false bo\'ladi', () {
      final n = AppNotification.fromJson(_json('{"id":1,"type":"ORDER_FROZEN"}'));

      expect(n.type, 'ORDER_FROZEN');
      expect(n.isKnownType, isFalse);
      expect(n.isBroadcast, isFalse);
    });

    test('ORDER_RETURNED taniladi, garchi server uni hech qachon yubormasa (N14)',
        () {
      expect(AppNotification.knownTypes, contains('ORDER_RETURNED'));
    });

    test('isBroadcast faqat BROADCAST uchun', () {
      expect(AppNotification.fromJson(_json(_fullNotification)).isBroadcast, isTrue);
      expect(
        AppNotification.fromJson(_json('{"id":1,"type":"GENERAL"}')).isBroadcast,
        isFalse,
      );
    });

    test('hasMedia faqat mediaUrl bo\'yicha (mediaType qiymatlari sanalmagan)', () {
      expect(AppNotification.fromJson(_json(_fullNotification)).hasMedia, isTrue);
      // N12: bugun kelib turgan holat — maydon bor, qiymati yo'q.
      expect(AppNotification.fromJson(_json(_nullNotification)).hasMedia, isFalse);
      // mediaType bor, mediaUrl yo'q → pleyer ochilmaydi.
      expect(
        AppNotification.fromJson(_json('{"id":1,"type":"GENERAL","mediaType":"VIDEO"}'))
            .hasMedia,
        isFalse,
      );
    });
  });

  group('AppNotification — navigatsiya helperlari (§3)', () {
    AppNotification parse(String body) => AppNotification.fromJson(_json(body));

    test('SALES_ORDER + id → buyurtma', () {
      final n = parse('{"id":1,"type":"ORDER_CREATED",'
          '"referenceType":"SALES_ORDER","referenceId":9012}');

      expect(n.opensOrder, isTrue);
      expect(n.referenceId, 9012);
      expect(n.isTappable, isTrue);
    });

    test('SALES_ORDER idsiz bosilmaydi (404 ga olib borardi)', () {
      final n = parse('{"id":1,"type":"ORDER_CREATED","referenceType":"SALES_ORDER"}');

      expect(n.opensOrder, isFalse);
      expect(n.isTappable, isFalse);
    });

    test('TRANSFER + id → konsignatsiya yetkazmasi (§23)', () {
      final n = parse('{"id":1,"type":"CONSIGNMENT_FILL_UP",'
          '"referenceType":"TRANSFER","referenceId":4120}');

      expect(n.opensConsignment, isTrue);
      expect(n.referenceId, 4120);
      expect(n.isTappable, isTrue);
    });

    test('TRANSFER idsiz bosilmaydi (404 ga olib borardi)', () {
      final n = parse('{"id":1,"type":"CONSIGNMENT_FILL_UP",'
          '"referenceType":"TRANSFER"}');

      expect(n.opensConsignment, isFalse);
      expect(n.isTappable, isFalse);
    });

    test('DEBT_PAYMENT id talab qilmaydi (§13: "no id")', () {
      final n = parse('{"id":1,"type":"PAYMENT_RECEIVED","referenceType":"DEBT_PAYMENT"}');

      expect(n.opensDebt, isTrue);
      expect(n.referenceId, isNull);
      expect(n.isTappable, isTrue);
    });

    test('CASH_COLLECTION_REQUEST → so\'rovlar ro\'yxati (§11.6)', () {
      final n = parse('{"id":1,"type":"GENERAL",'
          '"referenceType":"CASH_COLLECTION_REQUEST","referenceId":5501}');

      expect(n.opensCashCollection, isTrue);
      expect(n.isTappable, isTrue);
    });

    test('BROADCAST → oddiy detal', () {
      expect(parse(_fullNotification).opensBroadcast, isTrue);
    });

    test('referenceType null yoki noma\'lum bo\'lsa qator bosilmaydi', () {
      expect(parse(_nullNotification).isTappable, isFalse);
      expect(parse('{"id":1,"type":"GENERAL","referenceType":"WAREHOUSE"}').isTappable,
          isFalse);
    });
  });

  group('Story — to\'liq javob', () {
    test('hamma maydonni o\'qiydi', () {
      final s = Story.fromJson(_json(_fullStory));

      expect(s.id, 12);
      expect(s.caption, 'Yangi mahsulot');
      expect(s.mediaType, 'IMAGE');
      expect(s.mediaUrl, '/files/stories/12.jpg');
      expect(s.thumbnailUrl, '/files/stories/12-thumb.jpg');
      expect(s.durationSeconds, 5);
      expect(s.expiresAt, DateTime.utc(2026, 10, 25, 23, 59));
    });

    test('IMAGE / VIDEO ajratiladi', () {
      expect(Story.fromJson(_json(_fullStory)).isImage, isTrue);
      expect(Story.fromJson(_json(_fullStory)).isVideo, isFalse);

      final video = Story.fromJson(
        _json('{"id":15,"mediaType":"VIDEO","mediaUrl":"/files/s15.mp4"}'),
      );
      expect(video.isVideo, isTrue);
      expect(video.isImage, isFalse);
    });

    test('noma\'lum mediaType ikkala helperda ham false', () {
      final s = Story.fromJson(_json('{"id":16,"mediaType":"GIF","mediaUrl":"/f.gif"}'));

      expect(s.isImage, isFalse);
      expect(s.isVideo, isFalse);
      // Havola bor — ko'rsatish baribir mumkin.
      expect(s.isDisplayable, isTrue);
    });
  });

  group('Story — hammasi null', () {
    test('ixtiyoriy maydonlar null bo\'lib qoladi', () {
      final s = Story.fromJson(_json(_nullStory));

      expect(s.id, 13);
      expect(s.caption, isNull);
      expect(s.mediaType, isNull);
      expect(s.mediaUrl, isNull);
      expect(s.thumbnailUrl, isNull);
      expect(s.durationSeconds, isNull);
      expect(s.expiresAt, isNull);
      expect(s.isDisplayable, isFalse);
    });
  });

  group('Story — ixtiyoriy kalitlar umuman yo\'q', () {
    test('durationSeconds yo\'q bo\'lsa 0 emas, null', () {
      final s = Story.fromJson(_json(_sparseStory));

      // `0` bo'lsa story ko'z ochib yumguncha o'tib ketardi.
      expect(s.durationSeconds, isNull);
      expect(s.durationSeconds, isNot(0));
    });

    test('yo\'q satr maydonlari bo\'sh satr emas, null', () {
      final s = Story.fromJson(_json(_sparseStory));

      expect(s.caption, isNull);
      expect(s.mediaUrl, isNull);
      expect(s.thumbnailUrl, isNull);
      expect(s.mediaType, isNull);
      expect(s.expiresAt, isNull);
    });

    test('mediaType yo\'q bo\'lsa IMAGE deb taxmin qilinmaydi', () {
      final s = Story.fromJson(_json(_sparseStory));

      expect(s.isImage, isFalse);
      expect(s.isVideo, isFalse);
    });
  });

  group('Story — buzuq javob va tryParse', () {
    test('noto\'g\'ri turdagi maydonlar exception tashlamaydi', () {
      final s = Story.fromJson(
        _json('{"id":17,"caption":5,"durationSeconds":"5","expiresAt":true,'
            '"mediaUrl":{"a":1}}'),
      );

      expect(s.id, 17);
      expect(s.caption, isNull);
      expect(s.durationSeconds, isNull);
      expect(s.expiresAt, isNull);
      expect(s.mediaUrl, isNull);
    });

    test('kasr durationSeconds jimgina yaxlitlanmaydi', () {
      expect(
        Story.fromJson(_json('{"id":18,"durationSeconds":4.5}')).durationSeconds,
        isNull,
      );
    });

    test('tryParse: obyekt bo\'lmagan va idsiz elementlar null', () {
      expect(Story.tryParse('story'), isNull);
      expect(Story.tryParse(null), isNull);
      expect(Story.tryParse(_json('{"caption":"id yo\'q"}')), isNull);
      expect(Story.tryParse(_json('{"id":0}')), isNull);
    });

    test('tryParse: mediaUrl yo\'qligi tashlash sababi emas', () {
      // Aks holda "nechta story bor" hisobi server bilan farq qilardi.
      expect(Story.tryParse(_json(_sparseStory)), isNotNull);
    });
  });
}
