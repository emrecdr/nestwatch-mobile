/// Does a screen render at all?
///
/// Before this file, `test/` contained 253 tests and not one `testWidgets` — measured
/// 2026-08-31, zero occurrences of `testWidgets(` or `pumpWidget` anywhere under `test/`
/// or `integration_test/`. `lib/src/ui/` is 2,574 lines, and every one of them was checked
/// only by reading. `screen_load_test.dart` says as much in its own header and answers it
/// by extracting one rule out of four screens into pure logic; that closed the rule, not
/// the rendering.
///
/// **What this does not claim.** It would not have caught the blank white screen on iOS.
/// That was `initNotifications()` throwing from `main()` before any screen existed, and
/// pumping a screen directly never calls `main()`. A screenshot found that one and a
/// screenshot is still what would find the next of its kind. What this closes is narrower
/// and was genuinely open: a screen that throws while building, or overflows on a small
/// phone, now fails here instead of on a parent's handset.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nestwatch_mobile/src/background/seen_requests.dart';
import 'package:nestwatch_mobile/src/background/sign_in_notice.dart';
import 'package:nestwatch_mobile/src/pairing/pairing_controller.dart';
import 'package:nestwatch_mobile/src/pairing/server_identity.dart';
import 'package:nestwatch_mobile/src/pairing/session_store.dart';
import 'package:nestwatch_mobile/src/pinning/fingerprint.dart';
import 'package:nestwatch_mobile/src/pinning/pinned_http_overrides.dart';
import 'package:nestwatch_mobile/src/ui/fingerprint_view.dart';
import 'package:nestwatch_mobile/src/ui/notice.dart';
import 'package:nestwatch_mobile/src/ui/pairing_screen.dart';
import 'package:nestwatch_mobile/src/ui/privacy_screen.dart';

import 'support/source.dart';

/// One thing to render, and the source file rendering it proves.
///
/// A record was enough while an entry was a builder and a string. It stopped being enough
/// when the closing test needed to know *which file* each case covers: that list used to
/// be retyped by hand below, so deleting a case here left the file still claiming to be
/// rendered, with nothing rechecking the claim. [file] makes the two impossible to
/// disagree -- the coverage list is now derived from the cases that actually run.
class _Subject {
  /// The basename under `lib/src/ui/`. Several subjects may name the same file: the three
  /// `Notice` tones are one widget rendered three ways.
  final String file;

  /// What the test is called. Distinct per case, unlike [file].
  final String label;

  final Widget Function() build;

  /// A string the render must actually put on screen. "Nothing was thrown" is an absence
  /// and passes for a screen that draws an empty box -- which is the exact failure this
  /// file exists to notice. Pairing it with a presence assertion makes the case fail
  /// closed.
  final String mustShow;

  const _Subject({
    required this.file,
    required this.label,
    required this.build,
    required this.mustShow,
  });
}

/// The smallest screen this app claims to support, and a large one.
///
/// Both, because overflow is a function of height: a column that fits a Pixel 7 can still
/// overflow an iPhone SE, and testing one size is how that ships. 320x568 is the iPhone SE
/// (1st gen) in logical pixels -- the floor for the iOS 14 deployment target in
/// `ios/Runner/Info.plist`.
const _sizes = <String, Size>{
  'small phone (320x568)': Size(320, 568),
  'large phone (430x932)': Size(430, 932),
};

Future<void> _render(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pump();
}

