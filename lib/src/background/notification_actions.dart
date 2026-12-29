/// Answering a request from the notification.
///
/// ## Why this is worth a file
///
/// The loop this whole app exists for is: a child asks, a phone buzzes, a parent says yes
/// or no. Before this, answering meant unlock, find the app, find the tab, find the row,
/// press — six steps to answer a yes/no question the notification had already stated in
/// full.
///
/// The expensive half was already built. [openBackgroundSession] returns a pinned,
/// signed-in client inside a background isolate; it is how the fifteen-minute poll works.
/// This is that, reached from a button on the notification.
///
/// ## Deny works from the lock screen, and Approve does not
///
/// Approve opens the app, which makes Android ask for the phone to be unlocked before
/// anything is given. A child can pick up a parent's locked phone, and the button that
/// gives them time should not work for them. Deny gives nothing away, so it is handled in
/// the background and opens nothing.
///
/// ## The part that needs care
///
/// `AndroidNotificationAction` dismisses the notification when it is tapped
/// (`cancelNotification` defaults true), and the work happens afterwards, in an isolate,
/// over a network that may not be there. So the notification can vanish and the grant can
/// fail — and a parent who tapped Approve, watched it disappear, and walked away would
/// have every reason to believe their child had the minutes.
///
/// **That silent gap is the whole risk of answering from a notification**, so every path
/// that does not end in the change being made posts a second notification saying so. It
/// is the same rule the rest of this codebase keeps arriving at: a thing that stops
/// working must not look like a thing that worked.
library;

import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../api/nestwatch_api.dart';
import 'background_session.dart';
import 'secure_seen_requests.dart';
import 'seen_requests.dart';
import 'notifications.dart';

/// Action ids, which travel to Android and back as strings.
const String approveActionId = 'nestwatch.approve';
const String denyActionId = 'nestwatch.deny';

/// What a tapped action did, so a caller can be tested without a notification.
enum ActionOutcome {
  granted,
  denied,

  /// The request was resolved elsewhere first — in the browser, on another phone, or by
  /// the parent tapping twice. Not a failure: the queue simply moved on.
  alreadyResolved,

  /// Nothing was paired or signed in. Nothing to do and nothing to say.
  notPaired,

  /// It could not be done. The parent must be told, because the notification is gone.
  failed,
}

/// What a tapped action did, and anything that PC said about it.
///
/// The outcome alone was not enough. `granted` was mapped to "say nothing", which is
/// right for an ordinary grant and wrong for the one case where the server answers a
/// successful approve with a reason the minutes will not be usable — see
/// [Decision.curfewNote]. A notification the parent tapped is gone by the time this runs,
/// so silence here is the parent walking away believing something that is not true, which
/// is the exact failure the rest of this file was written to prevent.
class ActionResult {
  final ActionOutcome outcome;

  /// `curfew_note` from the approve, when there was one.
  ///
  /// Null for every outcome but [ActionOutcome.granted] — nothing else got as far as a
  /// grant to have advice about — and that is now a fact about the constructors rather
  /// than a promise in a comment. It was the latter, and [answerReport] reads this field
  /// *before* the outcome on the strength of it: a `failed` result carrying a note would
  /// have been announced as "Approved — bedtime still applies", reporting a failure as a
  /// grant. Unreachable in practice and one call site away from being reachable, which is
  /// this file's whole subject.
  final String? curfewNote;

  /// The grant, and anything that PC said about it.
  const ActionResult.granted({this.curfewNote})
    : outcome = ActionOutcome.granted;

  /// Every other outcome. Cannot carry a note, because nothing else granted anything.
  const ActionResult.plain(this.outcome) : curfewNote = null;
}

/// Carry out a tapped action. Pure of plugin calls so it can be driven in a test.
Future<ActionResult> performAction({
  required String? actionId,
  required String? requestId,
  Future<BackgroundSession?> Function() open = openBackgroundSession,
  SeenRequestStore seen = const SecureSeenRequestStore(),
}) async {
  if (requestId == null || requestId.isEmpty) {
    return const ActionResult.plain(ActionOutcome.failed);
  }
  if (actionId != approveActionId && actionId != denyActionId) {
    return const ActionResult.plain(ActionOutcome.failed);
  }

  BackgroundSession? session;
  try {
    session = await open();
    if (session == null) {
      return const ActionResult.plain(ActionOutcome.notPaired);
    }

    // Both return **false** rather than throwing when the request was already resolved:
    // nestwatch answers 400 under its mutex, and `_resolveTimeRequest` turns that into a
    // value before `_requireOk` ever sees it. Checked in the client rather than assumed —
    // a first draft of this file caught a `NestwatchFailure.alreadyResolved` that these
    // two calls cannot raise, which would have reported every race as a hard failure and
    // told the parent nothing happened when something had.
    //
    // The race matters more here than in the app: a notification can be hours old, and
    // the browser or another phone may have answered already.
    final decision = actionId == approveActionId
        ? await session.client.approveTimeRequest(requestId)
        : await session.client.denyTimeRequest(requestId);
    if (!decision.acted) {
      return const ActionResult.plain(ActionOutcome.alreadyResolved);
    }
    return actionId == approveActionId
        ? ActionResult.granted(curfewNote: decision.curfewNote)
        : const ActionResult.plain(ActionOutcome.denied);
  } on Object {
    // Unreachable, lapsed, refused, or a key store that would not open. Everything rather
    // than [NestwatchException] alone, because nobody is watching this isolate: whatever
    // gets past here is an answer lost without a word.
    //
    // Forget that this request was ever announced, so the next poll offers it again.
    // Without this the parent is told once that their answer failed and then never
    // prompted about that request again: `pollOnce` announces only ids missing from the
    // seen set, and a request that is still pending stays in it. The notification saying
    // "open the app and answer there" would become the only trace of a child still
    // waiting — which is a worse silence than the one this whole feature was built to
    // remove.
    await forgetSeen(requestId, seen);
    return const ActionResult.plain(ActionOutcome.failed);
  } finally {
    session?.client.close();
  }
}

