import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  Future<void> dispose() async {
    operationLog.add('dispose');
  }
}

class _FakeMediaBackend implements VoiceMediaBackend {
  bool localMicOpen = false;
  bool localMicEnabled = false;
  bool speakerOn = true;
  final Map<String, _FakePeerSession> sessions = <String, _FakePeerSession>{};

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
    List<Map<String, dynamic>> iceServers,
  ) async {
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

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    DevMode.resetForTest(unlockedValue: true, enabledValue: true);
  });

  group('VoiceConfig', () {
    test('buildIceServers includes public STUN and skips empty TURN', () {
      final defaultServers = buildVoiceIceServers(turnUrl: '');
      expect(defaultServers.length, 1);
      expect(defaultServers.first['urls'], kDefaultStunUrls);

      final withTurn = buildVoiceIceServers(
        turnUrl: 'turn:example.com:3478',
        turnUsername: 'u',
        turnCredential: 'p',
      );
      expect(withTurn.length, 2);
      expect(withTurn[1]['urls'], 'turn:example.com:3478');
    });
  });

  group('VoiceService signaling & lifecycle', () {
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

    testWidgets('Settings 7-tap unlocks Developer mode switch OFF by default and resets cleanly', (
      tester,
    ) async {
      DevMode.resetForTest(unlockedValue: false, enabledValue: false);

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

      // Not unlocked -> no 'DEV' badge in TopBar.
      expect(find.text('DEV'), findsNothing);

      // Open Settings dialog.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      // Switch is hidden until 7 taps on version label.
      expect(find.text(kAppVersionLabel), findsOneWidget);
      expect(find.text('Developer mode'), findsNothing);

      for (int i = 0; i < 6; i++) {
        await tester.tap(find.text(kAppVersionLabel));
        await tester.pump();
      }
      expect(find.text('Developer mode'), findsNothing);

      // 7th tap unlocks Developer options, with Switch OFF by default.
      await tester.tap(find.text(kAppVersionLabel));
      await tester.pumpAndSettle();

      expect(find.text('Developer options unlocked'), findsOneWidget);
      expect(find.text('Developer mode'), findsOneWidget);
      expect(DevMode.isEnabled, isFalse);
      expect(find.text('DEV'), findsNothing);

      // Flipping Switch ON turns DevMode.enabled ON and shows 'DEV' badge on TopBar.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(DevMode.isEnabled, isTrue);
      expect(find.text('DEV'), findsOneWidget);

      // Simulate restart -> resets to hidden & OFF.
      DevMode.resetForTest(unlockedValue: false, enabledValue: false);
      await tester.pumpAndSettle();
      expect(find.text('Developer mode'), findsNothing);
      expect(find.text('DEV'), findsNothing);
      expect(DevMode.isEnabled, isFalse);
    });
  });
}
