import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/voice_config.dart';

/// Visual & functional mic state for a player seat or Voice dialog row.
enum SeatVoiceStatus { live, muted, notInVoice }

/// Thrown when microphone capture fails or permission is denied/blocked.
class VoicePermissionException implements Exception {
  final String message;
  final String errorName;
  final String rawMessage;
  final bool permanentlyDenied;

  const VoicePermissionException(
    this.message, {
    this.errorName = '',
    this.rawMessage = '',
    this.permanentlyDenied = false,
  });

  @override
  String toString() => message;
}

/// Presence record stored under `rooms/{roomId}/voicePeers/{uid}`.
class VoicePeerPresence {
  final String uid;
  final String name;
  final bool micOn;

  const VoicePeerPresence({
    required this.uid,
    required this.name,
    required this.micOn,
  });

  factory VoicePeerPresence.fromMap(String uid, Map<String, dynamic> map) {
    return VoicePeerPresence(
      uid: uid,
      name: (map['name'] as String?) ?? 'Player',
      micOn: map['micOn'] == true,
    );
  }
}

/// Ephemeral signaling message stored under `rooms/{roomId}/voiceSignals/{id}`.
class VoiceSignalMessage {
  final String id;
  final String from;
  final String to;
  final String type; // 'offer' | 'answer' | 'candidate'
  final Map<String, dynamic> payload;

  const VoiceSignalMessage({
    required this.id,
    required this.from,
    required this.to,
    required this.type,
    required this.payload,
  });

  factory VoiceSignalMessage.fromMap(String id, Map<String, dynamic> map) {
    final rawPayload = map['payload'];
    final Map<String, dynamic> parsedPayload = rawPayload is Map
        ? rawPayload.map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};
    return VoiceSignalMessage(
      id: id,
      from: (map['from'] as String?) ?? '',
      to: (map['to'] as String?) ?? '',
      type: (map['type'] as String?) ?? '',
      payload: parsedPayload,
    );
  }
}

/// Abstract Firestore/ephemeral signaling layer so tests can swap in a fake.
abstract class VoiceSignalingTransport {
  Stream<List<VoicePeerPresence>> watchPeers(String roomId);
  Future<void> setPeerPresence(
    String roomId,
    String uid, {
    required String name,
    required bool micOn,
  });
  Future<void> updateMicState(String roomId, String uid, bool micOn);
  Future<void> removePeerPresence(String roomId, String uid);
  Stream<List<VoiceSignalMessage>> watchSignals(String roomId, String myUid);
  Future<void> sendSignal(
    String roomId, {
    required String from,
    required String to,
    required String type,
    required Map<String, dynamic> payload,
  });
  Future<void> deleteSignal(String roomId, String signalId);
  Future<void> deleteSignalsFrom(String roomId, String fromUid);
}

class FirestoreVoiceSignaling implements VoiceSignalingTransport {
  final FirebaseFirestore? _firestoreOverride;

