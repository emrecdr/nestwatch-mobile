/// The notifications switch has to show whether the check is running.
///
/// It used to show whether Android *allows* notifications, which is a different question
/// with the same answer often enough to go unnoticed. The two part company the moment a
/// parent turns the switch off: the permission stays, so the sheet said On the next time it
/// was opened while nothing was checking — and a parent who believes they will be told is
/// worse off than one who knows they will not be.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nestwatch_mobile/src/background/background_poll.dart';
import 'package:nestwatch_mobile/src/ui/notifications_sheet.dart';
import 'package:workmanager/workmanager.dart';

/// Android's scheduler, as far as this sheet uses it.
class _Scheduler extends WorkmanagerPlatform {
  final Set<String> scheduled = {};

  @override
  Future<bool> isScheduledByUniqueName(String uniqueName) async =>
      scheduled.contains(uniqueName);

  @override
  Future<void> cancelByUniqueName(String uniqueName) async =>
      scheduled.remove(uniqueName);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const watching = MethodChannel('flutter_foreground_task/methods');

  late _Scheduler scheduler;
  late WorkmanagerPlatform before;
  late bool allowed;

  /// Runs [body] with the sheet open on an Android phone.
  Future<void> onAndroid(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger = tester.binding.defaultBinaryMessenger;
    try {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      messenger
        ..setMockMethodCallHandler(notifications, (_) async => allowed)
        ..setMockMethodCallHandler(watching, (_) async => false);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: NotificationsSheet(authority: 'pc'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await body();
    } finally {
      messenger
        ..setMockMethodCallHandler(notifications, null)
        ..setMockMethodCallHandler(watching, null);
      // Before the test body returns, or the framework fails the test for leaving it set.
      debugDefaultTargetPlatformOverride = null;
    }
  }

  SwitchListTile requestsSwitch(WidgetTester tester) => tester.widget(
    find.widgetWithText(SwitchListTile, 'Tell me about time requests'),
  );

  setUp(() {
    // First, because creating the first `Workmanager` installs the real scheduler over
    // whatever is there.
    Workmanager();
    before = WorkmanagerPlatform.instance;
    WorkmanagerPlatform.instance = scheduler = _Scheduler();
    allowed = true;
  });

  tearDown(() => WorkmanagerPlatform.instance = before);

  testWidgets('allowed, and nothing scheduled, is Off', (tester) async {
    await onAndroid(tester, () async {
      expect(requestsSwitch(tester).value, isFalse);
      expect(
        requestsSwitch(tester).onChanged,
        isNotNull,
        reason: 'Off has to be a state a parent can leave',
      );
    });
  });

  testWidgets('allowed and scheduled is On', (tester) async {
    scheduler.scheduled.add(periodicTaskUniqueName);
    await onAndroid(tester, () async {
      expect(requestsSwitch(tester).value, isTrue);
    });
  });

  testWidgets('scheduled, with notifications blocked, is Off', (tester) async {
    // The check runs and can tell nobody, which to a parent is not On.
    scheduler.scheduled.add(periodicTaskUniqueName);
    allowed = false;
    await onAndroid(tester, () async {
      expect(requestsSwitch(tester).value, isFalse);
    });
  });

  testWidgets('switched off stays Off when the sheet is opened again', (
    tester,
  ) async {
    scheduler.scheduled.add(periodicTaskUniqueName);
    await onAndroid(tester, () async {
      await tester.tap(find.text('Tell me about time requests'));
      await tester.pumpAndSettle();
      expect(scheduler.scheduled, isEmpty);
    });
    await onAndroid(tester, () async {
      expect(requestsSwitch(tester).value, isFalse);
    });
  });
}
