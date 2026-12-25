/// Whether pressing Approve or Deny on the notification does anything at all.
///
/// `notification_actions_test.dart` holds what happens once the app has been told about a
/// press. Nothing held that it is told, and for Android it was not: the plugin delivers a
/// press to a broadcast receiver that the *app* has to declare, this app did not, and an
/// undeclared receiver is not an error anywhere. Both buttons took the notification away
/// and did nothing else.
///
/// Approve then goes the other way, through the app rather than the receiver, because
/// opening the app is what makes Android ask for the phone to be unlocked. That is a
/// decision about who can give a child minutes, so it is held here as well.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nestwatch_mobile/src/api/session_cookie.dart';
import 'package:nestwatch_mobile/src/background/notification_actions.dart';
import 'package:nestwatch_mobile/src/background/notifications.dart';
import 'package:nestwatch_mobile/src/pairing/secure_identity_store.dart';
import 'package:nestwatch_mobile/src/pairing/server_identity.dart';
import 'package:nestwatch_mobile/src/pinning/pinned_http_overrides.dart';

import 'support/certs.dart';
import 'support/source.dart';

const _manifest = 'android/app/src/main/AndroidManifest.xml';
const _activity =
    'android/app/src/main/kotlin/com/nestwatch/mobile/MainActivity.kt';

AndroidNotificationAction _button(String id) =>
    timeRequestDetails.android!.actions!.singleWhere((a) => a.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android can deliver a press', () {
    test('the receiver the plugin sends it to is declared, inside the app', () {
      final source = readSourceOrFail(
        _manifest,
        why: 'the manifest is where Android looks up the receiver of a press.',
      );
      final declared = RegExp(
        r'<receiver\b[^>]*com\.dexterous\.flutterlocalnotifications\.'
        r'ActionBroadcastReceiver[^>]*>',
      ).firstMatch(source);
      expect(
        declared,
        isNotNull,
        reason:
            'without it Android drops the press: the notification goes away, that PC is '
            'never asked, and nothing says so',
      );
      expect(declared!.start, greaterThan(source.indexOf('<application')));
      expect(declared.end, lessThan(source.indexOf('</application>')));
      expect(
        declared.group(0),
        contains('android:exported="false"'),
        reason: 'exported, any app on the phone could press the button',
      );
    });
  });

  group('who may answer from a locked phone', () {
    test('giving time opens the app, so the phone has to be unlocked', () {
      expect(_button(approveActionId).showsUserInterface, isTrue);
    });

    test('refusing does not, because it gives nothing away', () {
      expect(_button(denyActionId).showsUserInterface, isFalse);
    });
  });

  group('a press that started the app', () {
    // A running app is told about the press through a callback. One that was not running
    // is only told if it asks, after it has started.
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    late HttpServer server;
    late List<String> asked;
    late List<MethodCall> posted;
    late Map<String, Object?> launch;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      asked = [];
      posted = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getNotificationAppLaunchDetails':
                return launch;
              case 'show':
                posted.add(call);
                return null;
              default:
                return true;
            }
          });

      final context = SecurityContext()
        ..useCertificateChain('$fixtureDir/server.cert.pem')
        ..usePrivateKey('$fixtureDir/server.key.pem');
      server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      server.listen((request) async {
        asked.add('${request.method} ${request.uri.path}');
        request.response.write('{"ok":true,"curfew_note":"noted by that PC"}');
        await request.response.close();
      });

      final pin = fingerprintOf('$fixtureDir/server.cert.pem');
      HttpOverrides.global = PinnedHttpOverrides(pin: pin);
      FlutterSecureStorage.setMockInitialValues({});
      await const SecureServerIdentityStore().save(
        ServerIdentity(
          host: '127.0.0.1',
          port: server.port,
          fingerprint: pin,
          provenance: PinProvenance.verifiedFromQrCode,
          pairedAt: DateTime.utc(2026, 8, 26),
        ),
      );
      await const SecureSessionStore().save(const SessionCookie('a-session'));
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      HttpOverrides.global = null;
      await server.close(force: true);
    });

    /// What the plugin reports, in the shape its Android half sends.
    Map<String, Object?> launchedBy(
      NotificationResponseType type, {
      String? actionId,
    }) => {
      'notificationLaunchedApp': true,
      'notificationResponse': {
        'notificationId': 7,
        'actionId': actionId,
        'payload': 'req-1',
        'notificationResponseType': type.index,
      },
    };

    Future<void> until(bool Function() done) async {
      final waited = Stopwatch()..start();
      while (!done() && waited.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('is carried out, and what that PC said is passed on', () async {
      launch = launchedBy(
        NotificationResponseType.selectedNotificationAction,
        actionId: approveActionId,
      );
      await answerTapThatOpenedApp();
      await until(() => posted.isNotEmpty);

      expect(asked, ['POST /api/time-requests/req-1/approve']);
      expect(posted, hasLength(1));
      expect(
        (posted.single.arguments as Map)['body'],
        'noted by that PC',
        reason: 'the note reaches the parent on this route too',
      );
    });

    test(
      'opening the app from the notification itself answers nothing',
      () async {
        launch = launchedBy(NotificationResponseType.selectedNotification);
        await answerTapThatOpenedApp();
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(asked, isEmpty);
        expect(posted, isEmpty);
      },
    );

    test('and neither does opening it from the launcher', () async {
      launch = {'notificationLaunchedApp': false};
      await answerTapThatOpenedApp();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(asked, isEmpty);
      expect(posted, isEmpty);
    });

    test('main asks, once the stored pin is back in force', () {
      final source = readSourceOrFail(
        'lib/main.dart',
        why: 'main is the only place that knows the app has just started.',
      );
      final restored = source.indexOf('await controller.restorePin()');
      expect(restored, greaterThan(-1));
      expect(
        source.indexOf('answerTapThatOpenedApp()'),
        greaterThan(restored),
        reason:
            'never called, a press on a closed app opens it and does nothing; called '
            'earlier, it would speak to that PC with no pin set',
      );
    });
  });

  test('no press is heard before the stored pin is back in force', () {
    // When Android has ended the app and kept its place in the recents list, a press comes
    // through the callback instead, held back until something listens. Listening is the
    // first thing `initNotifications` does, so calling it earlier would let the answer
    // race the pin, and lose to a refused certificate.
    final source = readSourceOrFail(
      'lib/main.dart',
      why: 'main decides the order the app is put together in.',
    );
    final restored = source.indexOf('await controller.restorePin()');
    expect(restored, greaterThan(-1));
    expect(source.indexOf('await initNotifications()'), greaterThan(restored));
  });

  test('a restored screen does not press the button again', () {
    // Android can end this app in the background and rebuild its screen hours later from
    // the intent that first opened it. For an Approve that failed, that would give the
    // minutes long after the parent was told it had not gone through.
    //
    // Read from source, like `flag_secure_test.dart`, because only a device can restore an
    // activity.
    final source = readSourceOrFail(
      _activity,
      why: 'MainActivity is where a restored screen is told from a new press.',
    );
    final guard = RegExp(
      r'if \(savedInstanceState != null\) \{\s*'
      r'intent = Intent\(intent\)\.setAction\(Intent\.ACTION_MAIN\)\s*\}',
    ).firstMatch(source);
    expect(guard, isNotNull);
    expect(
      guard!.end,
      lessThan(source.indexOf('super.onCreate(savedInstanceState)')),
      reason: 'the plugin reads the intent while super.onCreate runs',
    );
  });
}