// Constructible without a signed-in client. The screens that need one are not skipped
// silently -- see the closing test, which names them.
// Each entry carries a string it must actually put on screen. "Nothing was thrown" is
// an absence and passes for a screen that renders an empty box -- which is the exact
// failure this file exists to notice. Pairing it with a presence assertion makes the
// case fail closed.
// Constructible without a signed-in client. The screens that need one are not skipped
// silently -- see the closing test, which names them.
final _subjects = <_Subject>[
  _Subject(
    file: 'privacy_screen.dart',
    label: 'PrivacyScreen',
    build: () => const PrivacyScreen(),
    mustShow: 'Privacy',
  ),
  _Subject(
    file: 'fingerprint_view.dart',
    label: 'FingerprintView',
    build: () => FingerprintView(
      Fingerprint.parse(
        'E0:60:A4:A5:83:F3:49:7C:F2:21:2C:33:39:E4:04:03:'
        '24:ED:72:FE:4F:67:E4:1B:54:E3:FF:84:1A:47:0D:AA',
      ),
    ),
    mustShow: 'E0',
  ),
  _Subject(
    file: 'notice.dart',
    label: 'Notice (warning, the longest one shipped)',
    build: () => const Notice(
      'That PC refused the connection because this phone does not look like it is '
      'on the same home network. If a VPN is switched on, turn it off.',
      tone: NoticeTone.warning,
      icon: Icons.warning_amber_rounded,
    ),
    mustShow: 'same home network',
  ),
  _Subject(
    file: 'notice.dart',
    label: 'Notice (advisory)',
    build: () => const Notice(
      'Screenshots are off on that PC.',
      tone: NoticeTone.advisory,
    ),
    mustShow: 'Screenshots are off',
  ),
  _Subject(
    file: 'notice.dart',
    label: 'Notice (plain)',
    build: () => const Notice('Ask on the PC itself.'),
    mustShow: 'Ask on the PC itself',
  ),
  _Subject(
    file: 'notice.dart',
    label: 'Notice (dismissible, carrying the real curfew note)',
    // The exact sentence nestwatch 0.5.1 sends, captured off the wire on 2026-09-02 --
    // not a shortened stand-in. It is the longest string this widget will be asked to
    // render, it now shares its row with a close button, and 320 logical pixels is the
    // narrowest screen the app claims. That combination is where a `Row` overflows, and
    // an overflow here would land on top of the one message this app has that exists
    // solely to stop a parent believing something untrue.
    build: () => Notice(
      'Bedtime is in force now, so the PC will still shut down — screen time and '
      'bedtime are separate limits. Use "Later bedtime tonight" on the Curfew card '
      'to move bedtime itself.',
      tone: NoticeTone.warning,
      icon: Icons.bedtime,
      onDismiss: () {},
    ),
    mustShow: 'separate limits',
  ),
  // The largest file in `lib/src/ui/` (439 lines) and the first thing a parent sees.
  // It needs only a controller, and every one of that controller's collaborators has
  // an in-memory implementation already -- the same set `restore_test.dart` uses.
  _Subject(
    file: 'pairing_screen.dart',
    label: 'PairingScreen (nothing paired yet)',
    build: () => PairingScreen(
      controller: PairingController(
        overrides: PinnedHttpOverrides(),
        identities: InMemoryServerIdentityStore(),
        sessions: InMemorySessionStore(),
        forgetAnnounced: InMemorySeenRequestStore().clear,
        withdrawSignInNotice: SignInNotice.recording().lower,
      ),
    ),
    mustShow: 'nestwatch',
  ),
];

