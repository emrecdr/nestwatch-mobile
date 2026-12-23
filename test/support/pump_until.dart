/// Waiting for a reply, rather than for a length of time.
///
/// The screen tests talk to a real TLS server on loopback, and used to pause for a fixed
/// fraction of a second before looking. That is a race with the reply: on a busy machine
/// it lost, and a different handful of tests failed each time with nothing wrong in the
/// app. Lengthening the pause would only have moved the point where it loses.
///
/// ## Wait for "answered", not for the words under test
///
/// Waiting for the exact text a test asserts works, and makes every real failure slow: the
/// text never comes, so the test spends the whole limit finding out. `tool/mutate.sh`
/// reruns the suite once per mutation and pays that each time. A screen that has answered
/// *wrongly* has still answered, so waiting on that fails at once and at the assertion.
///
/// All of these belong inside `tester.runAsync`, because a real socket only moves in real
/// time.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pump until [ready], then let any animation run to its end.
///
/// [what] is for the person reading the failure. [limit] is not a guess at how long a
/// reply takes: nothing waits that long unless no reply is coming.
Future<void> pumpUntil(
  WidgetTester tester,
  String what,
  bool Function() ready, {
  Duration limit = const Duration(seconds: 10),
}) async {
  final waited = Stopwatch()..start();
  await tester.pump();
  while (!ready()) {
    if (waited.elapsed > limit) {
      fail(
        'Gave up after ${waited.elapsed.inMilliseconds} ms waiting for $what.',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump();
  }
  await finishAnimations(tester);
}

/// Until the screen has its first answer, whether that is data or a reason there is none.
///
/// Every screen here shows a spinner until then and drops it for either.
Future<void> pumpUntilLoaded(WidgetTester tester) => pumpUntil(
  tester,
  'the screen to stop loading',
  () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
);

/// Until the app has said, in a snack bar, how an action went.
///
/// Not enough where the screen then reads its list again: wait for that read to show as
/// well. A client closed around it fails after the test has ended, naming no line.
Future<void> pumpUntilAnswered(WidgetTester tester) => pumpUntil(
  tester,
  'the app to say how the action went',
  () => find.byType(SnackBar).evaluate().isNotEmpty,
);

/// Long enough for something that must *not* happen to have happened.
///
/// The one fixed pause left, because an absence has no moment to wait for. It is wrong in
/// the harmless direction: on a machine too slow for it, a test using this can miss a
/// defect and cannot fail without one.
Future<void> pumpAQuietMoment(WidgetTester tester) async {
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 250));
  await finishAnimations(tester);
}

/// Run a dialog, sheet or snack bar to the end of its transition.
///
/// These move on Flutter's fake clock, which a `pump()` with no argument does not advance
/// at all, so without this a button is still off screen when the next `tap` looks for it.
/// `pumpAndSettle` would do it and throws inside `runAsync`.
Future<void> finishAnimations(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}
