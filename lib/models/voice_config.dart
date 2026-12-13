/// App version label shown at the bottom of the Settings dialog (`pubspec.yaml`).
const String kAppVersionLabel = 'v1.0.0 (build 1)';

/// Default public STUN servers used by WebRTC peer connections.
const List<String> kDefaultStunUrls = <String>[
  'stun:stun.l.google.com:19302',
  'stun:stun1.l.google.com:19302',
];

/// Optional TURN server configuration (empty by default; supply via
/// `--dart-define=TURN_URL=... --dart-define=TURN_USERNAME=... --dart-define=TURN_CREDENTIAL=...`
/// or leave empty to avoid committing credentials).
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

/// Builds the `iceServers` list for `RTCPeerConnection` configuration.
List<Map<String, dynamic>> buildVoiceIceServers({
  String? turnUrl,
  String? turnUsername,
  String? turnCredential,
}) {
  final List<Map<String, dynamic>> servers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': kDefaultStunUrls},
  ];

  final String resolvedTurnUrl = (turnUrl ?? kOptionalTurnUrl).trim();
  if (resolvedTurnUrl.isNotEmpty) {
    final String resolvedUser = (turnUsername ?? kOptionalTurnUsername).trim();
    final String resolvedCred =
        (turnCredential ?? kOptionalTurnCredential).trim();
    final Map<String, dynamic> turnEntry = <String, dynamic>{
      'urls': resolvedTurnUrl,
      if (resolvedUser.isNotEmpty) 'username': resolvedUser,
      if (resolvedCred.isNotEmpty) 'credential': resolvedCred,
    };
    servers.add(turnEntry);
  }

  return servers;
}