/// The entry point Android calls in its own isolate.
///
/// `vm:entry-point` keeps it from being tree-shaken: nothing in Dart references it, so
/// without the annotation a release build would drop the function Android is holding a
/// handle to — and the failure would be a button that does nothing, silently.
@pragma('vm:entry-point')
void onNotificationAction(NotificationResponse response) {
  // **Only an action tap does anything.**
  //
  // The same callback receives all three kinds, and the first version of this file
  // handled them alike — so tapping the notification *body* to open the app, or simply
  // swiping it away, fell through to "unknown action" and posted a notification saying
  // the answer had not gone through. For an answer the parent never gave.
  //
  // That is worse than the problem this feature exists to solve: it manufactures alarm
  // out of the two most ordinary gestures there are. Found by reading the response type
  // rather than by any test, because every test here supplied an actionId.
  if (!isActionTap(response.notificationResponseType)) return;
  unawaited(
    _handleAndReport(actionId: response.actionId, requestId: response.payload),
  );
}

/// Whether a response should be acted on at all. Separated so the rule is testable
/// without a plugin — the bug above was in this decision, not in the work that follows.
bool isActionTap(NotificationResponseType type) =>
    type == NotificationResponseType.selectedNotificationAction;

Future<void> _handleAndReport({
  required String? actionId,
  required String? requestId,
}) async {
  await initNotifications();
  final result = await performAction(actionId: actionId, requestId: requestId);
  final report = answerReport(result);
  if (report != null) {
    await notifyAboutAnswer(
      requestId ?? '',
      title: report.title,
      message: report.message,
    );
  }
}

/// What to put in front of the parent about the answer they just gave, or null when the
/// notification simply vanishing was the whole truth.
///
/// Two different things can need saying and only one of them is a failure, which is why
/// this sits above [actionFailureMessage] rather than inside it. The grant that cannot
/// beat bedtime **succeeded** — the minutes really were added — so reporting it under
/// *"not confirmed"* would trade one false belief for another.
///
/// The note is passed through **verbatim**. nestwatch computes it against the clock its
/// own enforcer uses, and a phone that rewrote it into its own words would be re-deriving
/// the one thing it is not in a position to know.
({String title, String message})? answerReport(ActionResult result) {
  // Checked before the outcome, and the constructors are what make that safe: only
  // `ActionResult.granted` can carry a note, and `actionFailureMessage` maps `granted` to
  // silence. This ordering used to rest on every call site remembering the rule.
  final note = result.curfewNote;
  if (note != null) {
    return (title: 'Approved — bedtime still applies', message: note);
  }
  final complaint = actionFailureMessage(result.outcome);
  if (complaint == null) return null;
  return (title: 'Your answer was not confirmed', message: complaint);
}

/// What to tell the parent, or null when the notification vanishing was the truth.
///
/// [ActionOutcome.alreadyResolved] says nothing on purpose: the request *is* resolved,
/// which is what the parent wanted, and explaining a race they never saw would be noise.
///
/// [ActionOutcome.failed] does not say that nothing changed. A reply can be lost after
/// that PC has already acted, and this phone cannot tell the two apart.
String? actionFailureMessage(ActionOutcome outcome) => switch (outcome) {
  ActionOutcome.granted || ActionOutcome.denied => null,
  ActionOutcome.alreadyResolved => null,
  ActionOutcome.notPaired =>
    'That answer did not go through — this phone is no longer signed in to that PC. '
        'Open Nestwatch to sign in again.',
  ActionOutcome.failed =>
    'That PC did not confirm your answer, so it may not have counted. If you are away '
        'from home Nestwatch cannot reach it — open the app while on your home Wi-Fi '
        'and check there.',
};

/// Drop one id from the seen set, so the next poll announces it again.
///
/// Best-effort on purpose: this runs while something has already gone wrong, and a
/// failure to read the Keystore here must not replace the parent's "that did not go
/// through" notification with nothing at all.
Future<void> forgetSeen(String requestId, SeenRequestStore store) async {
  try {
    final held = await store.load();
    if (!held.contains(requestId)) return;
    await store.save(held.difference({requestId}));
  } on Object {
    // Swallowed deliberately. The complaint notification is the load-bearing part.
  }
}