void main() {
  // Every case below asserts an *absence* -- "nothing was thrown". That is the direction
  // that fails open: a pump that silently builds nothing passes just as quietly as one
  // that builds correctly. So the rig is shown to catch both faults it claims to catch
  // before any real screen is trusted to it.
  group('the rig can fail', () {
    testWidgets('a widget that throws while building is caught', (
      tester,
    ) async {
      await _render(
        tester,
        Builder(builder: (_) => throw StateError('planted')),
        _sizes.values.first,
      );
      final caught = tester.takeException();
      expect(
        caught,
        isA<StateError>(),
        reason:
            'if this is null the pump is not building, and every pass below is empty',
      );
    });

    testWidgets('a column taller than the screen is caught', (tester) async {
      await _render(
        tester,
        Column(
          children: List.filled(
            40,
            const SizedBox(height: 40, child: Text('x')),
          ),
        ),
        _sizes.values.first,
      );
      expect(
        tester.takeException(),
        isNotNull,
        reason:
            'overflow must reach takeException, or the size cases below prove nothing',
      );
    });
  });

  group('screens build and lay out', () {
    for (final size in _sizes.entries) {
      for (final subject in _subjects) {
        testWidgets('${subject.label} on a ${size.key}', (tester) async {
          await _render(tester, Center(child: subject.build()), size.value);
          expect(
            tester.takeException(),
            isNull,
            reason: 'threw or overflowed while building',
          );
          expect(
            find.textContaining(subject.mustShow, findRichText: true),
            findsWidgets,
            reason:
                'built without throwing, but put "${subject.mustShow}" on screen nowhere',
          );
        });
      }
    }
  });

  // What is NOT rendered, kept as a failing-closed list rather than a comment.
  //
  // A note saying "the rest needs a client" is true the day it is written and silently
  // wrong the day someone adds a screen. This reads `lib/src/ui/` instead, and a file in
  // neither list fails until somebody decides which it is -- so the gap stays measured.
  group('the uncovered screens stay named', () {
    // Reasons, not just names. Each says what stands between the file and a pump.
    const notRendered = <String, String>{
      'home_screen.dart':
          'needs a NestwatchClient and opens an event stream on init; pumped against a '
          'real TLS stub by home_screen_test.dart instead, with that stream absent — '
          'see its header for why a live one is not covered',
      'screenshot_screen.dart':
          'needs a NestwatchClient; the body is JPEG bytes off the PC. Pumped '
          'against a real TLS stub by lock_screen_test.dart instead',
      'sessions_screen.dart':
          'needs a NestwatchClient, and fetches on init; driven against a real '
          'TLS stub by sessions_screen_test.dart instead',
      'usage_screen.dart':
          'built by PolledScreen against a live client; drawn against the vendored '
          'captures by data_screens_test.dart instead',
      'time_codes_screen.dart':
          'built by PolledScreen against a live client; drawn against the vendored '
          'captures by data_screens_test.dart instead',
      'time_requests_screen.dart':
          'built by PolledScreen against a live client; drawn against the vendored '
          'captures by data_screens_test.dart, driven through an approve by '
          'later_bedtime_test.dart, and shown a PC that never replies by '
          'silent_pc_test.dart instead',
      'polled_screen.dart':
          'abstract, so never constructed directly and invisible to the check below. '
          'Its three subclasses are all pumped — usage and time codes by '
          'data_screens_test.dart, time requests by that and later_bedtime_test.dart — '
          'so its initState, Poller and load switch do run',
      'notifications_sheet.dart':
          'needs Android to answer about permission and the schedule. Pumped with '
          'both stood in for by notifications_sheet_test.dart instead',
      'scan_screen.dart': 'needs the camera platform channel (mobile_scanner)',
      'background_promise.dart':
          'needs WorkManager registration, which is a platform channel',
      'screen_load.dart': 'pure logic, covered by screen_load_test.dart',
      'frame_label.dart': 'pure logic, covered by frame_label_test.dart',
      'refusal_lines.dart': 'pure logic, covered by refusal_lines_test.dart',
      'relative_time.dart': 'pure logic, covered by relative_time_test.dart',
      'poller.dart':
          'pure logic, covered by poller_test.dart and two mutations',
    };
    // Derived, never retyped. This used to be four literal filenames sitting beside the
    // cases they described -- the rot this group exists to prevent, reproduced forty lines
    // below the comment warning about it: delete a `testWidgets` case and its filename
    // kept claiming to be rendered, with nothing left to recheck the claim.
    final rendered = _subjects.map((s) => s.file).toSet();

    test('every file under lib/src/ui is either rendered here or named above', () {
      final files = Directory('lib/src/ui')
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.dart'))
          .toSet();

      // The scan must be able to see something before its silence means anything.
      expect(
        files,
        isNotEmpty,
        reason: 'lib/src/ui read as empty -- the check is blind',
      );
      expect(
        files,
        contains('home_screen.dart'),
        reason:
            'a known file is missing, so this listing is not reading the real tree',
      );

      // A file in both lists is a self-contradiction, and comparing each against the
      // directory listing cannot see it: both memberships are individually plausible.
      expect(
        rendered.intersection(notRendered.keys.toSet()),
        isEmpty,
        reason: 'listed as both rendered and not rendered',
      );

      final unaccounted = files
          .difference(rendered)
          .difference(notRendered.keys.toSet());
      expect(
        unaccounted,
        isEmpty,
        reason:
            'new screen(s) with no rendering test and no stated reason: $unaccounted',
      );

      // And the reverse: a name that no longer exists is a reason nobody has revisited.
      final stale = rendered.union(notRendered.keys.toSet()).difference(files);
      expect(stale, isEmpty, reason: 'listed but no longer present: $stale');

      // The *reasons* escaped the discipline this group is built on.
      //
      // `rendered` is derived from the cases that run, precisely so a hand-typed list
      // cannot drift -- and then four entries below claim "covered by <file>_test.dart"
      // in prose nothing checks. Delete `refusal_lines_test.dart` and `refusal_lines.dart`
      // becomes wholly unchecked -- no widget test, no unit test -- while this suite goes
      // on asserting every file is accounted for. That is the fail-open this group exists
      // to close, reproduced inside it.
      //
      // Only the checkable half is checked. The platform-channel reasons stay prose
      // because nothing can verify "needs the camera"; that asymmetry is the point.
      final claims = RegExp(r'covered by (\S+_test\.dart)');
      final claimed = <String>{
        for (final reason in notRendered.values)
          if (claims.firstMatch(reason) case final m?) m.group(1)!,
      };
      expect(
        claimed,
        isNotEmpty,
        reason:
            'the reason-scanning regex matched nothing -- it has stopped reading',
      );
      for (final file in claimed) {
        expect(
          File('test/$file').existsSync(),
          isTrue,
          reason: 'a reason names test/$file, which does not exist',
        );
      }
    });

    // And the half that had already rotted by the time anybody looked.
    //
    // The check above asks whether a *named* test file exists. Nothing asked the reverse:
    // whether a screen this list calls un-renderable is being rendered somewhere anyway.
    // Two were, on 2026-09-08 -- `screenshot_screen.dart` by `lock_screen_test.dart` and
    // `time_requests_screen.dart` by `later_bedtime_test.dart`, both of which stand up a
    // real TLS stub and pump the screen against it. Their reasons still said the thing that
    // stopped being true, which is exactly the drift the comment forty lines up warns
    // about, one field over: the structure held and the prose underneath it did not.
    //
    // It matters beyond tidiness. This list is the measure of the rendering gap `M19`
    // tracks, so a reason that undersells coverage makes the hole look bigger than it is,
    // and the next person to close it starts by rewriting a test that already exists.
    test('a screen rendered elsewhere says which file renders it', () {
      // This file names every screen in the list, in the reasons themselves, and pumps
      // widgets of its own. Excluding it is sound rather than convenient: anything it
      // actually pumps is in `rendered`, which the test above already proves disjoint
      // from `notRendered`.
      final sources = <String, String>{};
      for (final name
          in Directory('test')
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where((n) => n.endsWith('_test.dart'))
              .where((n) => n != 'screen_render_test.dart')) {
        sources[name] = readSourceOrFail(
          'test/$name',
          why:
              'scanned for screens rendered despite being listed as not rendered',
        );
      }

      var found = 0;
      for (final entry in notRendered.entries) {
        // `screenshot_screen.dart` -> `ScreenshotScreen`. A construction rather than a
        // mention: naming a screen in a comment is not rendering it.
        final widget = entry.key
            .replaceAll('.dart', '')
            .split('_')
            .map((w) => w[0].toUpperCase() + w.substring(1))
            .join();
        final constructed = RegExp('\\b$widget\\s*\\(');

        for (final source in sources.entries) {
          if (!source.value.contains('pumpWidget') ||
              !constructed.hasMatch(source.value)) {
            continue;
          }
          found++;
          expect(
            entry.value,
            contains(source.key),
            reason:
                '${entry.key} is listed as not rendered, and ${source.key} pumps '
                '$widget. Whatever else is true of it, that reason is not, and this '
                'list is what M19 measures the gap with.',
          );
        }
      }

      // Without this the scan can go blind -- a broken regex, a renamed constructor, a
      // listing that reads nothing -- and pass by finding no screens to be wrong about.
      expect(
        found,
        greaterThanOrEqualTo(3),
        reason:
            'three screens are rendered outside this file; finding fewer means the '
            'scan has stopped seeing them rather than that somebody removed a test',
      );
    });
  });
}
