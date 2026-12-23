/// The wait the screen tests rest on, tested because of how a broken one would look.
///
/// A helper that stops waiting too early brings back failures that come and go with how
/// busy the machine is. One that never gives up hangs the suite and names nothing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/pump_until.dart';

/// Shows a spinner until [answer] completes, which is what every data screen does.
Widget _screen(Future<String> answer) => MaterialApp(
  home: FutureBuilder<String>(
    future: answer,
    builder: (context, snapshot) => snapshot.hasData
        ? Text(snapshot.data!)
        : const CircularProgressIndicator(),
  ),
);

void main() {
  testWidgets('a slow answer is waited for', (tester) async {
    await tester.runAsync(() async {
      // Longer than the fixed pauses this replaced, so it fails for any of them.
      final answer = Future<String>.delayed(
        const Duration(milliseconds: 600),
        () => 'arrived',
      );
      await tester.pumpWidget(_screen(answer));

      await pumpUntilLoaded(tester);

      expect(find.text('arrived'), findsOneWidget);
    });
  });

  testWidgets('and an answer that never comes fails, saying what was missing', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // Caught by hand: `expectLater` around a `pump` is refused as two guarded calls
      // at once.
      TestFailure? failure;
      try {
        await pumpUntil(
          tester,
          'a reply nobody sends',
          () => false,
          limit: const Duration(milliseconds: 50),
        );
      } on TestFailure catch (e) {
        failure = e;
      }

      expect(failure?.message, contains('a reply nobody sends'));
    });
  });
}
