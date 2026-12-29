/// A PC that takes the connection and then says nothing, or hangs up.
///
/// `reachability_test.dart` holds what a parent reads when that PC cannot be reached.
/// This holds that they get to read it. A refused connection was always translated into
/// that sentence; a PC that is asleep, or one that drops the line, raised a different
/// exception that no screen, no start-up path and no notification answer caught — so the
/// app showed a spinner with no way out of it, and an answer from the notification was
/// lost without a word.
///
/// The servers here are raw sockets rather than an `HttpServer`, because the whole subject
/// is replies that a working HTTP server does not produce.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nestwatch_mobile/src/api/nestwatch_api.dart';
import 'package:nestwatch_mobile/src/api/session_cookie.dart';
import 'package:nestwatch_mobile/src/background/notification_actions.dart';
import 'package:nestwatch_mobile/src/background/seen_requests.dart';
import 'package:nestwatch_mobile/src/background/sign_in_notice.dart';
import 'package:nestwatch_mobile/src/pairing/pairing_controller.dart';
import 'package:nestwatch_mobile/src/pairing/server_identity.dart';
import 'package:nestwatch_mobile/src/pairing/session_store.dart';
import 'package:nestwatch_mobile/src/pinning/pinned_http_overrides.dart';
import 'package:nestwatch_mobile/src/ui/time_requests_screen.dart';

import 'support/certs.dart';
import 'support/pump_until.dart';

/// What the PC does once it has read a request.
enum _Then {
  /// Nothing, for as long as the connection stays open.
  staySilent,

  /// Closes the connection without a reply.
  hangUp,

  /// Sends the start of a reply and never the rest.
  stopHalfway,
}

class _SilentPc {
  final SecureServerSocket _server;

  /// Held on purpose. A socket nobody refers to is collected and closed, which the client
  /// sees as a dropped connection — a different failure from the silence under test.
  final List<SecureSocket> _held = [];

  final Completer<void> _asked = Completer();
  final Completer<void> _hungUpOn = Completer();

  _SilentPc._(this._server, _Then then) {
    _server.listen((socket) {
      _held.add(socket);
      socket.listen(
        (_) {
          if (!_asked.isCompleted) _asked.complete();
          switch (then) {
            case _Then.staySilent:
              break;
            case _Then.hangUp:
              socket.destroy();
            case _Then.stopHalfway:
              socket.write(
                'HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n'
                'content-length: 4000\r\n\r\n[',
              );
          }
        },
        onDone: _noteHangUp,
        onError: (Object _) => _noteHangUp(),
      );
    }, onError: (Object _) {});
  }

  void _noteHangUp() {
    if (!_hungUpOn.isCompleted) _hungUpOn.complete();
  }

  static Future<_SilentPc> start(_Then then) async {
    final context = SecurityContext()
      ..useCertificateChain('$fixtureDir/server.cert.pem')
      ..usePrivateKey('$fixtureDir/server.key.pem');
    return _SilentPc._(
      await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context),
      then,
    );
  }

  int get port => _server.port;
  String get authority => '127.0.0.1:$port';

  /// Completes when a request has arrived.
  Future<void> get asked => _asked.future;

  /// Completes when the other side has closed its connection.
  Future<void> get hungUpOn => _hungUpOn.future;

  Future<void> close() async {
    for (final socket in _held) {
      socket.destroy();
    }
    await _server.close();
  }
}

/// Short, because every case here waits it out. Only the outcome is asserted, and that is
/// the same whichever step of the connection it runs out in.
const _patience = Duration(milliseconds: 400);

/// Longer than [_patience] by enough that it is only reached when the client never gives
/// up, which would otherwise hang the test instead of failing it.
const _tooLong = Duration(seconds: 6);

final Matcher _unreachable = throwsA(
  isA<NestwatchException>().having(
    (e) => e.failure,
    'failure',
    NestwatchFailure.unreachable,
  ),
);