  FirestoreVoiceSignaling({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _peersCol(String roomId) =>
      _firestore.collection('rooms').doc(roomId).collection('voicePeers');

  CollectionReference<Map<String, dynamic>> _signalsCol(String roomId) =>
      _firestore.collection('rooms').doc(roomId).collection('voiceSignals');

  @override
  Stream<List<VoicePeerPresence>> watchPeers(String roomId) {
    return _peersCol(roomId).snapshots().map((snap) {
      return snap.docs
          .where((doc) => !doc.id.startsWith('sample_'))
          .map((doc) => VoicePeerPresence.fromMap(doc.id, doc.data()))
          .toList();
    });
  }

  @override
  Future<void> setPeerPresence(
    String roomId,
    String uid, {
    required String name,
    required bool micOn,
  }) {
    return _peersCol(roomId).doc(uid).set(<String, dynamic>{
      'joinedAt': FieldValue.serverTimestamp(),
      'micOn': micOn,
      'name': name,
    });
  }

  @override
  Future<void> updateMicState(String roomId, String uid, bool micOn) {
    return _peersCol(roomId).doc(uid).update(<String, dynamic>{'micOn': micOn});
  }

  @override
  Future<void> removePeerPresence(String roomId, String uid) async {
    try {
      await _peersCol(roomId).doc(uid).delete();
    } catch (_) {}
  }

  @override
  Stream<List<VoiceSignalMessage>> watchSignals(String roomId, String myUid) {
    return _signalsCol(roomId).where('to', isEqualTo: myUid).snapshots().map((
      snap,
    ) {
      return snap.docs
          .map((doc) => VoiceSignalMessage.fromMap(doc.id, doc.data()))
          .toList();
    });
  }

  @override
  Future<void> sendSignal(
    String roomId, {
    required String from,
    required String to,
    required String type,
    required Map<String, dynamic> payload,
  }) {
    return _signalsCol(roomId).add(<String, dynamic>{
      'from': from,
      'to': to,
      'type': type,
      'payload': payload,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteSignal(String roomId, String signalId) async {
    try {
      await _signalsCol(roomId).doc(signalId).delete();
    } catch (_) {}
  }

  @override
  Future<void> deleteSignalsFrom(String roomId, String fromUid) async {
    try {
      final snap = await _signalsCol(
        roomId,
      ).where('from', isEqualTo: fromUid).get();
      if (snap.docs.isEmpty) return;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (_) {}
  }
}

/// Normalized peer media interface wrapped around WebRTC so unit tests can mock it.
abstract class VoicePeerSession {
  void Function(Map<String, dynamic> candidate)? onIceCandidate;
  void Function(String state)? onConnectionState;
  void Function(String state)? onIceConnectionState;
  void Function(bool hasRemoteAudio)? onRemoteAudioState;

  Future<Map<String, dynamic>> createOffer({bool iceRestart = false});
  Future<Map<String, dynamic>> createAnswer();
  Future<void> setLocalDescription(Map<String, dynamic> desc);
  Future<void> setRemoteDescription(Map<String, dynamic> desc);
  Future<void> addCandidate(Map<String, dynamic> candidate);
  Future<void> restartIce();
  Future<void> setRemoteMuted(bool muted);
  Future<double?> sampleLocalAudioLevel();
  Future<double?> sampleRemoteAudioLevel();
  Future<({String localType, String remoteType})?> sampleSelectedCandidatePairTypes() async =>
      null;
  Future<void> dispose();
}

/// Abstract audio/WebRTC factory wrapped around `flutter_webrtc`.
abstract class VoiceMediaBackend {
  Future<void> openLocalMicrophone();
  Future<List<String>> enumerateAudioInputLabels() async => const <String>[];
  Future<void> openAppSettings() async {}
  Future<void> setLocalMicEnabled(bool enabled);
  Future<void> setSpeakerphoneOn(bool enabled);
  Future<VoicePeerSession> createPeerSession(
    String peerUid,
    List<Map<String, dynamic>> iceServers, {
    bool forceRelay = false,
  });
  Future<void> disposeLocalMedia();
}

class _WebRtcPeerSession implements VoicePeerSession {
  final RTCPeerConnection _pc;
  MediaStream? _remoteStream;
  RTCVideoRenderer? _renderer;
  bool _remoteMuted = false;

  _WebRtcPeerSession(this._pc) {
    _pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      onIceCandidate?.call(<String, dynamic>{
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    _pc.onConnectionState = (state) {
      onConnectionState?.call(_normalizePeerState(state.name));
    };
    _pc.onIceConnectionState = (state) {
      onIceConnectionState?.call(_normalizePeerState(state.name));
    };
    _pc.onTrack = (event) {
      if (event.track.kind != 'audio') return;
      if (event.streams.isNotEmpty) {
        unawaited(_attachRemoteStream(event.streams.first));
      }
    };
    _pc.onAddStream = (stream) {
      unawaited(_attachRemoteStream(stream));
    };
  }

  static String _normalizePeerState(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('connected')) return 'connected';
    if (lower.contains('completed')) return 'connected';
    if (lower.contains('failed')) return 'failed';
    if (lower.contains('disconnected')) return 'disconnected';
    if (lower.contains('closed')) return 'closed';
    if (lower.contains('checking') || lower.contains('connecting')) {
      return 'connecting';
    }
    return 'new';
  }

  Future<void> _attachRemoteStream(MediaStream stream) async {
    _remoteStream = stream;
    for (final track in stream.getAudioTracks()) {
      track.enabled = !_remoteMuted;
    }
    try {
      _renderer ??= RTCVideoRenderer();
      await _renderer!.initialize();
      _renderer!.srcObject = stream;
      _renderer!.muted = _remoteMuted;
    } catch (_) {}
    onRemoteAudioState?.call(true);
  }

  @override
  void Function(Map<String, dynamic> candidate)? onIceCandidate;

  @override
  void Function(String state)? onConnectionState;

  @override
  void Function(String state)? onIceConnectionState;

  @override
  void Function(bool hasRemoteAudio)? onRemoteAudioState;

  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    final offer = await _pc.createOffer(<String, dynamic>{
      'offerToReceiveAudio': true,
      if (iceRestart) 'iceRestart': true,
    });
    return <String, dynamic>{'sdp': offer.sdp, 'type': offer.type};
  }

  @override
  Future<Map<String, dynamic>> createAnswer() async {
    final answer = await _pc.createAnswer();
    return <String, dynamic>{'sdp': answer.sdp, 'type': answer.type};
  }

  @override
  Future<void> setLocalDescription(Map<String, dynamic> desc) {
    return _pc.setLocalDescription(
      RTCSessionDescription(
        desc['sdp']?.toString() ?? '',
        desc['type']?.toString() ?? 'offer',
      ),
    );
  }

  @override
  Future<void> setRemoteDescription(Map<String, dynamic> desc) {
    return _pc.setRemoteDescription(
      RTCSessionDescription(
        desc['sdp']?.toString() ?? '',
        desc['type']?.toString() ?? 'offer',
      ),
    );
  }

  @override
  Future<void> addCandidate(Map<String, dynamic> candidate) {
    return _pc.addCandidate(
      RTCIceCandidate(
        candidate['candidate']?.toString(),
        candidate['sdpMid']?.toString(),
        (candidate['sdpMLineIndex'] as num?)?.toInt(),
      ),
    );
  }

  @override
  Future<void> restartIce() => _pc.restartIce();

  @override
  Future<void> setRemoteMuted(bool muted) async {
    _remoteMuted = muted;
    final stream = _remoteStream;
    if (stream != null) {
      for (final track in stream.getAudioTracks()) {
        track.enabled = !muted;
      }
    }
    if (_renderer != null) {
      _renderer!.muted = muted;
    }
  }

  @override
  Future<double?> sampleLocalAudioLevel() async {
    return _extractAudioLevel(<String>{'media-source', 'track'}, localOnly: true);
  }

  @override
  Future<double?> sampleRemoteAudioLevel() async {
    return _extractAudioLevel(<String>{'inbound-rtp', 'remote-inbound-rtp', 'track'});
  }

  Future<double?> _extractAudioLevel(
    Set<String> types, {
    bool localOnly = false,
  }) async {
    try {
      final reports = await _pc.getStats();
      double maxLevel = 0.0;
      bool found = false;
      for (final report in reports) {
        if (!types.contains(report.type)) continue;
        final values = report.values;
        if (localOnly && report.type == 'track') {
          if (values['remoteSource'] == true) continue;
        }
        final dynamic raw =
            values['audioLevel'] ??
            values['audioInputLevel'] ??
            values['audioOutputLevel'];
        if (raw is num) {
          found = true;
          double level = raw.toDouble();
          // Android/older WebRTC ssrc reports may report 0..32767.
          if (level > 1.0) {
            level = (level / 32767.0).clamp(0.0, 1.0);
          }
          if (level > maxLevel) maxLevel = level;
        }
      }
      return found ? maxLevel : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<({String localType, String remoteType})?>
      sampleSelectedCandidatePairTypes() async {
    try {
      final reports = await _pc.getStats();
      final Map<String, Map<dynamic, dynamic>> localCandidates =
          <String, Map<dynamic, dynamic>>{};
      final Map<String, Map<dynamic, dynamic>> remoteCandidates =
          <String, Map<dynamic, dynamic>>{};
      final List<StatsReport> candidatePairs = <StatsReport>[];
      String? transportSelectedPairId;

      for (final report in reports) {
        final type = report.type;
        final values = report.values;
        if (type == 'local-candidate') {
          localCandidates[report.id] = values;
        } else if (type == 'remote-candidate') {
          remoteCandidates[report.id] = values;
        } else if (type == 'candidate-pair') {
          candidatePairs.add(report);
        } else if (type == 'transport') {
          final selectedId = values['selectedCandidatePairId']?.toString();
          if (selectedId != null && selectedId.isNotEmpty) {
            transportSelectedPairId = selectedId;
          }
        } else if (type == 'googCandidatePair' &&
            (values['googActiveConnection'] == true ||
                values['googActiveConnection'] == 'true')) {
          return (
            localType: _sanitizeCandidateType(
              values['googLocalCandidateType']?.toString(),
            ),
            remoteType: _sanitizeCandidateType(
              values['googRemoteCandidateType']?.toString(),
            ),
          );
        }
      }

      StatsReport? selectedPair;
      if (transportSelectedPairId != null) {
        for (final pair in candidatePairs) {
          if (pair.id == transportSelectedPairId) {
            selectedPair = pair;
            break;
          }
        }
      }
      selectedPair ??= candidatePairs.cast<StatsReport?>().firstWhere(
        (pair) =>
            pair != null &&
            (pair.values['selected'] == true ||
                pair.values['selected'] == 'true'),
        orElse: () => null,
      );
      selectedPair ??= candidatePairs.cast<StatsReport?>().firstWhere(
        (pair) =>
            pair != null &&
            (pair.values['nominated'] == true ||
                pair.values['nominated'] == 'true') &&
            pair.values['state']?.toString() == 'succeeded',
        orElse: () => null,
      );
      selectedPair ??= candidatePairs.cast<StatsReport?>().firstWhere(
        (pair) => pair != null && pair.values['state']?.toString() == 'succeeded',
        orElse: () => null,
      );
      if (selectedPair == null) return null;

      final localId = selectedPair.values['localCandidateId']?.toString();
      final remoteId = selectedPair.values['remoteCandidateId']?.toString();
      final localRawType = localId == null
          ? null
          : localCandidates[localId]?['candidateType']?.toString();
      final remoteRawType = remoteId == null
          ? null
          : remoteCandidates[remoteId]?['candidateType']?.toString();
      return (
        localType: _sanitizeCandidateType(localRawType),
        remoteType: _sanitizeCandidateType(remoteRawType),
      );
    } catch (_) {
      return null;
    }
  }

  static String _sanitizeCandidateType(String? raw) {
    final lower = raw?.trim().toLowerCase();
    switch (lower) {
      case 'host':
      case 'srflx':
      case 'prflx':
      case 'relay':
        return lower!;
      default:
        return 'unknown';
    }
  }

  @override
  Future<void> dispose() async {
    _pc.onIceCandidate = null;
    _pc.onConnectionState = null;
    _pc.onIceConnectionState = null;
    _pc.onTrack = null;
    _pc.onAddStream = null;
    try {
      _renderer?.srcObject = null;
      await _renderer?.dispose();
    } catch (_) {}
    _renderer = null;
    try {
      await _pc.close();
      await _pc.dispose();
    } catch (_) {}
  }
}

typedef GetUserMediaFn =
    Future<MediaStream> Function(Map<String, dynamic> constraints);
typedef EnumerateAudioInputsFn = Future<List<String>> Function();
typedef AndroidMicPermissionFn = Future<String> Function();
typedef OpenAppSettingsFn = Future<void> Function();

class WebRtcVoiceMediaBackend implements VoiceMediaBackend {
  static const MethodChannel _androidPermChannel = MethodChannel(
    'raja_rani/mic_permission',
  );

  final GetUserMediaFn? _getUserMediaOverride;
  final EnumerateAudioInputsFn? _enumerateInputsOverride;
  final AndroidMicPermissionFn? _androidPermissionOverride;
  final OpenAppSettingsFn? _openSettingsOverride;
  final bool _isWeb;
  final bool _isAndroid;

  MediaStream? _localStream;

  WebRtcVoiceMediaBackend({
    GetUserMediaFn? getUserMediaOverride,
    EnumerateAudioInputsFn? enumerateInputsOverride,
    AndroidMicPermissionFn? androidPermissionOverride,
    OpenAppSettingsFn? openSettingsOverride,
    bool? isWebOverride,
    bool? isAndroidOverride,
  }) : this._internal(
         getUserMediaOverride: getUserMediaOverride,
         enumerateInputsOverride: enumerateInputsOverride,
         androidPermissionOverride: androidPermissionOverride,
         openSettingsOverride: openSettingsOverride,
         isWeb: isWebOverride ?? kIsWeb,
         isAndroid:
             isAndroidOverride ??
             (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       );

  WebRtcVoiceMediaBackend._internal({
    this._getUserMediaOverride,
    this._enumerateInputsOverride,
    this._androidPermissionOverride,
    this._openSettingsOverride,
    required this._isWeb,
    required this._isAndroid,
  });

  static String _extractErrorName(String raw, Object error) {
    final cleaned = raw
        .replaceFirst(RegExp(r'^Unable to getUserMedia:\s*'), '')
        .trim();
    final match = RegExp(r'([A-Za-z]+Error)').firstMatch(cleaned);
    if (match != null) return match.group(1)!;
    final colonIdx = cleaned.indexOf(':');
    if (colonIdx > 0 && colonIdx < 40) {
      return cleaned.substring(0, colonIdx).trim();
    }
    return error.runtimeType.toString();
  }

  /// Classifies a `getUserMedia` error into an actionable, platform-safe
  /// [VoicePermissionException] while preserving the raw error name & text.
  static VoicePermissionException classifyGetUserMediaError(
    Object error, {
    bool isWeb = kIsWeb,
  }) {
    if (error is VoicePermissionException) return error;
    final String raw = error.toString();
    final String lower = raw.toLowerCase();
    final String errorName = _extractErrorName(raw, error);
    final String cleanRaw = raw
        .replaceFirst(RegExp(r'^Unable to getUserMedia:\s*'), '')
        .trim();

    if (lower.contains('notallowederror') ||
        lower.contains('permissiondeniederror') ||
        lower.contains('permission denied') ||
        lower.contains('permission dismissed')) {
      return VoicePermissionException(
        'Microphone blocked. Click the lock icon in the address bar, allow it, then reload.',
        errorName: errorName.isNotEmpty ? errorName : 'NotAllowedError',
        rawMessage: raw,
      );
    }
    if (lower.contains('notfounderror') ||
        lower.contains('devicesnotfounderror') ||
        lower.contains('requested device not found')) {
      return VoicePermissionException(
        'No microphone found.',
        errorName: errorName.isNotEmpty ? errorName : 'NotFoundError',
        rawMessage: raw,
      );
    }
    if (lower.contains('notreadableerror') ||
        lower.contains('trackstarterror') ||
        lower.contains('could not start audio source')) {
      return VoicePermissionException(
        'Microphone is in use by another app.',
        errorName: errorName.isNotEmpty ? errorName : 'NotReadableError',
        rawMessage: raw,
      );
    }
    return VoicePermissionException(
      cleanRaw.isEmpty ? raw : cleanRaw,
      errorName: errorName.isNotEmpty ? errorName : error.runtimeType.toString(),
      rawMessage: raw,
      permanentlyDenied: false,
    );
  }

  Future<String> _requestAndroidMic() async {
    if (_androidPermissionOverride != null) {
      return _androidPermissionOverride();
    }
    try {
      final result = await _androidPermChannel.invokeMethod<String>(
        'requestMicPermission',
      );
      return result ?? 'denied';
    } on MissingPluginException {
      return 'granted';
    } catch (_) {
      return 'denied';
    }
  }

  @override
  Future<void> openAppSettings() async {
    if (_openSettingsOverride != null) {
      await _openSettingsOverride();
      return;
    }
    if (_isWeb) return;
    try {
      await _androidPermChannel.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }

  @override
  Future<List<String>> enumerateAudioInputLabels() async {
    if (_enumerateInputsOverride != null) {
      return _enumerateInputsOverride();
    }
    try {
      final devices = await navigator.mediaDevices
          .enumerateDevices()
          .timeout(const Duration(seconds: 2));
      final inputs = <String>[];
      int unnamed = 1;
      for (final d in devices) {
        if (d.kind == 'audioinput') {
          final label = d.label.trim();
          inputs.add(label.isNotEmpty ? label : 'Mic ${unnamed++}');
        }
      }
      return inputs;
    } catch (_) {
      return const <String>[];
    }
  }

  Future<MediaStream> _callGetUserMedia(Map<String, dynamic> constraints) {
    if (_getUserMediaOverride != null) {
      return _getUserMediaOverride(constraints);
    }
    return navigator.mediaDevices.getUserMedia(constraints);
  }

  @override
  Future<void> openLocalMicrophone() async {
    if (_localStream != null) return;

    if (!_isWeb && _isAndroid) {
      String status = await _requestAndroidMic();
      if (status == 'denied') {
        status = await _requestAndroidMic();
      }
      if (status == 'permanentlyDenied') {
        throw const VoicePermissionException(
          'Microphone permission needed. Enable it in system settings.',
          errorName: 'PermissionPermanentlyDenied',
          rawMessage: 'Android RECORD_AUDIO permanentlyDenied',
          permanentlyDenied: true,
        );
      }
      if (status != 'granted') {
        throw const VoicePermissionException(
          'Microphone permission denied. Tap mic to allow.',
          errorName: 'PermissionDenied',
          rawMessage: 'Android RECORD_AUDIO denied',
        );
      }
    }

    try {
      final Map<String, dynamic> constraints = _isWeb
          ? <String, dynamic>{'audio': true, 'video': false}
          : <String, dynamic>{
              'audio': <String, dynamic>{
                'echoCancellation': true,
                'noiseSuppression': true,
                'autoGainControl': true,
              },
              'video': false,
            };
      _localStream = await _callGetUserMedia(constraints);
      // Always start muted until user explicitly taps to speak.
      await setLocalMicEnabled(false);
    } catch (e) {
      throw classifyGetUserMediaError(e, isWeb: _isWeb);
    }
  }

  @override
  Future<void> setLocalMicEnabled(bool enabled) async {
    final stream = _localStream;
    if (stream == null) return;
    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
      if (!_isWeb && _getUserMediaOverride == null) {
        try {
          await Helper.setMicrophoneMute(!enabled, track);
        } catch (_) {}
      }
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    if (_isWeb || _getUserMediaOverride != null) return;
    try {
      await Helper.setSpeakerphoneOn(enabled);
    } catch (_) {}
  }

  @override
  Future<VoicePeerSession> createPeerSession(
    String peerUid,
    List<Map<String, dynamic>> iceServers, {
    bool forceRelay = false,
  }) async {
    final pc = await createPeerConnection(
      buildPeerConnectionConfig(iceServers, forceRelay: forceRelay),
    );
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getAudioTracks()) {
        await pc.addTrack(track, stream);
      }
    }
    return _WebRtcPeerSession(pc);
  }

  @override
  Future<void> disposeLocalMedia() async {
    final stream = _localStream;
    _localStream = null;
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }
}

/// Full-mesh in-room audio service using WebRTC and ephemeral Firestore signals.
class VoiceService extends ChangeNotifier with WidgetsBindingObserver {
  static final VoiceService instance = VoiceService();

  static const double kSpeakingThreshold = 0.035;
  static const Duration kStatsPollInterval = Duration(milliseconds: 400);
  static const Duration kSpeakingHangover = Duration(milliseconds: 900);
  static const Duration kBackgroundLeaveDelay = Duration(seconds: 60);
  static const Duration kPeerReconnectDelay = Duration(seconds: 3);
  static const int kMaxReconnectAttempts = 3;

  final VoiceSignalingTransport? _signalingOverride;
  final VoiceMediaBackend? _mediaOverride;
  final FirebaseAuth? _authOverride;
  final String? Function()? _uidResolver;
  final Future<List<Map<String, dynamic>>> Function()? _iceServersResolver;
  final bool _forceRelay;
  final Duration _statsInterval;
  final Duration _reconnectDelay;
  final Duration _backgroundDelay;

  VoiceSignalingTransport? _lazySignaling;
  VoiceMediaBackend? _lazyMedia;

  VoiceSignalingTransport get _signaling =>
      _signalingOverride ?? (_lazySignaling ??= FirestoreVoiceSignaling());

  VoiceMediaBackend get _media =>
      _mediaOverride ?? (_lazyMedia ??= WebRtcVoiceMediaBackend());

  VoiceService({
    VoiceSignalingTransport? signaling,
    VoiceMediaBackend? media,
    FirebaseAuth? auth,
    this._uidResolver,
    this._iceServersResolver,
    bool? forceRelay,
    Duration? statsInterval,
    Duration? reconnectDelay,
    Duration? backgroundDelay,
    bool observeLifecycle = true,
  }) : _signalingOverride = signaling,
       _mediaOverride = media,
       _authOverride = auth,
       _forceRelay = forceRelay ?? kForceRelay,
       _statsInterval = statsInterval ?? kStatsPollInterval,
       _reconnectDelay = reconnectDelay ?? kPeerReconnectDelay,
       _backgroundDelay = backgroundDelay ?? kBackgroundLeaveDelay {
    if (observeLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
      } catch (_) {}
    }
  }

  String? _activeRoomId;
  String? _joinedUid;
  String _joinedName = 'Player';
  bool _isJoined = false;
  bool _isJoining = false;
  bool _micEnabled = false;
  bool _speakerEnabled = true;
  String? _lastErrorName;
  String? _lastErrorMessage;
  List<String> _audioInputDevices = const <String>[];
  bool _devicesChecked = false;

  final Map<String, VoicePeerPresence> _peers = <String, VoicePeerPresence>{};
  final Map<String, VoicePeerPresence> _observedPeers =
      <String, VoicePeerPresence>{};
  final Map<String, VoicePeerSession> _sessions = <String, VoicePeerSession>{};
  final Map<String, String> _peerStates = <String, String>{};
  final Map<String, bool> _mutedPeers = <String, bool>{};
  final Map<String, bool> _isSpeaking = <String, bool>{};
  final Map<String, DateTime> _lastSpokeAt = <String, DateTime>{};
  final Map<String, bool> _remoteDescReady = <String, bool>{};
  final Map<String, List<Map<String, dynamic>>> _pendingCandidates =
      <String, List<Map<String, dynamic>>>{};
  final Set<String> _iceRestartedPeers = <String>{};
  final Map<String, int> _reconnectAttempts = <String, int>{};
  final Map<String, Timer> _reconnectTimers = <String, Timer>{};
  final Set<String> _processedSignalIds = <String>{};
  final Set<String> _loggedCandidatePeers = <String>{};
  List<Map<String, dynamic>> _sessionIceServers = const <Map<String, dynamic>>[];

  String? _observedRoomId;
  StreamSubscription<List<VoicePeerPresence>>? _observePeersSub;
  StreamSubscription<List<VoicePeerPresence>>? _peersSub;
  StreamSubscription<List<VoiceSignalMessage>>? _signalsSub;
  Timer? _statsTimer;
  Timer? _backgroundTimer;

  bool get isJoined => _isJoined;
  bool get isJoining => _isJoining;
  String? get activeRoomId => _activeRoomId;
  String? get myUid => _joinedUid ?? _resolveCurrentUid();
  bool get micEnabled => _micEnabled;
  bool get speakerEnabled => _speakerEnabled;
  String? get lastErrorName => _lastErrorName;
  String? get lastErrorMessage => _lastErrorMessage;
  List<String> get audioInputDevices =>
      List<String>.unmodifiable(_audioInputDevices);

  Future<void> openMicrophoneSettings() => _media.openAppSettings();

  Map<String, VoicePeerPresence> get peers =>
      Map<String, VoicePeerPresence>.unmodifiable(_peers);
  Map<String, bool> get isSpeaking =>
      Map<String, bool>.unmodifiable(_isSpeaking);
  Map<String, String> get peerStates =>
      Map<String, String>.unmodifiable(_peerStates);

  bool isPeerMuted(String uid) => _mutedPeers[uid] == true;

  bool isPeerInVoice(String uid) {
    if (uid.startsWith('sample_')) return false;
    if (_isJoined && uid == _joinedUid) return true;
    return _peers.containsKey(uid) || _observedPeers.containsKey(uid);
  }

  bool isPeerMicOn(String uid) {
    return seatVoiceStatus(uid) == SeatVoiceStatus.live;
  }

  /// Resolves the 3-state mic indicator ([SeatVoiceStatus]) for [uid].
  SeatVoiceStatus seatVoiceStatus(String uid, {String? selfUidOverride}) {
    if (uid.startsWith('sample_')) return SeatVoiceStatus.notInVoice;
    final String? effectiveSelf = selfUidOverride ?? _joinedUid ?? _resolveCurrentUid();
    if (_isJoined && effectiveSelf != null && uid == effectiveSelf) {
      return _micEnabled ? SeatVoiceStatus.live : SeatVoiceStatus.muted;
    }
    final peer = _peers[uid] ?? _observedPeers[uid];
    if (peer == null) return SeatVoiceStatus.notInVoice;
    if (isPeerMuted(uid) || !peer.micOn) return SeatVoiceStatus.muted;
    return SeatVoiceStatus.live;
  }

  /// Human-readable status word shown in the Voice participants dialog.
  String seatVoiceStatusWord(String uid, {String? selfUidOverride}) {
    final status = seatVoiceStatus(uid, selfUidOverride: selfUidOverride);
    if (status == SeatVoiceStatus.notInVoice) return 'not in voice';
    if (isSpeaking[uid] == true && status == SeatVoiceStatus.live) {
      return 'speaking';
    }
    if (status == SeatVoiceStatus.muted) return 'muted';
    return 'connected';
  }

  @visibleForTesting
  void debugSetSpeakingForTest(String uid, bool speaking) {
    _isSpeaking[uid] = speaking;
    notifyListeners();
  }

  /// Number of room players currently in voice (0..6), visible to all players.
  int activeVoiceCount([Iterable<String>? roomPlayerUids]) {
    final active = <String>{
      for (final uid in _observedPeers.keys)
        if (!uid.startsWith('sample_')) uid,
      for (final uid in _peers.keys)
        if (!uid.startsWith('sample_')) uid,
      if (_isJoined && _joinedUid != null && !_joinedUid!.startsWith('sample_'))
        _joinedUid!,
    };
    if (roomPlayerUids != null) {
      final valid = roomPlayerUids.toSet();
      if (valid.isNotEmpty) {
        return active.intersection(valid).length.clamp(0, 6);
      }
    }
    return active.length.clamp(0, 6);
  }

  /// Passively observes `rooms/{roomId}/voicePeers` so seats and the
  /// `"Voice N/6"` chip show live states even before the local user joins.
  void observeRoom(String roomId) {
    if (roomId.isEmpty) return;
    if (_observedRoomId == roomId && _observePeersSub != null) return;
    if (_signalingOverride == null && Firebase.apps.isEmpty) return;

    _observedRoomId = roomId;
    unawaited(_observePeersSub?.cancel());
    _observePeersSub = null;
    try {
      _observePeersSub = _signaling.watchPeers(roomId).listen((peersList) {
        _observedPeers
          ..clear()
          ..addEntries(
            peersList
                .where((p) => !p.uid.startsWith('sample_'))
                .map((p) => MapEntry(p.uid, p)),
          );
        notifyListeners();
      });
    } catch (_) {}
  }

  Future<void> stopObservingRoom(String roomId) async {
    if (_observedRoomId != roomId) return;
    _observedRoomId = null;
    await _observePeersSub?.cancel();
    _observePeersSub = null;
    _observedPeers.clear();
  }

  /// Non-sensitive connection & device state summary for Developer Mode debug chip.
  String get peerDebugSummary {
    final String base;
    if (!_isJoined) {
      base = 'voice: off';
    } else if (_peerStates.isEmpty) {
      base = 'voice: joined (${_micEnabled ? 'mic on' : 'muted'}, 0 peers)';
    } else {
      final items = _peers.entries.map((entry) {
        final state = _peerStates[entry.key] ?? 'new';
        return '${entry.value.name}:$state';
      }).toList();
      base = 'voice: ${items.join(' · ')}';
    }

    final parts = <String>[base];
    if (_devicesChecked || _audioInputDevices.isNotEmpty) {
      final names = _audioInputDevices.take(2).join(', ');
      parts.add(
        _audioInputDevices.isEmpty
            ? 'mics:0'
            : 'mics(${_audioInputDevices.length}): $names',
      );
    }
    if (_lastErrorMessage != null && _lastErrorMessage!.isNotEmpty) {
      final prefix = (_lastErrorName != null && _lastErrorName!.isNotEmpty)
          ? '$_lastErrorName: '
          : '';
      parts.add('err: $prefix$_lastErrorMessage');
    }
    return parts.join(' | ');
  }

  String? _resolveCurrentUid() {
    if (_uidResolver != null) return _uidResolver();
    try {
      return (_authOverride ?? FirebaseAuth.instance).currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  String _resolveCurrentName(String? overrideName) {
    if (overrideName != null && overrideName.trim().isNotEmpty) {
      return overrideName.trim();
    }
    try {
      final name = (_authOverride ?? FirebaseAuth.instance)
          .currentUser
          ?.displayName
          ?.trim();
      if (name != null && name.isNotEmpty) return name;
    } catch (_) {}
    return 'Player';
  }

  Future<void> joinVoice(String roomId, {String? playerName}) async {
    final String? uid = _resolveCurrentUid();
    if (uid == null || uid.isEmpty || uid.startsWith('sample_')) {
      return;
    }
    if (_isJoined && _activeRoomId == roomId && _joinedUid == uid) {
      return;
    }
    if (_isJoining) return;

    if (_isJoined) {
      await leaveVoice();
    }

    _isJoining = true;
    _lastErrorName = null;
    _lastErrorMessage = null;
    notifyListeners();

    try {
      await _media.openLocalMicrophone();
      await _refreshAudioInputs();
      _micEnabled = false;
      _speakerEnabled = true;
      await _media.setLocalMicEnabled(false);
      await _media.setSpeakerphoneOn(true);

      _sessionIceServers = await _resolveSessionIceServers();

      _activeRoomId = roomId;
      _joinedUid = uid;
      _joinedName = _resolveCurrentName(playerName);
      _isJoined = true;

      await _signaling.setPeerPresence(
        roomId,
        uid,
        name: _joinedName,
        micOn: false,
      );

      _peersSub = _signaling
          .watchPeers(roomId)
          .listen((peersList) => unawaited(_handlePeersUpdated(peersList)));
      _signalsSub = _signaling
          .watchSignals(roomId, uid)
          .listen((signals) => unawaited(_handleSignals(signals)));

      _statsTimer?.cancel();
      _statsTimer = Timer.periodic(_statsInterval, (_) {
        unawaited(_pollAudioLevels());
      });
    } catch (e) {
      await _refreshAudioInputs();
      if (e is VoicePermissionException) {
        _lastErrorName = e.errorName.isNotEmpty
            ? e.errorName
            : 'VoicePermissionException';
        _lastErrorMessage = e.rawMessage.isNotEmpty ? e.rawMessage : e.message;
      } else {
        _lastErrorName = e.runtimeType.toString();
        _lastErrorMessage = e.toString();
      }
      await _cleanupLocalOnly();
      rethrow;
    } finally {
      _isJoining = false;
      notifyListeners();
    }
  }

  Future<void> _refreshAudioInputs() async {
    try {
      _audioInputDevices = await _media.enumerateAudioInputLabels();
      _devicesChecked = true;
    } catch (_) {
      _devicesChecked = true;
    }
  }

  Future<void> setMicEnabled(bool enabled) async {
    if (!_isJoined || _activeRoomId == null || _joinedUid == null) return;
    _micEnabled = enabled;
    if (!enabled) {
      _isSpeaking[_joinedUid!] = false;
    }
    await _media.setLocalMicEnabled(enabled);
    await _signaling.updateMicState(_activeRoomId!, _joinedUid!, enabled);
    notifyListeners();
  }

  Future<void> setSpeakerEnabled(bool enabled) async {
    _speakerEnabled = enabled;
    await _media.setSpeakerphoneOn(enabled);
    for (final entry in _sessions.entries) {
      final bool muted = !enabled || isPeerMuted(entry.key);
      await entry.value.setRemoteMuted(muted);
    }
    notifyListeners();
  }

  Future<void> setPeerMuted(String peerUid, bool muted) async {
    _mutedPeers[peerUid] = muted;
    final session = _sessions[peerUid];
    if (session != null) {
      await session.setRemoteMuted(!_speakerEnabled || muted);
    }
    if (muted) {
      _isSpeaking[peerUid] = false;
    }
    notifyListeners();
  }

  Future<void> togglePeerMuted(String peerUid) {
    return setPeerMuted(peerUid, !isPeerMuted(peerUid));
  }

  Future<void> _handlePeersUpdated(List<VoicePeerPresence> peersList) async {
    if (!_isJoined || _activeRoomId == null || _joinedUid == null) return;

    _observedPeers
      ..clear()
      ..addEntries(
        peersList
            .where((p) => !p.uid.startsWith('sample_'))
            .map((p) => MapEntry(p.uid, p)),
      );

    final nextPeers = <String, VoicePeerPresence>{};
    for (final peer in peersList) {
      if (peer.uid.startsWith('sample_')) continue;
      if (peer.uid == _joinedUid) continue;
      nextPeers[peer.uid] = peer;
    }

    // Remove peers that left voice.
    final removedUids = _peers.keys
        .where((id) => !nextPeers.containsKey(id))
        .toList();
    for (final uid in removedUids) {
      _peers.remove(uid);
      await _dropPeerSession(uid);
    }

    // Add or update active peers.
    for (final entry in nextPeers.entries) {
      final bool isNew = !_peers.containsKey(entry.key);
      _peers[entry.key] = entry.value;
      if (!entry.value.micOn) {
        _isSpeaking[entry.key] = false;
      }
      if (isNew) {
        await _connectToPeer(entry.key);
      }
    }
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> _resolveSessionIceServers() async {
    try {
      final resolved = await (_iceServersResolver != null
          ? _iceServersResolver()
          : fetchVoiceIceServers());
      if (resolved.isNotEmpty) return resolved;
    } catch (_) {}
    return buildVoiceIceServers();
  }

  Future<void> _connectToPeer(String peerUid) async {
    final String? roomId = _activeRoomId;
    final String? myId = _joinedUid;
    if (!_isJoined || roomId == null || myId == null) return;
    if (peerUid.startsWith('sample_') || peerUid == myId) return;

    await _dropPeerSession(peerUid, keepReconnectCount: true);

    final iceServers = _sessionIceServers.isNotEmpty
        ? _sessionIceServers
        : buildVoiceIceServers();
    final session = await _media.createPeerSession(
      peerUid,
      iceServers,
      forceRelay: _forceRelay,
    );
    _sessions[peerUid] = session;
    _peerStates[peerUid] = 'connecting';
    _remoteDescReady[peerUid] = false;
    _pendingCandidates[peerUid] = <Map<String, dynamic>>[];

    await session.setRemoteMuted(!_speakerEnabled || isPeerMuted(peerUid));

    session.onIceCandidate = (candidate) {
      if (!_isJoined || _activeRoomId != roomId) return;
      unawaited(
        _signaling.sendSignal(
          roomId,
          from: myId,
          to: peerUid,
          type: 'candidate',
          payload: candidate,
        ),
      );
    };

    session.onConnectionState = (state) => _handlePeerState(peerUid, state);
    session.onIceConnectionState = (state) => _handlePeerState(peerUid, state);

    // Lexicographically smaller UID initiates the WebRTC offer.
    if (myId.compareTo(peerUid) < 0) {
      await _sendOffer(roomId, myId, peerUid, session);
    }
  }

  Future<void> _sendOffer(
    String roomId,
    String myId,
    String peerUid,
    VoicePeerSession session, {
    bool iceRestart = false,
  }) async {
    try {
      final offer = await session.createOffer(iceRestart: iceRestart);
      await session.setLocalDescription(offer);
      await _signaling.sendSignal(
        roomId,
        from: myId,
        to: peerUid,
        type: 'offer',
        payload: offer,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('VoiceService offer failed: $e');
      }
    }
  }

  void _handlePeerState(String peerUid, String state) {
    if (!_isJoined || !_peers.containsKey(peerUid)) return;
    _peerStates[peerUid] = state;

    if (state == 'connected') {
      _iceRestartedPeers.remove(peerUid);
      _reconnectAttempts.remove(peerUid);
      _reconnectTimers.remove(peerUid)?.cancel();
      if (kDebugMode) {
        unawaited(_logSelectedCandidatePair(peerUid));
      }
    } else if (state == 'failed' || state == 'disconnected') {
      unawaited(_attemptReconnect(peerUid));
    }
    notifyListeners();
  }

  Future<void> _logSelectedCandidatePair(String peerUid) async {
    if (!kDebugMode || !_loggedCandidatePeers.add(peerUid)) return;
    final session = _sessions[peerUid];
    if (session == null) return;
    try {
      final types = await session.sampleSelectedCandidatePairTypes();
      if (types == null) return;
      debugPrint(
        'Voice ICE connected ($peerUid): '
        'local=${types.localType}, remote=${types.remoteType}',
      );
    } catch (_) {}
  }

  Future<void> _attemptReconnect(String peerUid) async {
    if (!_isJoined || !_peers.containsKey(peerUid)) return;
    final roomId = _activeRoomId;
    final myId = _joinedUid;
    final session = _sessions[peerUid];
    if (roomId == null || myId == null || session == null) return;

    // First failure triggers one ICE restart in place.
    if (!_iceRestartedPeers.contains(peerUid)) {
      _iceRestartedPeers.add(peerUid);
      try {
        await session.restartIce();
        if (myId.compareTo(peerUid) < 0) {
          await _sendOffer(roomId, myId, peerUid, session, iceRestart: true);
        }
      } catch (_) {}
      return;
    }

    // Subsequent failures drop and recreate after 3s, up to 3 attempts.
    if (_reconnectTimers.containsKey(peerUid)) return;
    final int attempts = _reconnectAttempts[peerUid] ?? 0;
    if (attempts >= kMaxReconnectAttempts) return;

    _reconnectAttempts[peerUid] = attempts + 1;
    _reconnectTimers[peerUid] = Timer(_reconnectDelay, () {
      _reconnectTimers.remove(peerUid);
      if (_isJoined && _peers.containsKey(peerUid)) {
        _iceRestartedPeers.remove(peerUid);
        unawaited(_connectToPeer(peerUid));
      }
    });
  }

  Future<void> _handleSignals(List<VoiceSignalMessage> signals) async {
    final String? roomId = _activeRoomId;
    final String? myId = _joinedUid;
    if (!_isJoined || roomId == null || myId == null) return;

    for (final signal in signals) {
      if (!_processedSignalIds.add(signal.id)) continue;
      try {
        await _processSingleSignal(roomId, myId, signal);
      } finally {
        await _signaling.deleteSignal(roomId, signal.id);
      }
    }
  }

  Future<void> _processSingleSignal(
    String roomId,
    String myId,
    VoiceSignalMessage signal,
  ) async {
    final String fromUid = signal.from;
    if (fromUid.isEmpty || fromUid == myId || fromUid.startsWith('sample_')) {
      return;
    }

    if (!_sessions.containsKey(fromUid) && _peers.containsKey(fromUid)) {
      await _connectToPeer(fromUid);
    }

    final session = _sessions[fromUid];
    if (session == null) {
      if (signal.type == 'candidate') {
        _pendingCandidates
            .putIfAbsent(fromUid, () => <Map<String, dynamic>>[])
            .add(signal.payload);
      }
      return;
    }

    if (signal.type == 'offer') {
      await session.setRemoteDescription(signal.payload);
      _remoteDescReady[fromUid] = true;
      await _flushPendingCandidates(fromUid, session);
      final answer = await session.createAnswer();
      await session.setLocalDescription(answer);
      await _signaling.sendSignal(
        roomId,
        from: myId,
        to: fromUid,
        type: 'answer',
        payload: answer,
      );
    } else if (signal.type == 'answer') {
      await session.setRemoteDescription(signal.payload);
      _remoteDescReady[fromUid] = true;
      await _flushPendingCandidates(fromUid, session);
    } else if (signal.type == 'candidate') {
      if (_remoteDescReady[fromUid] == true) {
        await session.addCandidate(signal.payload);
      } else {
        _pendingCandidates
            .putIfAbsent(fromUid, () => <Map<String, dynamic>>[])
            .add(signal.payload);
      }
    }
  }

  Future<void> _flushPendingCandidates(
    String peerUid,
    VoicePeerSession session,
  ) async {
    final queued = _pendingCandidates.remove(peerUid);
    if (queued == null || queued.isEmpty) return;
    for (final candidate in queued) {
      await session.addCandidate(candidate);
    }
  }

  Future<void> _pollAudioLevels() async {
    if (!_isJoined || _joinedUid == null) return;
    final now = DateTime.now();
    bool changed = false;

    // Sample local speaking level from any active peer connection when mic is unmuted.
    final myId = _joinedUid!;
    if (!_micEnabled) {
      if (_isSpeaking[myId] == true) {
        _isSpeaking[myId] = false;
        changed = true;
      }
    } else if (_sessions.isNotEmpty) {
      final level = await _sessions.values.first.sampleLocalAudioLevel();
      if (_updateSpeakingFlag(myId, level, now)) {
        changed = true;
      }
    }

    // Sample remote speaking levels per peer.
    for (final entry in _sessions.entries) {
      final peerUid = entry.key;
      final peer = _peers[peerUid];
      final bool allowed =
          peer != null &&
          peer.micOn &&
          _speakerEnabled &&
          !isPeerMuted(peerUid);
      if (!allowed) {
        if (_isSpeaking[peerUid] == true) {
          _isSpeaking[peerUid] = false;
          changed = true;
        }
        continue;
      }
      final level = await entry.value.sampleRemoteAudioLevel();
      if (_updateSpeakingFlag(peerUid, level, now)) {
        changed = true;
      }
    }

    if (changed) notifyListeners();
  }

  bool _updateSpeakingFlag(String uid, double? level, DateTime now) {
    final bool prev = _isSpeaking[uid] == true;
    bool next = prev;
    if (level != null && level >= kSpeakingThreshold) {
      _lastSpokeAt[uid] = now;
      next = true;
    } else {
      final last = _lastSpokeAt[uid];
      next = last != null && now.difference(last) <= kSpeakingHangover;
    }
    if (next != prev) {
      _isSpeaking[uid] = next;
      return true;
    }
    return false;
  }

  Future<void> _dropPeerSession(
    String peerUid, {
    bool keepReconnectCount = false,
  }) async {
    _reconnectTimers.remove(peerUid)?.cancel();
    _iceRestartedPeers.remove(peerUid);
    if (!keepReconnectCount) {
      _reconnectAttempts.remove(peerUid);
    }
    _remoteDescReady.remove(peerUid);
    _pendingCandidates.remove(peerUid);
    _peerStates.remove(peerUid);
    _isSpeaking.remove(peerUid);
    _lastSpokeAt.remove(peerUid);
    _loggedCandidatePeers.remove(peerUid);
    final session = _sessions.remove(peerUid);
    if (session != null) {
      await session.dispose();
    }
  }

  Future<void> leaveVoice() async {
    final roomId = _activeRoomId;
    final uid = _joinedUid;

    await _cleanupLocalOnly();
    if (uid != null) {
      _observedPeers.remove(uid);
    }

    if (roomId != null && uid != null) {
      await _signaling.removePeerPresence(roomId, uid);
      await _signaling.deleteSignalsFrom(roomId, uid);
    }
    notifyListeners();
  }

  Future<void> _cleanupLocalOnly() async {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    await _peersSub?.cancel();
    _peersSub = null;
    await _signalsSub?.cancel();
    _signalsSub = null;

    final sessionList = _sessions.values.toList();
    _sessions.clear();
    for (final session in sessionList) {
      await session.dispose();
    }

    for (final timer in _reconnectTimers.values) {
      timer.cancel();
    }
    _reconnectTimers.clear();
    _peers.clear();
    _peerStates.clear();
    _mutedPeers.clear();
    _isSpeaking.clear();
    _lastSpokeAt.clear();
    _remoteDescReady.clear();
    _pendingCandidates.clear();
    _iceRestartedPeers.clear();
    _reconnectAttempts.clear();
    _processedSignalIds.clear();
    _loggedCandidatePeers.clear();
    _sessionIceServers = const <Map<String, dynamic>>[];

    await _media.disposeLocalMedia();
    _isJoined = false;
    _micEnabled = false;
    _activeRoomId = null;
    _joinedUid = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isJoined) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _backgroundTimer ??= Timer(_backgroundDelay, () {
        unawaited(leaveVoice());
      });
    } else if (state == AppLifecycleState.resumed) {
      _backgroundTimer?.cancel();
      _backgroundTimer = null;
    }
  }
}
