import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:raja_rani/models/voice_config.dart';
import 'package:raja_rani/services/voice_service.dart';
import 'package:raja_rani/utils/dev_mode.dart';
import 'package:raja_rani/widgets/notebook_stage.dart';

class _FakeVoiceSignaling implements VoiceSignalingTransport {
  final Map<String, VoicePeerPresence> peers = <String, VoicePeerPresence>{};
  final List<VoiceSignalMessage> signals = <VoiceSignalMessage>[];
  final List<String> deletedSignalIds = <String>[];
  final List<String> clearedFromUids = <String>[];
  final StreamController<List<VoicePeerPresence>> _peersController =
      StreamController<List<VoicePeerPresence>>.broadcast(sync: true);
  final StreamController<List<VoiceSignalMessage>> _signalsController =
      StreamController<List<VoiceSignalMessage>>.broadcast(sync: true);
  int _nextId = 1;

  void emitPeers(List<VoicePeerPresence> next) {
    peers
      ..clear()
      ..addEntries(next.map((p) => MapEntry(p.uid, p)));
    _peersController.add(
      peers.values.where((p) => !p.uid.startsWith('sample_')).toList(),
    );
  }

  void pushIncomingSignal(VoiceSignalMessage msg) {
    signals.add(msg);
    _signalsController.add(List<VoiceSignalMessage>.from(signals));
  }

  @override
  Stream<List<VoicePeerPresence>> watchPeers(String roomId) =>
      _peersController.stream;

  @override
  Future<void> setPeerPresence(
    String roomId,
    String uid, {
    required String name,
    required bool micOn,
  }) async {
    peers[uid] = VoicePeerPresence(uid: uid, name: name, micOn: micOn);
    if (!_peersController.isClosed) {
      _peersController.add(peers.values.toList());
    }
  }

  @override
  Future<void> updateMicState(String roomId, String uid, bool micOn) async {
    final prev = peers[uid];
    if (prev != null) {
      peers[uid] = VoicePeerPresence(uid: uid, name: prev.name, micOn: micOn);
      if (!_peersController.isClosed) {
        _peersController.add(peers.values.toList());
      }
    }
  }

  @override
  Future<void> removePeerPresence(String roomId, String uid) async {
    peers.remove(uid);
    if (!_peersController.isClosed) {
      _peersController.add(peers.values.toList());
    }
  }

  @override
  Stream<List<VoiceSignalMessage>> watchSignals(String roomId, String myUid) {
    return _signalsController.stream.map(
      (list) => list.where((m) => m.to == myUid).toList(),
    );
  }

  @override
  Future<void> sendSignal(
    String roomId, {
    required String from,
    required String to,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    signals.add(
      VoiceSignalMessage(
        id: 'sig_${_nextId++}',
        from: from,
        to: to,
        type: type,
        payload: payload,
      ),
    );
  }

  @override
  Future<void> deleteSignal(String roomId, String signalId) async {
    deletedSignalIds.add(signalId);
    signals.removeWhere((m) => m.id == signalId);
  }

  @override
  Future<void> deleteSignalsFrom(String roomId, String fromUid) async {
    clearedFromUids.add(fromUid);
    signals.removeWhere((m) => m.from == fromUid);
  }

  Future<void> dispose() async {
    await _peersController.close();
    await _signalsController.close();
  }
}

class _FakePeerSession implements VoicePeerSession {
  bool remoteDescriptionSet = false;
  bool muted = false;
  final List<String> operationLog = <String>[];
  final List<Map<String, dynamic>> addedCandidates = <Map<String, dynamic>>[];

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
    operationLog.add('createOffer(iceRestart:$iceRestart)');
    return <String, dynamic>{'type': 'offer', 'sdp': 'fake-offer-sdp'};
  }

  @override
  Future<Map<String, dynamic>> createAnswer() async {
    operationLog.add('createAnswer');
    return <String, dynamic>{'type': 'answer', 'sdp': 'fake-answer-sdp'};
  }

  @override
  Future<void> setLocalDescription(Map<String, dynamic> desc) async {
    operationLog.add('setLocal:${desc['type']}');
  }