void main() {
  final pin = fingerprintOf('$fixtureDir/server.cert.pem');

  _SilentPc? pc;
  NestwatchClient? client;

  setUp(() => HttpOverrides.global = PinnedHttpOverrides(pin: pin));

  tearDown(() async {
    client?.close();
    client = null;
    HttpOverrides.global = null;
    await pc?.close();
    pc = null;
  });

  Future<NestwatchClient> talkingTo(
    _Then then, {
    Duration timeout = _patience,
  }) async {
    final started = pc = await _SilentPc.start(then);
    return client = NestwatchClient(started.authority, timeout: timeout);
  }

  group('every way of not answering reads as a PC that did not answer', () {
    for (final then in _Then.values) {
      test('${then.name}, on an ordinary request', () async {
        final client = await talkingTo(then);
        await expectLater(
          client.timeRequests().timeout(_tooLong),
          _unreachable,
        );
      });

      test('${then.name}, on a picture of the screen', () async {
        // A path of its own: the picture is read as bytes rather than text.
        final client = await talkingTo(then);
        await expectLater(
          client.screenshotPreview(onTimer: false).timeout(_tooLong),
          _unreachable,
        );
      });
    }

    test('and so does a port that accepts and never starts TLS', () async {
      final held = <Socket>[];
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(held.add);
      addTearDown(() async {
        for (final socket in held) {
          socket.destroy();
        }
        await server.close();
      });

      client = NestwatchClient('127.0.0.1:${server.port}', timeout: _patience);
      await expectLater(client!.timeRequests().timeout(_tooLong), _unreachable);
    });
  });

  test('a slow reply that keeps coming is not cut off', () async {
    // The limit is on silence, not on the length of the reply. A picture over weak Wi-Fi
    // can take longer than any one pause in it, and cutting it off would be a new failure.
    final context = SecurityContext()
      ..useCertificateChain('$fixtureDir/server.cert.pem')
      ..usePrivateKey('$fixtureDir/server.key.pem');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.bufferOutput = false;
      for (final piece in ['[', ' ', ' ', ' ', ' ', ']']) {
        request.response.write(piece);
        await request.response.flush();
        await Future<void>.delayed(_patience ~/ 2);
      }
      await request.response.close();
    });

    client = NestwatchClient('127.0.0.1:${server.port}', timeout: _patience);
    expect(await client!.timeRequests().timeout(_tooLong), isEmpty);
  });

  test('a request given up on is taken back, not left to arrive later', () async {
    // Told "no answer", a parent may answer the other way or let it be. A request still
    // sitting in the socket would reach that PC when it wakes and answer for them.
    final client = await talkingTo(
      _Then.staySilent,
      timeout: const Duration(seconds: 1),
    );
    final approving = expectLater(
      client.approveTimeRequest('req-1').timeout(_tooLong),
      _unreachable,
    );
    await pc!.asked.timeout(_tooLong);
    await approving;
    await expectLater(pc!.hungUpOn.timeout(_tooLong), completes);
  });

  test('start-up ends with a reason rather than a spinner', () async {
    final started = pc = await _SilentPc.start(_Then.hangUp);
    final identities = InMemoryServerIdentityStore();
    final sessions = InMemorySessionStore();
    await identities.save(
      ServerIdentity(
        host: '127.0.0.1',
        port: started.port,
        fingerprint: pin,
        provenance: PinProvenance.verifiedFromQrCode,
        pairedAt: DateTime.utc(2026, 8, 26),
      ),
    );
    await sessions.save(const SessionCookie('a-session'));
    final overrides = PinnedHttpOverrides();
    HttpOverrides.global = overrides;
    final controller = PairingController(
      overrides: overrides,
      identities: identities,
      sessions: sessions,
      forgetAnnounced: InMemorySeenRequestStore().clear,
      withdrawSignInNotice: SignInNotice.recording().lower,
    );
    addTearDown(controller.dispose);

    await controller.restorePin();
    expect(controller.state, isA<PairingBusy>(), reason: 'nothing to resolve');
    await controller.restoreSession().timeout(_tooLong);

    expect(controller.state, isA<PairingFailed>());
  });

  testWidgets('a screen offers another try rather than a spinner', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final client = await talkingTo(_Then.staySilent);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimeRequestsScreen(
              client: client,
              visible: true,
              onFailure: (_) {},
            ),
          ),
        ),
      );
      await pumpUntilLoaded(tester);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  test(
    'an answer from the notification is reported, and asked again',
    () async {
      final client = await talkingTo(_Then.staySilent);
      final seen = InMemorySeenRequestStore()..save({'req-1', 'req-2'});

      final result = await performAction(
        actionId: denyActionId,
        requestId: 'req-1',
        open: () async => (
          identity: ServerIdentity(
            host: '127.0.0.1',
            port: pc!.port,
            fingerprint: pin,
            provenance: PinProvenance.verifiedFromQrCode,
            pairedAt: DateTime.utc(2026, 8, 26),
          ),
          client: client,
        ),
        seen: seen,
      ).timeout(_tooLong);

      expect(result.outcome, ActionOutcome.failed);
      expect(answerReport(result), isNotNull);
      expect(await seen.load(), {'req-2'});
    },
  );

  test('the fixture really is one JSON list, cut short', () {
    // The control for `stopHalfway`: were the piece it sends a whole reply, the client
    // would be right to accept it and the cases above would be about nothing.
    expect(() => jsonDecode('['), throwsFormatException);
    expect(jsonDecode('[    ]'), isEmpty);
  });
}
