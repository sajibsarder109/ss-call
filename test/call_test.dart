import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ss_call/call_logic.dart';
import 'package:ss_call/update_checker.dart';

void main() {
  group('room code generation', () {
    test('is 32 hex chars (128-bit) and formats in groups', () {
      final hex = generateRoomHex(Random(42));
      expect(hex.length, 32);
      expect(RegExp(r'^[a-f0-9]{32}$').hasMatch(hex), isTrue);
      expect(roomNameForHex(hex), 'ss-call-$hex');
      final code = displayCodeForHex(hex);
      expect(code.replaceAll('-', ''), hex.toUpperCase());
      expect(code.split('-').length, 8);
    });

    test('secure codes differ between calls', () {
      final codes = List.generate(50, (_) => generateRoomHex()).toSet();
      expect(codes.length, 50);
    });
  });

  group('invite parsing', () {
    const host = 'fairmeeting.net';
    final hex = generateRoomHex(Random(7));
    final room = roomNameForHex(hex);

    test('parses display code with dashes', () {
      final p = parseInvite(displayCodeForHex(hex), defaultHost: host);
      expect(p?.host, host);
      expect(p?.room, room);
    });

    test('parses code with spaces and lowercase', () {
      final spaced = displayCodeForHex(hex).replaceAll('-', ' ').toLowerCase();
      expect(parseInvite(spaced, defaultHost: host)?.room, room);
    });

    test('parses full link and keeps its server', () {
      final p = parseInvite('যোগ দিন: https://meet.greenhost.net/$room ধন্যবাদ',
          defaultHost: host);
      expect(p?.host, 'meet.greenhost.net');
      expect(p?.room, room);
    });

    test('parses link with fragment config', () {
      final url = buildCallUrl(
          host: host, room: room, displayName: 'Sajib', audioOnly: false);
      final p = parseInvite(url, defaultHost: 'meet.jit.si');
      expect(p?.host, host);
      expect(p?.room, room);
    });

    test('rejects invalid input', () {
      expect(parseInvite('', defaultHost: host), isNull);
      expect(parseInvite('hello', defaultHost: host), isNull);
      expect(parseInvite('1234', defaultHost: host), isNull);
      expect(parseInvite('https://fairmeeting.net/', defaultHost: host),
          isNull);
      expect(parseInvite('javascript:alert(1)', defaultHost: host), isNull);
      // Corrupted/truncated links with stray '%' must return null, not throw.
      expect(parseInvite('https://fairmeeting.net/%zz', defaultHost: host),
          isNull);
      expect(
          parseInvite('https://fairmeeting.net/ss-call-abc%', defaultHost: host),
          isNull);
    });

    test('rejects links on unknown hosts (camera/mic grant safety)', () {
      // The call screen grants camera/mic to the invite host, so only
      // the known call servers may ever be accepted from a link.
      expect(
          parseInvite('https://evil.example.com/$room', defaultHost: host),
          isNull);
      expect(
          parseInvite('https://fairmeeting.net.evil.com/$room',
              defaultHost: host),
          isNull);
      expect(parseInvite('http://fairmeeting.net/$room', defaultHost: host),
          isNull);
    });

    test('marks whether the host came from a link or a bare code', () {
      expect(
          parseInvite('https://meet.jit.si/$room', defaultHost: host)
              ?.hostFromLink,
          isTrue);
      expect(parseInvite(displayCodeForHex(hex), defaultHost: host)
          ?.hostFromLink, isFalse);
      expect(parseInvite(room, defaultHost: host)?.hostFromLink, isFalse);
    });
  });

  group('call url', () {
    test('stays in app, sets name and audio-only start', () {
      final url = buildCallUrl(
          host: 'fairmeeting.net',
          room: 'ss-call-abc',
          displayName: 'Sajib Sarder',
          audioOnly: true);
      expect(url, startsWith('https://fairmeeting.net/ss-call-abc#'));
      expect(url, contains('config.disableDeepLinking=true'));
      expect(url, contains('config.startWithVideoMuted=true'));
      expect(url, contains('config.startWithAudioMuted=false'));
      expect(Uri.decodeComponent(url), contains('"Sajib Sarder"'));
    });

    test('video call starts with camera on', () {
      final url = buildCallUrl(
          host: 'fairmeeting.net',
          room: 'ss-call-abc',
          displayName: '',
          audioOnly: false);
      expect(url, contains('config.startWithVideoMuted=false'));
    });
  });

  group('recent calls', () {
    RecentCall entry(String room, int at) => RecentCall(
        host: 'fairmeeting.net',
        room: room,
        audioOnly: false,
        direction: 'created',
        atMillis: at);

    test('newest first, dedupes same room, caps at 30', () {
      var list = <RecentCall>[];
      for (var i = 0; i < 40; i++) {
        list = addRecent(list, entry('ss-call-room$i', i));
      }
      expect(list.length, kMaxRecentCalls);
      expect(list.first.room, 'ss-call-room39');
      list = addRecent(list, entry('ss-call-room39', 100));
      expect(list.where((r) => r.room == 'ss-call-room39').length, 1);
      expect(list.first.atMillis, 100);
    });

    test('encode/decode round trip and bad data is empty', () {
      final list = [entry('ss-call-aaaabbbb', 5), entry('ss-call-ccccdddd', 9)];
      final back = decodeRecents(encodeRecents(list));
      expect(back.length, 2);
      expect(back.first.room, 'ss-call-ccccdddd');
      expect(decodeRecents('not json'), isEmpty);
      expect(decodeRecents(null), isEmpty);
      expect(decodeRecents('[{"host":1}]'), isEmpty);
      // A stored recent on an unknown host is dropped, never opened.
      expect(
          decodeRecents(
              '[{"host":"evil.example.com","room":"ss-call-aaaabbbb"}]'),
          isEmpty);
    });
  });

  group('update helpers', () {
    test('version compare', () {
      expect(isNewerVersion('1.0.1', '1.0.0'), isTrue);
      expect(isNewerVersion('1.0.0', '1.0.0'), isFalse);
      expect(isNewerVersion('v2.0.0', '1.9.9'), isTrue);
    });

    test('picks ABI-matched SSCall asset', () {
      final assets = [
        const UpdateAsset('SSCall-v1.0.1-armeabi-v7a.apk', 'u1', 1),
        const UpdateAsset('SSCall-v1.0.1-arm64-v8a.apk', 'u2', 2),
      ];
      final picked = pickApkAsset(assets,
          version: '1.0.1', supportedAbis: ['arm64-v8a', 'armeabi-v7a']);
      expect(picked?.name, 'SSCall-v1.0.1-arm64-v8a.apk');
    });

    test('update APK dest stays inside the given files dir', () {
      expect(updateApkDestPath('/data/files', 'SSCall-v1.0.1-arm64-v8a.apk'),
          '/data/files/SSCall-v1.0.1-arm64-v8a.apk');
    });
  });

  group('update popup snooze (পরে 3 days, cross 7 days)', () {
    final now = DateTime(2026, 12, 31, 22, 0);

    bool show({
      bool manual = false,
      DateTime? at,
      DateTime? until,
      String? snoozed = '1.0.2',
      String latest = '1.0.2',
    }) =>
        shouldShowUpdatePopup(
          manual: manual,
          now: at ?? now,
          snoozeUntil: until,
          snoozedVersion: snoozed,
          latestVersion: latest,
        );

    test('পরে snoozes 3 days, cross snoozes 7 days, update does not', () {
      expect(updateSnoozeDuration(UpdatePopupChoice.later),
          const Duration(days: 3));
      expect(updateSnoozeDuration(UpdatePopupChoice.close),
          const Duration(days: 7));
      expect(updateSnoozeDuration(UpdatePopupChoice.update), isNull);
      expect(updateSnoozeUntil(now, UpdatePopupChoice.later),
          now.add(const Duration(days: 3)));
      expect(updateSnoozeUntil(now, UpdatePopupChoice.close),
          now.add(const Duration(days: 7)));
      expect(updateSnoozeUntil(now, UpdatePopupChoice.update), isNull);
    });

    test('no snooze stored shows the automatic popup', () {
      expect(show(until: null, snoozed: null), isTrue);
    });

    test('still snoozed before expiry, shows again at/after expiry', () {
      final until = updateSnoozeUntil(now, UpdatePopupChoice.later)!;
      expect(show(at: now.add(const Duration(days: 2, hours: 23)), until: until),
          isFalse);
      expect(show(at: until, until: until), isTrue);
      expect(
          show(at: now.add(const Duration(days: 4)), until: until), isTrue);
      final crossUntil = updateSnoozeUntil(now, UpdatePopupChoice.close)!;
      expect(show(at: now.add(const Duration(days: 6)), until: crossUntil),
          isFalse);
      expect(show(at: now.add(const Duration(days: 7)), until: crossUntil),
          isTrue);
    });

    test('a different, newer version overrides the snooze', () {
      final until = updateSnoozeUntil(now, UpdatePopupChoice.close)!;
      expect(
          show(
              at: now.add(const Duration(days: 1)),
              until: until,
              snoozed: '1.0.2',
              latest: '1.0.3'),
          isTrue);
      // Same version stays snoozed.
      expect(
          show(
              at: now.add(const Duration(days: 1)),
              until: until,
              snoozed: '1.0.2',
              latest: '1.0.2'),
          isFalse);
    });

    test('manual check always shows, ignoring any snooze', () {
      final until = updateSnoozeUntil(now, UpdatePopupChoice.close)!;
      expect(show(manual: true, until: until), isTrue);
      expect(show(manual: true, until: null, snoozed: null), isTrue);
    });
  });

  test('default server allows anonymous creation', () {
    expect(kCallServers.first.anonymousCreate, isTrue);
    expect(kCallServers.first.host, 'fairmeeting.net');
    expect(serverByHost('meet.jit.si')?.anonymousCreate, isFalse);
  });
}
