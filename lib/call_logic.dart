/// Pure call logic for SS Call: servers, room codes, invite parsing,
/// call URL building and recent-call storage encoding.
/// No Flutter imports so every rule here is unit-tested.
library;

import 'dart:convert';
import 'dart:math';

class CallServer {
  final String id;
  final String host;
  final String label;
  final String noteBn;

  /// True when a room can be created without any account/login.
  final bool anonymousCreate;
  const CallServer({
    required this.id,
    required this.host,
    required this.label,
    required this.noteBn,
    required this.anonymousCreate,
  });
}

/// Call servers, verified live on 2026-12-28:
/// - fairmeeting.net loads and allows anonymous room creation
///   (fair-use: private, occasional, max about 1 hour per call).
/// - meet.greenhost.net loads a public Jitsi instance, no login wall.
/// - meet.jit.si requires the host to sign in (Google/Facebook/GitHub)
///   and caps meetings at 95 minutes; kept only as a labelled fallback.
const List<CallServer> kCallServers = [
  CallServer(
    id: 'fairmeeting',
    host: 'fairmeeting.net',
    label: 'Fairmeeting (login ছাড়া)',
    noteBn: 'Login লাগে না। Fair-use: ব্যক্তিগত ব্যবহার, এক কলে প্রায় ১ ঘণ্টা পর্যন্ত।',
    anonymousCreate: true,
  ),
  CallServer(
    id: 'greenhost',
    host: 'meet.greenhost.net',
    label: 'Greenhost (login ছাড়া)',
    noteBn: 'Login ছাড়া বিকল্প সার্ভার। প্রথমটা না চললে এটা বেছে নিন।',
    anonymousCreate: true,
  ),
  CallServer(
    id: 'jitsi',
    host: 'meet.jit.si',
    label: 'Jitsi official (host login লাগবে)',
    noteBn: 'কল শুরু করা ব্যক্তিকে Google/Facebook/GitHub দিয়ে login করতে হবে। এক কলে সর্বোচ্চ ৯৫ মিনিট।',
    anonymousCreate: false,
  ),
];

CallServer serverById(String? id) => kCallServers.firstWhere(
      (s) => s.id == id,
      orElse: () => kCallServers.first,
    );

CallServer? serverByHost(String host) {
  for (final s in kCallServers) {
    if (s.host == host.toLowerCase()) return s;
  }
  return null;
}