  @override
  Future<void> setRemoteDescription(Map<String, dynamic> desc) async {
    remoteDescriptionSet = true;
    operationLog.add('setRemote:${desc['type']}');
  }

  @override
  Future<void> addCandidate(Map<String, dynamic> candidate) async {
    expect(
      remoteDescriptionSet,
      isTrue,
      reason: 'ICE candidates must wait until remote description is set',
    );
    addedCandidates.add(candidate);
    operationLog.add('addCandidate:${candidate['candidate']}');
  }

  @override
  Future<void> restartIce() async {
    operationLog.add('restartIce');
  }

  @override
  Future<void> setRemoteMuted(bool value) async {
    muted = value;
  }

  @override
  Future<double?> sampleLocalAudioLevel() async => 0.0;

  @override
  Future<double?> sampleRemoteAudioLevel() async => 0.0;

  @override
  Future<({String localType, String remoteType})?>
      sampleSelectedCandidatePairTypes() async =>
          (localType: 'relay', remoteType: 'srflx');

  @override
  Future<void> dispose() async {
    operationLog.add('dispose');
  }
}

class _FakeMediaBackend implements VoiceMediaBackend {
  bool localMicOpen = false;
  bool localMicEnabled = false;
  bool speakerOn = true;
  final Map<String, _FakePeerSession> sessions = <String, _FakePeerSession>{};
  final List<List<Map<String, dynamic>>> receivedIceServers =
      <List<Map<String, dynamic>>>[];
  final List<bool> receivedForceRelay = <bool>[];

  @override
  Future<List<String>> enumerateAudioInputLabels() async => const <String>[];

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> openLocalMicrophone() async {
    localMicOpen = true;
    localMicEnabled = false;
  }

  @override
  Future<void> setLocalMicEnabled(bool enabled) async {
    localMicEnabled = enabled;
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    speakerOn = enabled;
  }

  @override
  Future<VoicePeerSession> createPeerSession(
    String peerUid,
    List<Map<String, dynamic>> iceServers, {
    bool forceRelay = false,
  }) async {
    receivedIceServers.add(iceServers);
    receivedForceRelay.add(forceRelay);
    final session = _FakePeerSession();
    sessions[peerUid] = session;
    return session;
  }

  @override
  Future<void> disposeLocalMedia() async {
    localMicOpen = false;
    localMicEnabled = false;
  }
}

class _FakeAudioTrack implements MediaStreamTrack {
  @override
  bool enabled = true;

  @override
  String? get id => 'fake_audio_track';

  @override
  String? get kind => 'audio';

