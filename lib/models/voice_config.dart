import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

/// App version label shown at the bottom of the Settings dialog (`pubspec.yaml`).
const String kAppVersionLabel = 'v1.0.0 (build 1)';

/// Default public STUN servers used by WebRTC peer connections.
const List<String> kDefaultStunUrls = <String>[
  'stun:stun.l.google.com:19302',
  'stun:stun1.l.google.com:19302',
];

/// Optional TURN server configuration (empty by default; supply via
/// `--dart-define=TURN_URL=... --dart-define=TURN_USERNAME=... --dart-define=TURN_CREDENTIAL=...`
/// where `TURN_URL` may be comma-separated, or leave empty to avoid committing credentials).
const String kOptionalTurnUrl = String.fromEnvironment(
  'TURN_URL',
  defaultValue: '',
);
const String kOptionalTurnUsername = String.fromEnvironment(
  'TURN_USERNAME',
  defaultValue: '',
);
const String kOptionalTurnCredential = String.fromEnvironment(
  'TURN_CREDENTIAL',
  defaultValue: '',
);

/// Forces WebRTC ICE transport to use TURN relay only when passed via
/// `--dart-define=FORCE_RELAY=true`.
const bool kForceRelay = bool.fromEnvironment(
  'FORCE_RELAY',
  defaultValue: false,
);

/// Default timeout for fetching remote ICE server config from Firestore.
const Duration kVoiceIceFetchTimeout = Duration(seconds: 3);

/// Builds the `RTCPeerConnection` configuration map.
Map<String, dynamic> buildPeerConnectionConfig(
  List<Map<String, dynamic>> iceServers, {
  bool forceRelay = false,
}) {
  return <String, dynamic>{
    'iceServers': iceServers,
    'sdpSemantics': 'unified-plan',
    if (forceRelay) 'iceTransportPolicy': 'relay',
  };
}

bool _hasStunServer(List<Map<String, dynamic>> servers) {
  for (final server in servers) {
    final dynamic rawUrls = server['urls'];
    if (rawUrls is String) {
      final lower = rawUrls.trim().toLowerCase();
      if (lower.startsWith('stun:') || lower.startsWith('stuns:')) {
        return true;
      }
    } else if (rawUrls is Iterable) {
      for (final item in rawUrls) {
        if (item is String) {
          final lower = item.trim().toLowerCase();
          if (lower.startsWith('stun:') || lower.startsWith('stuns:')) {
            return true;
          }
        }
      }
    }
  }
  return false;
}

List<Map<String, dynamic>> _ensureStunIncluded(
  List<Map<String, dynamic>> servers,
) {
  final result = List<Map<String, dynamic>>.from(servers);
  if (!_hasStunServer(result)) {
    result.add(<String, dynamic>{'urls': List<String>.from(kDefaultStunUrls)});
  }
  return result;
}

/// Validates and sanitizes an untrusted `iceServers` list (e.g., from Firestore).
/// Accepts only maps containing valid `urls` (coercing a single string to a list
/// and dropping non-string items), ignores malformed entries, and never throws.
List<Map<String, dynamic>> sanitizeVoiceIceServers(dynamic rawIceServers) {
  if (rawIceServers is! Iterable) return const <Map<String, dynamic>>[];

  final sanitized = <Map<String, dynamic>>[];
  for (final item in rawIceServers) {
    if (item is! Map) continue;

    final dynamic rawUrls = item['urls'];
    final urls = <String>[];
    if (rawUrls is String) {
      final trimmed = rawUrls.trim();
      if (trimmed.isNotEmpty) {
        urls.add(trimmed);
      }
    } else if (rawUrls is Iterable) {
      for (final entry in rawUrls) {
        if (entry is String) {
          final trimmed = entry.trim();
          if (trimmed.isNotEmpty) {
            urls.add(trimmed);
          }
        }
      }
    }

    if (urls.isEmpty) continue;

    final entry = <String, dynamic>{'urls': urls};
    final dynamic rawUser = item['username'];
    if (rawUser is String && rawUser.trim().isNotEmpty) {
      entry['username'] = rawUser.trim();
    }
    final dynamic rawCred = item['credential'];
    if (rawCred is String && rawCred.trim().isNotEmpty) {
      entry['credential'] = rawCred.trim();
    }
    sanitized.add(entry);
  }
  return sanitized;
}

/// Builds the static/fallback `iceServers` list for `RTCPeerConnection`.
/// Supports comma-separated `turnUrl` values emitted as a single `urls` list entry.
List<Map<String, dynamic>> buildVoiceIceServers({
  String? turnUrl,
  String? turnUsername,
  String? turnCredential,
}) {
  final List<Map<String, dynamic>> servers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': List<String>.from(kDefaultStunUrls)},
  ];

  final List<String> resolvedTurnUrls = (turnUrl ?? kOptionalTurnUrl)
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();

  if (resolvedTurnUrls.isNotEmpty) {
    final String resolvedUser = (turnUsername ?? kOptionalTurnUsername).trim();
    final String resolvedCred =
        (turnCredential ?? kOptionalTurnCredential).trim();
    final Map<String, dynamic> turnEntry = <String, dynamic>{
      'urls': resolvedTurnUrls,
      if (resolvedUser.isNotEmpty) 'username': resolvedUser,
      if (resolvedCred.isNotEmpty) 'credential': resolvedCred,
    };
    servers.add(turnEntry);
  }

  return _ensureStunIncluded(servers);
}

/// Resolves `iceServers` for a voice session with precedence:
/// 1) Firestore `config/voiceIce` (within [timeout]),
/// 2) `--dart-define` TURN configuration,
/// 3) Google public STUN servers only.
/// Ensures Google STUN is present if none was included, never throws, and
/// never logs credentials.
Future<List<Map<String, dynamic>>> fetchVoiceIceServers({
  FirebaseFirestore? firestore,
  Duration timeout = kVoiceIceFetchTimeout,
  String? turnUrl,
  String? turnUsername,
  String? turnCredential,
  Future<Map<String, dynamic>?> Function()? remoteConfigLoader,
}) async {
  try {
    Map<String, dynamic>? remoteData;
    if (remoteConfigLoader != null) {
      remoteData = await remoteConfigLoader().timeout(timeout);
    } else if (firestore != null || Firebase.apps.isNotEmpty) {
      final db = firestore ?? FirebaseFirestore.instance;
      final snap = await db.collection('config').doc('voiceIce').get().timeout(
        timeout,
      );
      remoteData = snap.data();
    }

    if (remoteData != null) {
      final sanitized = sanitizeVoiceIceServers(remoteData['iceServers']);
      if (sanitized.isNotEmpty) {
        return _ensureStunIncluded(sanitized);
      }
    }
  } catch (_) {
    // Fall back silently to static/STUN config without blocking voice join.
  }

  return buildVoiceIceServers(
    turnUrl: turnUrl,
    turnUsername: turnUsername,
    turnCredential: turnCredential,
  );
}