/// A room code is 128 bits of randomness (32 hex chars) so nobody can
/// guess a call. Anyone who has the code/link can join, which is why
/// the app warns to share it only with trusted people.
String generateRoomHex([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

String roomNameForHex(String hex) => 'ss-call-$hex';

/// Human-shareable code: uppercase hex in groups of four.
String displayCodeForHex(String hex) {
  final up = hex.toUpperCase();
  final groups = <String>[];
  for (var i = 0; i < up.length; i += 4) {
    groups.add(up.substring(i, i + 4 > up.length ? up.length : i + 4));
  }
  return groups.join('-');
}

String inviteLink(String host, String room) => 'https://$host/$room';

class ParsedInvite {
  final String host;
  final String room;

  /// True when the host came from a pasted link. False for a bare code,
  /// where the host is only the joiner's currently selected server — if
  /// the creator used a different server, a code-only join would land
  /// in a different room, so the UI confirms the server first.
  final bool hostFromLink;
  const ParsedInvite(this.host, this.room, {this.hostFromLink = false});
  String get link => inviteLink(host, room);
}

final RegExp _roomPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{7,127}$');
final RegExp _hex32 = RegExp(r'^[a-f0-9]{32}$');
final RegExp _urlPattern = RegExp(r'https?://[^\s]+', caseSensitive: false);

/// Parse whatever the user pasted: a full invite link, an SS Call code
/// with or without dashes/spaces, or a raw room name from one of our
/// links. A link is accepted ONLY on one of the known call servers
/// ([kCallServers]) over https: the call screen grants camera/mic to
/// the invite's host, so an arbitrary pasted site must never become
/// that host. Returns null for invalid input.
ParsedInvite? parseInvite(String input, {required String defaultHost}) {
  final text = input.trim();
  if (text.isEmpty) return null;

  final urlMatch = _urlPattern.firstMatch(text);
  if (urlMatch != null) {
    final uri = Uri.tryParse(urlMatch.group(0)!);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    if (serverByHost(host) == null) return null;
    final segments =
        uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (segments.isEmpty) return null;
    // pathSegments are already percent-decoded; decoding again throws
    // on a corrupted link containing '%' instead of returning null.
    final room = segments.last.trim();
    if (!_roomPattern.hasMatch(room)) return null;
    return ParsedInvite(host, room, hostFromLink: true);
  }

  // Code form: strip grouping characters and an optional prefix.
  var compact = text.replaceAll(RegExp(r'[\s\-_]'), '').toLowerCase();
  if (compact.startsWith('sscall')) compact = compact.substring(6);
  if (_hex32.hasMatch(compact)) {
    return ParsedInvite(defaultHost, roomNameForHex(compact));
  }
  // Raw room name copied from a link.
  final raw = text.replaceAll(RegExp(r'\s'), '');
  if (raw.toLowerCase().startsWith('ss-call-') &&
      _roomPattern.hasMatch(raw)) {
    return ParsedInvite(defaultHost, raw.toLowerCase());
  }
  return null;
}

/// Build the in-app call URL. Fragment config keeps the call inside the
/// app (no deep-link jump to a store/app), skips the prejoin screen when
/// the server honours it, sets the display name and the audio/video
/// start state. Unknown keys are ignored by Jitsi, so this degrades to
/// the normal prejoin screen instead of breaking.
String buildCallUrl({
  required String host,
  required String room,
  required String displayName,
  required bool audioOnly,
}) {
  final name = displayName.trim().isEmpty ? 'SS Call user' : displayName.trim();
  final params = <String>[
    'config.disableDeepLinking=true',
    'config.prejoinConfig.enabled=false',
    'config.startWithAudioMuted=false',
    'config.startWithVideoMuted=${audioOnly ? 'true' : 'false'}',
    'config.subject=${Uri.encodeComponent('"SS Call"')}',
    'userInfo.displayName=${Uri.encodeComponent('"$name"')}',
  ];
  return 'https://$host/$room#${params.join('&')}';
}

String inviteShareText({
  required String host,
  required String room,
  required bool audioOnly,
}) {
  final hex = room.startsWith('ss-call-') ? room.substring(8) : '';
  final codeLine =
      hex.length == 32 ? '\nকোড: ${displayCodeForHex(hex)}' : '';
  return 'SS Call-এ ${audioOnly ? 'অডিও' : 'ভিডিও'} কলে যোগ দিন:\n'
      '${inviteLink(host, room)}$codeLine\n'
      'লিংকটা শুধু বিশ্বস্ত মানুষের সঙ্গে শেয়ার করুন — লিংক যার কাছে থাকবে, সে-ই কলে ঢুকতে পারবে।';
}

class RecentCall {
  final String host;
  final String room;
  final bool audioOnly;

  /// 'created' or 'joined'
  final String direction;
  final int atMillis;
  const RecentCall({
    required this.host,
    required this.room,
    required this.audioOnly,
    required this.direction,
    required this.atMillis,
  });

  String get link => inviteLink(host, room);
  String get key => '$host/$room';

  Map<String, Object?> toJson() => {
        'host': host,
        'room': room,
        'audioOnly': audioOnly,
        'direction': direction,
        'at': atMillis,
      };

  static RecentCall? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final host = raw['host'];
    final room = raw['room'];
    if (host is! String || room is! String) return null;
    // Only known call servers: a stored recent must never point the
    // call screen (and its camera/mic grant) at an arbitrary host.
    if (serverByHost(host) == null || !_roomPattern.hasMatch(room)) {
      return null;
    }
    return RecentCall(
      host: host,
      room: room,
      audioOnly: raw['audioOnly'] == true,
      direction: raw['direction'] == 'joined' ? 'joined' : 'created',
      atMillis: (raw['at'] as num?)?.toInt() ?? 0,
    );
  }
}

const int kMaxRecentCalls = 30;

/// Newest first, one entry per room, capped. Pure so it is unit-tested.
List<RecentCall> addRecent(List<RecentCall> existing, RecentCall entry) {
  final out = <RecentCall>[entry];
  for (final r in existing) {
    if (r.key != entry.key) out.add(r);
  }
  out.sort((a, b) => b.atMillis.compareTo(a.atMillis));
  return out.take(kMaxRecentCalls).toList();
}

String encodeRecents(List<RecentCall> recents) =>
    jsonEncode(recents.map((r) => r.toJson()).toList());

List<RecentCall> decodeRecents(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final out = <RecentCall>[];
    for (final item in decoded) {
      final r = RecentCall.fromJson(item);
      if (r != null) out.add(r);
    }
    out.sort((a, b) => b.atMillis.compareTo(a.atMillis));
    return out.take(kMaxRecentCalls).toList();
  } catch (_) {
    return const [];
  }
}