  bool stopped = false;

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAudioStream implements MediaStream {
  final List<MediaStreamTrack> tracks;
  bool disposed = false;

  _FakeAudioStream([List<MediaStreamTrack>? tracks])
    : tracks = tracks ?? <MediaStreamTrack>[_FakeAudioTrack()];

  @override
  List<MediaStreamTrack> getAudioTracks() => tracks;

  @override
  List<MediaStreamTrack> getTracks() => tracks;

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    DevMode.resetForTest();
  });

  group('VoiceConfig', () {
    test('buildVoiceIceServers includes public STUN and parses comma-separated TURN_URL', () {
      final defaultServers = buildVoiceIceServers(turnUrl: '');
      expect(defaultServers.length, 1);
      expect(defaultServers.first['urls'], kDefaultStunUrls);

      final withTurn = buildVoiceIceServers(
        turnUrl: ' turn:turn1.example.com:80 , turns:turn2.example.com:443 , ',
        turnUsername: 'fake-user',
        turnCredential: 'fake-pass',
      );
      expect(withTurn.length, 2);
      expect(
        withTurn[1]['urls'],
        <String>['turn:turn1.example.com:80', 'turns:turn2.example.com:443'],
      );
      expect(withTurn[1]['username'], 'fake-user');
      expect(withTurn[1]['credential'], 'fake-pass');
    });

    test('sanitizeVoiceIceServers coerces strings, drops bad entries, never throws', () {
      final sanitized = sanitizeVoiceIceServers(<dynamic>[
        'not-a-map',
        <String, dynamic>{'urls': 123},
        <String, dynamic>{'urls': '   '},
        <String, dynamic>{
          'urls': 'turn:single.example.com:3478',
          'username': 'fake-u',
          'credential': 'fake-c',
        },
        <String, dynamic>{
          'urls': <dynamic>['stun:a.example.com:3478', 42, '', 'turns:b.example.com:443'],
        },
      ]);

      expect(sanitized.length, 2);
      expect(sanitized[0]['urls'], <String>['turn:single.example.com:3478']);
      expect(sanitized[0]['username'], 'fake-u');
      expect(sanitized[0]['credential'], 'fake-c');
      expect(
        sanitized[1]['urls'],
        <String>['stun:a.example.com:3478', 'turns:b.example.com:443'],
      );
    });

    test('fetchVoiceIceServers enforces precedence: Firestore -> dart-define -> STUN', () async {
      // 1) Firestore config wins and appends Google STUN when absent.
      final fakeDb = FakeFirebaseFirestore();
      await fakeDb.collection('config').doc('voiceIce').set(<String, dynamic>{
        'iceServers': <Map<String, dynamic>>[
          <String, dynamic>{
            'urls': 'turn:firestore.example.com:80',
            'username': 'fake-fs-user',
            'credential': 'fake-fs-cred',
          },
          <String, dynamic>{'urls': null},
        ],
      });

      final fromFirestore = await fetchVoiceIceServers(
        firestore: fakeDb,
        turnUrl: 'turn:define.example.com:80',
        turnUsername: 'fake-def-user',
        turnCredential: 'fake-def-cred',
      );
      expect(fromFirestore.length, 2);
      expect(fromFirestore[0]['urls'], <String>['turn:firestore.example.com:80']);
      expect(fromFirestore[1]['urls'], kDefaultStunUrls);

      // 2) Timeout / error falls back to --dart-define TURN.
      final fromTimeoutFallback = await fetchVoiceIceServers(
        timeout: const Duration(milliseconds: 20),
        remoteConfigLoader: () async {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          return <String, dynamic>{};
        },
        turnUrl: 'turn:define1.example.com:80,turns:define2.example.com:443',
        turnUsername: 'fake-def-user',
        turnCredential: 'fake-def-cred',
      );
      expect(fromTimeoutFallback.length, 2);
      expect(fromTimeoutFallback[0]['urls'], kDefaultStunUrls);
      expect(
        fromTimeoutFallback[1]['urls'],
        <String>['turn:define1.example.com:80', 'turns:define2.example.com:443'],
      );

      // 3) Empty/malformed Firestore + empty dart-define -> STUN only.
      final emptyDb = FakeFirebaseFirestore();
      await emptyDb.collection('config').doc('voiceIce').set(<String, dynamic>{
        'iceServers': <dynamic>['malformed', <String, dynamic>{'urls': ''}],
      });
      final stunOnly = await fetchVoiceIceServers(
        firestore: emptyDb,
        turnUrl: '',
      );
      expect(stunOnly.length, 1);
      expect(stunOnly.first['urls'], kDefaultStunUrls);
    });

    test('buildPeerConnectionConfig applies iceTransportPolicy relay only when forceRelay is true', () {
      final normal = buildPeerConnectionConfig(buildVoiceIceServers());
      expect(normal.containsKey('iceTransportPolicy'), isFalse);

      final relayOnly = buildPeerConnectionConfig(
        buildVoiceIceServers(),
        forceRelay: true,
      );
      expect(relayOnly['iceTransportPolicy'], 'relay');
    });
  });

  group('VoiceService signaling & lifecycle', () {
    test('joinVoice fetches ICE servers once and reuses them across all peers', () async {
      final signaling = _FakeVoiceSignaling();
      final media = _FakeMediaBackend();
      int fetchCount = 0;
      final expectedServers = <Map<String, dynamic>>[
        <String, dynamic>{
          'urls': <String>['turn:fake-relay.example.com:80'],
          'username': 'fake-u',
          'credential': 'fake-c',
        },
        <String, dynamic>{'urls': kDefaultStunUrls},
      ];

      final voice = VoiceService(
        signaling: signaling,
        media: media,
        uidResolver: () => 'u_self',
        iceServersResolver: () async {
          fetchCount++;
          return expectedServers;
        },
        forceRelay: true,
        observeLifecycle: false,
      );

      await voice.joinVoice('RM_ICE', playerName: 'Self');
      expect(fetchCount, 1);

      signaling.emitPeers(const [
        VoicePeerPresence(uid: 'u_self', name: 'Self', micOn: false),
        VoicePeerPresence(uid: 'u_peer1', name: 'Peer 1', micOn: false),
        VoicePeerPresence(uid: 'u_peer2', name: 'Peer 2', micOn: false),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fetchCount, 1);
      expect(media.sessions.length, 2);
      expect(media.receivedIceServers, <List<Map<String, dynamic>>>[
        expectedServers,
        expectedServers,
      ]);
      expect(media.receivedForceRelay, <bool>[true, true]);

      await voice.leaveVoice();
      await voice.joinVoice('RM_ICE', playerName: 'Self');
      expect(fetchCount, 2);

      await voice.leaveVoice();
      await signaling.dispose();
    });
    test('sample_ user never joins voice and sample_ peers are ignored', () async {
      final signaling = _FakeVoiceSignaling();
      final media = _FakeMediaBackend();
      final voice = VoiceService(
        signaling: signaling,
        media: media,
        uidResolver: () => 'sample_arun',
        observeLifecycle: false,
      );

      await voice.joinVoice('ROOM01', playerName: 'Arun');
      expect(voice.isJoined, isFalse);
      expect(media.localMicOpen, isFalse);
      expect(signaling.peers, isEmpty);

      // Real user joins, then sample_peer enters signaling list -> ignored.
      final realVoice = VoiceService(
        signaling: signaling,
        media: media,
        uidResolver: () => 'user_a',
        observeLifecycle: false,
      );
      await realVoice.joinVoice('ROOM01', playerName: 'Ranjith');
      expect(realVoice.isJoined, isTrue);
      expect(realVoice.micEnabled, isFalse);

      signaling.emitPeers([
        const VoicePeerPresence(uid: 'user_a', name: 'Ranjith', micOn: false),
        const VoicePeerPresence(uid: 'sample_arun', name: 'Arun', micOn: true),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(media.sessions.containsKey('sample_arun'), isFalse);

      await realVoice.leaveVoice();
      await signaling.dispose();
    });

    test('lexicographically smaller uid sends offer; larger uid waits, buffers candidates, and deletes signals', () async {
      final signalingA = _FakeVoiceSignaling();
      final mediaA = _FakeMediaBackend();
      final voiceA = VoiceService(
        signaling: signalingA,
        media: mediaA,
        uidResolver: () => 'aaa_uid',
        observeLifecycle: false,
      );

      await voiceA.joinVoice('ROOM02', playerName: 'Alice');
      signalingA.emitPeers([
        const VoicePeerPresence(uid: 'aaa_uid', name: 'Alice', micOn: false),
        const VoicePeerPresence(uid: 'zzz_uid', name: 'Bob', micOn: false),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Smaller uid created an offer immediately.
      expect(signalingA.signals.where((s) => s.type == 'offer').length, 1);
      expect(signalingA.signals.first.to, 'zzz_uid');
      await voiceA.leaveVoice();
      await signalingA.dispose();

      // Now test larger UID ('zzz_uid') receiving candidate BEFORE offer.
      final signalingB = _FakeVoiceSignaling();
      final mediaB = _FakeMediaBackend();
      final voiceB = VoiceService(
        signaling: signalingB,
        media: mediaB,
        uidResolver: () => 'zzz_uid',
        observeLifecycle: false,
      );

      await voiceB.joinVoice('ROOM02', playerName: 'Bob');
      signalingB.emitPeers([
        const VoicePeerPresence(uid: 'aaa_uid', name: 'Alice', micOn: false),
        const VoicePeerPresence(uid: 'zzz_uid', name: 'Bob', micOn: false),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Larger uid must NOT send an initial offer.
      expect(signalingB.signals.where((s) => s.type == 'offer'), isEmpty);

      // Push ICE candidate before offer arrives.
      signalingB.pushIncomingSignal(
        const VoiceSignalMessage(
          id: 'cand_early',
          from: 'aaa_uid',
          to: 'zzz_uid',
          type: 'candidate',
          payload: {'candidate': 'cand-1', 'sdpMid': '0', 'sdpMLineIndex': 0},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final session = mediaB.sessions['aaa_uid']!;
      expect(session.remoteDescriptionSet, isFalse);
      expect(session.addedCandidates, isEmpty);
      expect(signalingB.deletedSignalIds, contains('cand_early'));

      // Now push the offer -> sets remote desc, flushes cand_early, creates answer, deletes offer signal.
      signalingB.pushIncomingSignal(
        const VoiceSignalMessage(
          id: 'offer_1',
          from: 'aaa_uid',
          to: 'zzz_uid',
          type: 'offer',
          payload: {'type': 'offer', 'sdp': 'remote-offer'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(session.remoteDescriptionSet, isTrue);
      expect(session.addedCandidates.length, 1);
      expect(session.addedCandidates.first['candidate'], 'cand-1');
      expect(signalingB.deletedSignalIds, contains('offer_1'));
      expect(
        signalingB.signals.where((s) => s.type == 'answer' && s.to == 'aaa_uid').length,
        1,
      );

      await voiceB.leaveVoice();
      await signalingB.dispose();
    });
  });

  group('TopBar voice buttons & Settings 7-tap DevMode unlock', () {
    testWidgets('TopBar renders mic & speaker buttons and steps through mic/speaker states', (
      tester,
    ) async {
      final signaling = _FakeVoiceSignaling();
      final media = _FakeMediaBackend();
      final voice = VoiceService(
        signaling: signaling,
        media: media,
        uidResolver: () => 'u_top',
        observeLifecycle: false,
      );

      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: NotebookStage(
            children: [
              TopBar(
                voiceRoomId: 'RM99',
                voiceService: voice,
                showVoiceControls: true,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // Not joined initially -> 'Join voice chat' & speaker on.
      expect(find.byTooltip('Join voice chat'), findsOneWidget);
      expect(find.byTooltip('Speaker on (tap to mute)'), findsOneWidget);

      // Tap mic -> joins voice and enables mic (live).
      await tester.tap(find.byTooltip('Join voice chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(voice.isJoined, isTrue);
      expect(voice.micEnabled, isTrue);
      expect(find.byTooltip('Mic live (tap to mute, hold for peers)'), findsOneWidget);

      // Tap mic -> joined muted.
      await tester.tap(find.byTooltip('Mic live (tap to mute, hold for peers)'));
      await tester.pump();
      expect(voice.isJoined, isTrue);
      expect(voice.micEnabled, isFalse);
      expect(
        find.byTooltip('Mic muted (tap to unmute, hold for peers)'),
        findsOneWidget,
      );

      // Toggle speaker off -> muted.
      await tester.tap(find.byTooltip('Speaker on (tap to mute)'));
      await tester.pump();
      expect(voice.speakerEnabled, isFalse);
      expect(find.byTooltip('Speaker muted (tap to unmute)'), findsOneWidget);

      await tester.runAsync(() async {
        await voice.leaveVoice();
        await signaling.dispose();
      });
      await tester.pump();
    });

    testWidgets('Settings shows Developer mode switch OFF by default, toggles ON/OFF, and resets cleanly', (
      tester,
    ) async {
      DevMode.resetForTest();

      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: NotebookStage(
            children: [TopBar(playerName: 'Ranjith')],
          ),
        ),
      );
      await tester.pump();

      // Default OFF -> no 'DEV' badge in TopBar.
      expect(DevMode.isEnabled, isFalse);
      expect(find.text('DEV'), findsNothing);

      // Open Settings dialog -> visible Developer mode switch (no 7-tap unlock).
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text(kAppVersionLabel), findsOneWidget);
      expect(find.text('Developer mode'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);

      // Flipping Switch ON turns DevMode.enabled ON and shows 'DEV' badge on TopBar.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(DevMode.isEnabled, isTrue);
      expect(find.text('DEV'), findsOneWidget);

      // Flipping Switch OFF hides 'DEV' badge again.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(DevMode.isEnabled, isFalse);
      expect(find.text('DEV'), findsNothing);

      // Simulate restart -> stays OFF at app start.
      DevMode.resetForTest();
      await tester.pumpAndSettle();
      expect(DevMode.isEnabled, isFalse);
      expect(find.text('DEV'), findsNothing);
    });
  });

  group('Web & Android mic permission and getUserMedia failures', () {
    test('web calls getUserMedia({audio: true, video: false}) once, keeps stream, and exposes devices', () async {
      int getUserMediaCalls = 0;
      Map<String, dynamic>? capturedConstraints;
      int androidPermCalls = 0;

      final stream = _FakeAudioStream();
      final backend = WebRtcVoiceMediaBackend(
        isWebOverride: true,
        isAndroidOverride: false,
        androidPermissionOverride: () async {
          androidPermCalls++;
          return 'granted';
        },
        enumerateInputsOverride: () async => <String>[
          'Default - Mic',
          'Headset Mic',
          'USB Mic',
        ],
        getUserMediaOverride: (constraints) async {
          getUserMediaCalls++;
          capturedConstraints = constraints;
          return stream;
        },
      );
      final signaling = _FakeVoiceSignaling();
      final voice = VoiceService(
        signaling: signaling,
        media: backend,
        uidResolver: () => 'web_user_1',
        observeLifecycle: false,
      );

      await voice.joinVoice('ROOMWEB', playerName: 'Ranjith');
      expect(androidPermCalls, 0);
      expect(getUserMediaCalls, 1);
      expect(capturedConstraints, {'audio': true, 'video': false});
      expect((stream.getAudioTracks().first).enabled, isFalse);
      expect(voice.isJoined, isTrue);
      expect(voice.audioInputDevices.length, 3);
      expect(voice.peerDebugSummary, contains('mics(3): Default - Mic, Headset Mic'));

      // Calling openLocalMicrophone again keeps the existing stream (does not ask twice).
      await backend.openLocalMicrophone();
      expect(getUserMediaCalls, 1);

      await voice.leaveVoice();
      await signaling.dispose();
    });

    test('maps NotAllowedError, PermissionDeniedError, NotFoundError, NotReadableError, and unknown errors without saying system settings', () async {
      Future<VoicePermissionException> captureError(String raw) async {
        final backend = WebRtcVoiceMediaBackend(
          isWebOverride: true,
          isAndroidOverride: false,
          enumerateInputsOverride: () async => <String>['Default Mic'],
          getUserMediaOverride: (_) async => throw raw,
        );
        final signaling = _FakeVoiceSignaling();
        final voice = VoiceService(
          signaling: signaling,
          media: backend,
          uidResolver: () => 'web_user_err',
          observeLifecycle: false,
        );
        late VoicePermissionException caught;
        try {
          await voice.joinVoice('ROOMERR', playerName: 'Tester');
          fail('Expected VoicePermissionException for $raw');
        } on VoicePermissionException catch (e) {
          caught = e;
        }
        expect(voice.peerDebugSummary, contains('err:'));
        expect(voice.peerDebugSummary, contains('mics(1): Default Mic'));
        expect(caught.message.toLowerCase(), isNot(contains('system settings')));
        await signaling.dispose();
        return caught;
      }

      final notAllowed = await captureError(
        'Unable to getUserMedia: NotAllowedError: Permission denied',
      );
      expect(
        notAllowed.message,
        'Microphone blocked. Click the lock icon in the address bar, allow it, then reload.',
      );

      final permDenied = await captureError(
        'Unable to getUserMedia: PermissionDeniedError: User denied',
      );
      expect(
        permDenied.message,
        'Microphone blocked. Click the lock icon in the address bar, allow it, then reload.',
      );

      final notFound = await captureError(
        'Unable to getUserMedia: NotFoundError: Requested device not found',
      );
      expect(notFound.message, 'No microphone found.');

      final notReadable = await captureError(
        'Unable to getUserMedia: NotReadableError: Could not start audio source',
      );
      expect(notReadable.message, 'Microphone is in use by another app.');

      final other = await captureError(
        'Unable to getUserMedia: AbortError: Device Busy 42',
      );
      expect(other.message, 'AbortError: Device Busy 42');
    });

    testWidgets('Android retries denied permission once, and permanentlyDenied offers Open Settings button', (
      tester,
    ) async {
      int permCalls = 0;
      bool openedSettings = false;

      // Case 1: denied once then granted on retry.
      final retryBackend = WebRtcVoiceMediaBackend(
        isWebOverride: false,
        isAndroidOverride: true,
        androidPermissionOverride: () async {
          permCalls++;
          return permCalls == 1 ? 'denied' : 'granted';
        },
        getUserMediaOverride: (_) async => _FakeAudioStream(),
      );
      await retryBackend.openLocalMicrophone();
      expect(permCalls, 2);
      await retryBackend.disposeLocalMedia();

      // Case 2: permanentlyDenied -> snackbar shows 'Open Settings' action.
      final blockedBackend = WebRtcVoiceMediaBackend(
        isWebOverride: false,
        isAndroidOverride: true,
        enumerateInputsOverride: () async => const <String>['Built-in Mic'],
        androidPermissionOverride: () async => 'permanentlyDenied',
        openSettingsOverride: () async {
          openedSettings = true;
        },
        getUserMediaOverride: (_) async => _FakeAudioStream(),
      );
      final signaling = _FakeVoiceSignaling();
      final voice = VoiceService(
        signaling: signaling,
        media: blockedBackend,
        uidResolver: () => 'droid_1',
        observeLifecycle: false,
      );

      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: NotebookStage(
            children: [
              TopBar(
                voiceRoomId: 'RMANDROID',
                voiceService: voice,
                showVoiceControls: true,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byTooltip('Join voice chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('Microphone permission needed. Enable it in system settings.'),
        findsOneWidget,
      );
      expect(find.text('Open Settings'), findsOneWidget);
      await tester.tap(find.text('Open Settings'));
      await tester.pump();
      expect(openedSettings, isTrue);

      await tester.runAsync(signaling.dispose);
    });
  });

  group('Seat mic indicator, Voice N/6 chip, and Voice dialog', () {
    testWidgets('TableSeatCard renders live, muted, and notInVoice mic icons cleanly next to long names at 640x300, 844x390, 932x430', (
      tester,
    ) async {
      for (final size in const [
        Size(640, 300),
        Size(844, 390),
        Size(932, 430),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          const MaterialApp(
            home: NotebookStage(
              children: [
                TableLayout(
                  tableHatch: NotebookHatchStyle.yellow,
                  tableChild: Center(child: Text('TABLE')),
                  seatWidgets: {
                    TableSeatSlot.bottom: TableSeatCard(
                      name: 'VeryLongPlayerName16',
                      badgeText: 'YOU',
                      subtitle: 'Bottom seat',
                      voiceStatus: SeatVoiceStatus.live,
                    ),
                    TableSeatSlot.lowerLeft: TableSeatCard(
                      name: 'Priya',
                      badgeText: 'IN PLAY',
                      subtitle: 'Waiting',
                      voiceStatus: SeatVoiceStatus.muted,
                    ),
                    TableSeatSlot.upperLeft: TableSeatCard(
                      name: 'Karthik',
                      badgeText: 'IN PLAY',
                      subtitle: 'Waiting',
                      voiceStatus: SeatVoiceStatus.notInVoice,
                    ),
                    TableSeatSlot.top: TableSeatCard(
                      name: 'Meera',
                      voiceStatus: SeatVoiceStatus.live,
                    ),
                    TableSeatSlot.upperRight: TableSeatCard(
                      name: 'Vikram',
                      voiceStatus: SeatVoiceStatus.muted,
                    ),
                    TableSeatSlot.lowerRight: TableSeatCard(
                      name: 'Divya',
                      voiceStatus: SeatVoiceStatus.notInVoice,
                    ),
                  },
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        expect(find.bySemanticsLabel('Mic live'), findsNWidgets(2));
        expect(find.bySemanticsLabel('Mic muted'), findsNWidgets(2));
        expect(find.bySemanticsLabel('Not in voice'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('Voice N/6 chip is visible to non-dev users, updates 0/6 -> 3/6, and opens Voice dialog with statuses and per-player mute', (
      tester,
    ) async {
      DevMode.resetForTest();

      final signaling = _FakeVoiceSignaling();
      final media = _FakeMediaBackend();
      final voice = VoiceService(
        signaling: signaling,
        media: media,
        uidResolver: () => 'u1',
        observeLifecycle: false,
      );

      const players = [
        RoomVoicePlayer(uid: 'u1', name: 'Arjun'),
        RoomVoicePlayer(uid: 'u2', name: 'Priya'),
        RoomVoicePlayer(uid: 'u3', name: 'Karthik'),
        RoomVoicePlayer(uid: 'u4', name: 'Meera'),
        RoomVoicePlayer(uid: 'u5', name: 'Vikram'),
        RoomVoicePlayer(uid: 'u6', name: 'Divya'),
      ];

      voice.observeRoom('RMVOICE');

      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: NotebookStage(
            children: [
              RoomVoiceChip(
                roomId: 'RMVOICE',
                players: players,
                voiceService: voice,
                currentUid: 'u1',
                selfDisplayName: 'Arjun',
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // Visible even when DevMode is OFF; starts at 0/6.
      expect(find.text('Voice 0/6'), findsOneWidget);

      // Join voice as u1 and have u2 (micOn: true), u3 (micOn: false) in voice.
      await voice.joinVoice('RMVOICE', playerName: 'Arjun');
      signaling.emitPeers([
        const VoicePeerPresence(uid: 'u1', name: 'Arjun', micOn: false),
        const VoicePeerPresence(uid: 'u2', name: 'Priya', micOn: true),
        const VoicePeerPresence(uid: 'u3', name: 'Karthik', micOn: false),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      voice.debugSetSpeakingForTest('u2', true);
      await tester.pump();

      expect(find.text('Voice 3/6'), findsOneWidget);

      // Tap Voice 3/6 chip to open the "Voice" dialog.
      await tester.tap(find.text('Voice 3/6'));
      await tester.pumpAndSettle();

      expect(find.text('Voice'), findsOneWidget);
      expect(find.text('Arjun (you)'), findsOneWidget);
      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Karthik'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Vikram'), findsOneWidget);
      expect(find.text('Divya'), findsOneWidget);

      // Verify exact status words: speaking (u2), muted (u1, u3), not in voice (u4..u6).
      expect(find.text('speaking'), findsOneWidget);
      expect(find.text('muted'), findsNWidgets(2));
      expect(find.text('not in voice'), findsNWidgets(3));

      // Unmute self -> u1 status becomes 'connected'.
      await voice.setMicEnabled(true);
      await tester.pump();
      expect(find.text('connected'), findsOneWidget);

      // DevMode debug lines inside dialog are hidden when DevMode is OFF.
      expect(find.textContaining('voice:'), findsNothing);

      // Toggle per-player local mute for Priya ('Mute' -> 'Muted').
      expect(voice.isPeerMuted('u2'), isFalse);
      await tester.tap(find.byKey(const ValueKey<String>('voice_mute_u2')));
      await tester.pump();
      expect(voice.isPeerMuted('u2'), isTrue);
      expect(find.text('Muted'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Bottom button shows 'Leave voice' while joined -> tap leaves and shows 'Join voice'.
      expect(find.text('Leave voice'), findsOneWidget);
      await tester.runAsync(() async {
        await voice.leaveVoice();
      });
      await tester.pump();
      expect(find.text('Join voice'), findsOneWidget);

      // Enable DevMode -> connection debug line appears inside the Voice dialog.
      DevMode.setEnabled(true);
      await tester.pump();
      expect(find.textContaining('voice:'), findsOneWidget);

      await tester.runAsync(() async {
        await voice.stopObservingRoom('RMVOICE');
        await signaling.dispose();
      });
    });
  });
}
