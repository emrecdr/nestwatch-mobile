# Changelog

Notable changes to the nestwatch phone app. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[docs/VERSIONING.md](docs/VERSIONING.md).

Nothing has been released yet, so everything is still under `[Unreleased]`. See
`docs/VERSIONING.md` for why the version is `0.x`.

## [Unreleased]

### Added

- **Signed-in devices, and signing one out.** nestwatch 0.7.0 added a per-device revoke so a
  parent does not have to rotate the password and re-pair everything to clear one phone —
  "the expensive remedy is one people postpone, which is the worst property a revocation
  lever can have". This app announced itself to that card in an earlier commit and could not
  read it. Now it can, from the identity dialog beside *Privacy* and *Forget this PC*, which
  is where the other "what does this PC trust, and can I take it back" controls already live.
  Not a fifth tab: a parent opens the app to answer a request, not to audit devices.
  <br>**The shapes were captured, not inferred.** A v0.7.0 built out of `git archive v0.7.0`
  — a published tree, not the sibling working copy — was installed into a throwaway data
  directory and run on loopback; three sessions were signed in under different `User-Agent`
  headers and revoked one at a time. That produced the row shape, `was_current: false` for
  another device, `404 {"error":"no such signed-in device"}` for a handle used twice, and
  `was_current: true` for this one followed by a `401` on the very next request.
  <br>That last pair settled the design question by measurement. Revoking yourself is allowed
  deliberately — refusing "would mean the one device a parent is definitely holding is the
  one they cannot clear" — so the screen allows it, says plainly that the consequence lands
  here, and then hands back to the password prompt exactly as a lapsed sign-in does, because
  that is what it now is. A 404 is treated as a race rather than a fault: handles are salted
  **per server process**, so a list held across a restart of that PC is entirely stale and
  every row in it answers 404. Nothing is cached and no handle is persisted.
  <br>*Last seen* is rendered a week at a time, and that is not vagueness. nestwatch derives
  it as `expires - SESSION_IDLE_DAYS`, and the sliding expiry only saves every five days, so
  the number cannot support a day; their comment sets the ceiling at "'Active this week' is
  what the card can honestly say". `lastSeenPhrase` is deliberately not `ago`, a mutation
  holds them apart, and a test asserts they disagree — printing "3 d ago" off that figure
  would be the `used_mins: 0` failure in a new costume.
- **"Later bedtime tonight", where the sentence that names it already was.** After an
  approve, `curfew_note` can arrive saying bedtime will swallow the minutes just granted,
  and it ends by telling the parent to *"Use \"Later bedtime tonight\" on the Curfew card to
  move bedtime itself."* Every word of that was true and none of it was reachable: there is
  no Curfew card on a phone, so the app was giving a parent a correct instruction and
  pointing them at a device they may not be near.
  <br>The control now sits directly under the note, labelled with those exact four words —
  held as one constant and asserted against a `curfew_note` captured off the wire, so a
  rewording upstream breaks a test here rather than leaving somebody hunting for a button.
  It offers 15/30/60 rather than a typed number, because the endpoint validates against
  `MAX_REQUEST_MINUTES` and `limits.json` still does not publish it; presets sit well inside
  any plausible cap and need no copy of a constant that lives in nestwatch's Rust.
  <br>Reachable **only** from the note, deliberately — a button offering to move bedtime
  with nothing beside it explaining why would be a Curfew card, which §5 kept in the browser.
  The reply's `budget_note` is shown, and that is the reason this is safe to offer at all:
  nestwatch wrote that field because this endpoint shipped "with the opposite hole" from
  `curfew_note`, where a parent whose child has no screen time left pushes bedtime back, is
  told it worked, and watches the PC lock anyway. `M24` is rewritten to the two cross-repo
  items that remain.
- **Lock that PC's screen, from the phone.** The first control endpoint this app calls, and
  the only one on nestwatch's list it takes. `PLAN.md` §5 keeps *configuration* in the
  browser — rules, routines, curfew, policy — because it is done rarely, at a desk. Locking
  is not configuration; it is a single act whose whole point is that the parent is
  somewhere else, which is the same test the time-codes screen was admitted on.
  <br>Shutdown, and killing a process, fail that test in the other direction: a shutdown
  discards whatever the child had open and cannot be taken back from here, and a kill needs
  a process list to choose from, which is a screen. Locking interrupts without destroying
  anything — the child's own password brings the session back with their work intact — so
  it is the one control a phone can offer without also needing a way to undo it. That is
  also why it sits below a divider rather than beside "One frame": those two read, this one
  reaches into the child's session.
  <br>Behind a confirmation, because there is no undo on this side. nestwatch publishes no
  "unlock", deliberately — a machine is unlocked by the person sitting at it. A 500 names
  the likely cause rather than hedging: the first thing that can fail is finding an
  interactive session to lock, so the sentence says nobody is signed in and that the PC is
  therefore already showing its sign-in screen, instead of reporting a fault that is not
  there. `test/lock_screen_test.dart` is this suite's first widget test to drive a real
  request through a screen, and it exists for the cancel path.
- **A tripwire tying what this app stores to what the privacy screen says it stores.**
  `store_requirements_test.dart` counts the Keystore keys under `lib/` and the bullets on
  the privacy screen and fails when they disagree, and separately checks that the sentence
  which counts them says the same number. It cannot judge whether the words are honest;
  what it makes impossible is adding a key in silence. See Fixed, below, for why.

- Pairing by QR code and by trust-on-first-use, both ending pinned to the PC's certificate.
- Certificate pinning through `HttpOverrides.global`, with the pin as the sole authority:
  a fingerprint match admits the connection and nothing else is consulted.
- Time requests, time codes, usage and screenshots, each behind the pinned client.
- Server-sent events (`GET /api/events`), so a change made elsewhere is reflected without
  polling.
- Notification actions that approve or deny a time request from the notification itself.
- Background polling on a 15-minute floor — WorkManager's minimum, and promising less
  would be promising something the platform declines to keep.
- Certificate-expiry warning, because a pinned phone keeps working against a lapsed
  certificate while the browser dashboard hard-fails, so the phone is the only client left
  able to explain.
- An iOS build, with notification categories, the local-network usage description, and
  `BGTaskScheduler` identifiers.
- `FLAG_SECURE` on Android, keeping the child's screen out of the recents thumbnail.
- First rendering tests for the UI layer (`test/screen_render_test.dart`).
- **The usage screen says which routine is running.** nestwatch 0.6.0 sends
  `active_routine` — the name of the scheduled routine whose settings are in force, or null
  when the base rules are. Without it the budget can change at 16:00 with nothing on screen
  accounting for it, which is a defect this app had and could not have found by itself: the
  number was correct and unexplained. Their reason for sending it is quoted where it is
  read, because it applies more to a phone than to the dashboard — the phone is where a
  parent looks when something seems wrong.
- **"Refused today", on the evenings there is anything to say.** That PC declines several
  things a day and gets them right — a clock moved to shift the day boundary, a second
  midnight rollover, a shutdown cancelled with `shutdown /a` — and every one of those went
  to a log inside an ACL-hardened folder needing an Administrator console on the child's
  PC. The record existed exactly where a parent checking from their phone could not reach
  it. It is counts, never a list: all three are things a child can repeat on a timer, and a
  row per occurrence would hand the person being limited a way to rotate the history out.
  <br>Hidden entirely when the total is zero, which is nearly every evening — a section
  reading "0, 0, 0" is one that stops being read, and this has to still be noticeable on
  the evening it is not zero. The wording is copied from the dashboard rather than invented,
  so one event has one name across both surfaces, and `refusal_lines_test.dart` holds the
  constraint that makes the card safe to show the child as well: it states what the tool
  did, never what anyone meant by it. A family that genuinely crossed a time zone produces
  the same counts as a clock moved on purpose, and nothing here pretends to tell them apart.

- **This phone now says which app it is, so it can be told apart before it is signed out.**
  nestwatch 0.7.0 added a *Signed-in devices* card: every session the PC holds, each with
  its own Sign out. It fills each row from the `User-Agent` of the request that signed in,
  read once at pairing. This app sent none, so `dart:io` supplied `Dart/3.12 (dart:io)` —
  captured off the wire rather than read off the SDK — and the row named no product, said
  nothing about a phone, and *changed identity* whenever the app was rebuilt against a
  newer Dart. It now announces `nestwatch-mobile/<version> (android|ios)`, and
  `tool/check_version.sh` holds that version to `pubspec.yaml` so the row cannot name a
  build this is not. Their release notes say why it matters: revoking the wrong device is
  the mistake worth guarding against.

### Fixed

- **Approve and Deny on an Android notification did nothing.** The plugin delivers a press to a
  receiver the app has to declare, and this app did not declare it. The notification went away,
  that PC was never asked, and nothing said so. It is declared now, and a press that starts the
  app is carried out once the app is running. If Android rebuilds the app's screen later from
  that same press, the answer is not sent again.
- **A PC that is asleep left the app on a spinner with no way out.** A PC that refused the
  connection was already reported. One that accepted it and never replied, dropped it, or
  stopped partway through a reply raised an error nothing caught: the start screen stayed on
  *Reaching…*, the tabs offered no *Try again*, and an answer from the notification was lost
  without a word. All of them now read as a PC that did not answer. A request the app gives up
  on is also taken back, so an approval cannot arrive after the parent was told it had failed.
- **The notifications switch said On when nothing was checking.** It showed whether Android
  allows notifications, which stays true after a parent turns the check off. It now shows On
  only when notifications are allowed and the check is scheduled.
- **A failed answer from the notification claimed that nothing had changed on that PC.** When
  only the reply is lost, that PC has already acted. The message now says that the answer was
  not confirmed, and where to check.
- **The "sign in again" notice could only be taken down by the one thing that could not
  run.** It is raised by the background poll when that PC rejects the session, and it was
  lowered by the background poll and by nothing else — but `pollOnce` reaches `lower()`
  only *after* a request has succeeded, and a request cannot succeed while the session is
  the broken thing. So a parent who opened the app from the launcher and signed in was left
  with "Sign in to nestwatch again" on the shade, telling them to do a thing they had just
  done; and `unpair()` left it standing, pointing at a PC this app had been told to forget.
  <br>`PairingController` now takes a `withdrawSignInNotice` capability, in the same shape
  and for the same reason as `forgetAnnounced`: naming what is needed rather than who
  provides it keeps `flutter_secure_storage` and `flutter_local_notifications` out of the
  part of this app that decides what to trust and has to run under a plain `dart run`. Four
  harnesses stopped compiling the moment the parameter was made required, which is what
  they are for. It fires on connection and on unpair, never on a scope refusal — an
  integration pairing signs in and still cannot read time requests, so the notice is still
  true.
- **A notice the parent swiped away was never given again.** The record was a bare bit, so
  "already told" was permanent until a poll succeeded — which, again, it could not. The
  anti-nagging argument was always right about fifteen minutes and was never an argument
  for *once, ever*. The store now keeps a time and the notice repeats at most once a day,
  and a clock that has moved **backwards** re-announces rather than going quiet: elapsed
  time is negative there, and `elapsed < renotifyAfter` is true of every negative duration,
  so the naive comparison would have gone silent for as long as the clock stayed behind.
- **The privacy screen listed three stored items when there were four, and "Forget this PC"
  deleted three.** `SecureSignInNotice` added a Keystore key one cycle ago and nothing —
  not the screen, not `unpair()`, not any test — learned about it. That is a false statement
  about data handling in the document Play requires to be truthful, and it is the *second*
  time this list has drifted; `unpair`'s own comment records the first. Both halves are
  fixed, and the tripwire above is there because twice is a pattern and a pattern is not
  fixed by being more careful.
- **A request replaced on the notification shade buzzed a second time.** Everything here is
  posted under an id that makes a repeat a replacement, and three paths produce one: the
  poll announcing before it records, WorkManager re-running a task, and — the one that is
  not a rare crash — the fifteen-minute tier and the "watch now" service polling the same
  PC from two isolates against one store with no lock between load and save. `onlyAlertOnce`
  now covers every alerting notification, asserted over a list rather than one at a time. It
  does not silence anything the parent has dismissed: Android skips the sound only while the
  notification is already showing. The remaining overlap is filed as `M29`, including why
  suspending one tier while the other runs was rejected.

### Changed

- **Approve on a notification opens the app, so the phone has to be unlocked first.** It was
  meant to act from the lock screen, which would have let a child holding a parent's locked
  phone give themselves time. *Deny* still works without unlocking.
- **The Requests tab says what approving gives.** From nestwatch 0.14.0 an app's own limit
  warns the child before it closes the app, and that warning ends with the link to the ask
  page. Approving the request it leads to adds the minutes to the whole PC's day, not to
  that app, which still closes at its own limit. The dashboard says so under its requests;
  the phone said nothing. The sentence now stands above the first request, and names the
  dashboard's *More today* as the control that does give one app or group more. It is not
  shown when nothing is waiting.
- **Tested against nestwatch 0.14.1.** `testedAgainst` moved from 0.12.1 because the 0.14.1
  tag produces every file in `test/golden/`, which `tool/check_golden.sh` reads out of that
  tag. No golden file changed. One addition is outside what they can show: since 0.13.0 an
  app or group row carries `extra_mins` on a day its limit was raised, and only then. This
  app does not read it, and the row's `limit_mins` already includes the raise.
- **`flutter_local_notifications` 23 and `mobile_scanner` 7.5.1, on Android Gradle plugin
  9.1.1 and Gradle 9.3.1.** No Dart in this app changed: 23 only adds options it does not use.
  What 23 does change is the build, because it brings in `androidx.core` 1.19, which refuses
  an older Android Gradle plugin, and that plugin needs the newer Gradle.
  <br>On Android 14 and later, a notification that opens the app no longer lends it the right
  to start screens from the background. Neither *Approve* nor *Deny* relies on that right. The
  scanner update fixes crashes on Android
  when the camera is started, or stopped right after it was started, and a scan that could
  stall for good while the preview kept running. Neither package's permissions changed.
- **The renewal threshold comes from `limits.json`**, published there as `renew_warn_days`
  since nestwatch 0.12.1. `models_golden_test.dart` holds this app's renewal warning to it, and
  `tool/check_golden.sh` no longer reads nestwatch's `src/cert.rs` with a `sed` to check it.
  The line naming a routine in force on the usage tab gained its first test, both ways.
- **The minimum iOS is 15.0, up from 14.0.** Flutter 3.47 lifts the SDK's own floor from 13
  to 15, so this had to move before that upgrade rather than during it — and it moved now
  because this app has never been released, which is the only moment dropping a supported OS
  version costs nobody anything. `test/ios_config_test.dart` holds it, and holds the part
  that actually goes wrong: the Xcode project states the number once per *build
  configuration*, three copies with nothing keeping them in step, and somebody raising it in
  the Xcode UI changes whichever one happens to be selected. Two agreeing and one not is a
  floor that depends on which configuration built the artifact. Both halves were watched to
  fail before being trusted. It carries no mutation, because `tool/mutate.sh` snapshots and
  restores `lib/` only — a mutation aimed at `ios/` would apply and never be put back, and
  that constraint is now written into the script for the next source-reading test.

- **`tool/check_golden.sh` checks the release its goldens claim to come from (`M27`, closed).**
  It compared nestwatch's `Cargo.toml` version against `ContractCheck.testedAgainst` and
  called that a check. Both name *the last release*, so they agree however far `main` has
  moved past the tag — one fact held against itself. It missed exactly that for three days
  in September: goldens vendored from `origin/main` past `v0.6.0`, carrying the unreleased
  `scope` work, paired with `testedAgainst = 0.6.0`. Both defensible, the checker agreed, CI
  green, and together they described a nestwatch that has never existed as a release.
  <br>It now asks the question neither number can: it reads the goldens out of the
  `v<testedAgainst>` tag and diffs them against the vendored copies. Silent on every
  ordinary day — being past a tag is the normal state of a development cycle, and warning
  about that would be the noise `M25` argues against — and loud at the one moment
  `testedAgainst` starts naming a release these files do not describe. A tag that is not in
  the checkout reads as UNREADABLE rather than agreement. Proven by reproducing the original
  failure: setting `testedAgainst` back to `0.6.0` names the two session goldens as
  differing from that release, which is precisely the `scope` key they gained afterwards.
- **And an inconsistency that fix exposed one branch away.** An *untracked* golden on the
  sibling side was already reported as "not published yet" rather than counted, because
  failing would red a gate over somebody else having an editor open. A *modified* one was
  still counted as drift — the same argument reaching the opposite verdict two branches
  apart. Both are now measured against what is **pushed**: a file that differs only in that
  working tree is shown as `UNCOMMITTED`, with its diff, and not counted. A vendored file
  that genuinely differs from the pushed copy is still `DRIFTED` and still exits 1, watched
  to prove it.
- **`tool/check_golden.sh` can tell an unpublished golden from a missing one.** It globs a
  *directory* on the sibling checkout, so a file sitting there uncommitted was compared as
  though nestwatch had published it. Found by the script itself on 2026-09-06: it reported
  `1 of 12 drifted` and exited 1 because `session-integration.json` was untracked over
  there. Its existing unpushed-work warning stayed correctly silent — that one asks whether
  `HEAD` has been pushed, and `HEAD` *was* `origin/main`; what it cannot see is the working
  tree sitting on top. Acting on that report means vendoring a golden no released nestwatch
  sends, which is precisely the failure the warning was written to prevent, reached through
  the one path it did not cover.
  <br>It now warns when the sibling's `tests/golden/` is dirty, names the files, and reports
  such a golden as `NOT PUBLISHED` rather than counting it as drift — the same way
  `check_findings.sh` surfaces a cross-repo notification instead of failing on it, because
  failing here reds a gate over somebody else having an editor open. Both controls were run:
  a *published* golden missing from this repo is still `MISSING HERE` and still exits 1, and
  a genuinely drifted one is still `DRIFTED`. Filed as `M31`: when that golden is pushed it
  should be vendored, because `scope_refusal_test.dart` currently builds the integration
  payload by hand.

### Security

- **Every GitHub Actions reference is pinned to a full commit SHA**, with the tag it came
  from kept as a trailing comment — which is what the existing `dependabot.yml` reads to
  move a SHA and its tag together, so that entry gets more valuable rather than needing to
  change. A tag is a mutable pointer: whoever owns an action can move `v4` to different
  code, and
  every workflow naming the tag runs it on the next run with no diff anywhere here —
  `tj-actions/changed-files` (CVE-2025-30066) was compromised exactly that way, and
  `subosito/flutter-action` is third-party. It matters more here than in most repositories
  because this workflow is the only thing that builds the APK a parent installs, and the
  Gradle build already refuses to sign a bundle with the debug key on the grounds that such
  an artifact "looks exactly like a finished one". A repointed tag reaches the same artifact
  one layer up. Dependabot is the other half and was already configured for actions: a
  pinned SHA with nothing updating it is a dependency frozen at whatever was current the day
  somebody pinned it, security fixes included — so that entry gained a note on why it is
  worth more under SHAs than it was under tags, and nothing else about it changed.

- **Signing in now ends on a fixed date, and this app used to meet that in silence.**
  nestwatch 0.7.0 added `SESSION_MAX_DAYS`: a ceiling measured from when a device signed
  in, which activity does not move. Before it, the 30-day window slid forward on every
  request, so a phone polling every fifteen minutes refreshed its own session indefinitely
  and a lapsed sign-in in the background was very nearly impossible. It is now certain, for
  every paired phone, one month after pairing.
  <br>The background poll answered any failure by returning quietly, under a comment that
  named two cases and justified the silence with only one of them — an unreachable PC,
  which is transient, self-heals, and would be worse as a notification every fifteen
  minutes while a parent is at work. That reasoning was right about that case and was
  covering a second one it did not describe. So on day thirty the notifications would have
  stopped, with nothing on any screen and nothing in any log, and the parent's first
  symptom would have been their child's requests no longer arriving — indistinguishable
  from nobody asking, which is the one wrong answer this app must never give.
  <br>A lapsed sign-in now posts a notice, on **its own channel** so that muting time
  requests does not mute it, **once** rather than every round, and it is withdrawn as soon
  as a poll succeeds again. An unreachable PC and a phone off the LAN keep the old silence.
  It says the sign-in has *ended* rather than *expired*, because since 0.7.0 a 401 has four
  causes — the idle window, the new ceiling, a device revoked from that card, and a
  pre-0.7.0 session refused for carrying no scope — and they are indistinguishable on the
  wire. "Expired" is false for the revoked one, and a parent who has just signed this phone
  out themselves should not be told something they know is wrong.

- **"Watch now" kept claiming to watch a PC that had signed it out.** The foreground
  service polls every 60 seconds and stops itself when there is nothing left to watch —
  its own words: *"Unpaired or signed out — watching cannot mean anything. Stop rather than
  leaving a persistent notification claiming to watch nothing."* It could not act on that,
  because "signed out" was only ever detected as *no stored cookie*: a cookie that PC
  **rejected** was swallowed and reported the same as a successful round. So the service
  stayed up, with its persistent notification, watching a server that had signed it out.
  <br>Harmless while sessions renewed themselves indefinitely, and not harmless once
  `SESSION_MAX_DAYS` guaranteed the rejection. A poll now answers whether this phone is
  still *signed in* rather than whether the poll *succeeded* — an unreachable PC still
  answers yes, because being out of the house is not a reason to tear down a session that
  will work again on the walk home.

- **A PC running a nestwatch older than 0.4.0 signed the parent out, in a loop.**
  `/api/events` arrived in 0.4.0, so an older PC answers 404 forever. `ServerEvents`
  correctly treated that as permanent — and reported it through the same `onFatal`
  callback as a lapsed session, which `HomeScreen` had wired to `signOut()`. Because the
  home screen re-mounts and restarts the stream once the password is re-entered, that was
  not one sign-out but a cycle with nothing to end it, against a PC answering every other
  route correctly. The callback is now `onSessionLost` and fires only for a lapsed
  session; a missing endpoint stops the stream and leaves the 60-second poll — which
  exists for exactly this — carrying the screens.
- **Scanning the wrong QR code produced one working tab and three blaming a VPN.** nestwatch
  0.7.0 can mint two kinds of pairing — the parent's, and a bounded one for an integration
  that pushes earned time — and the two links are *byte-identical in form*, because the
  scope is recorded on that PC and never in the URL. Handed the integration one, this app
  paired successfully and then came apart pointing at the wrong thing: an integration
  session may reach `GET /api/usage/today`, so Today showed real figures, while Requests,
  Screen and Codes each got a 403 that this app reported as "turn off your VPN". Turning it
  off would never have helped, and nothing on screen mentioned pairing.
  <br>`GET /session` now reports `scope`, so the app reads it and refuses at pairing time
  with the actual remedy — run `nestwatch pair` and scan that code instead. Every path that
  reaches a connected state passes through one gate rather than three copies of a check,
  because the path most likely to be forgotten is the restore at launch, where the wrong
  pairing arrives already stored and is never scanned again.
  <br>Unrecognised kinds and an explicit-null scope are refused too: on a server that
  reports scopes, silence is a session minted before they existed, which that PC refuses
  anyway. A server too old to send the field at all is exempt — refusing there would lock
  the app out of every PC that has not upgraded, over a field it never claimed to send, and
  `ContractCheck` already says that PC is behind.
- **Two different 403s were reported as the same one.** `require_lan_peer` returns a bare
  status with no body; the scope gate returns `{"error": ...}` naming what the pairing may
  do. The app drained the body and assumed the first, so it could not have told them apart
  even in principle. It reads the body now. Found while checking the first item — and the
  test stub had the same fault, answering `{"error":"forbidden"}` for a LAN refusal, a shape
  no nestwatch has ever sent.
- **A screen reader was told the child's desktop was current when it could be hours old.**
  The screenshot's accessible label was built from a *relative* time — "just now" — computed
  once when the widget last rebuilt. That screen is the only one whose poller can be stopped
  while its content stays up, and `_frameAt` is set immediately before the rebuild, so the
  label always evaluated to "just now" and then nothing recomputed it. The visible line
  said "Frame from 14:32:07" and stayed true; the spoken one did not. Both now come from
  one function and carry the same absolute time, which makes no claim about *now* and so
  has nothing to go stale. It also puts the app back on the usual convention instead of
  inverting it — published guidance is relative for the visible label and absolute for
  assistive technology, and this screen had those the wrong way round.
  <br>Found while checking whether nestwatch 0.6.0's own screen-reader fix applied here. It
  does not: theirs was a live region announcing a counter 61 times a minute, and `liveRegion`
  appears nowhere in this app. The phone had the opposite defect — announced too rarely to
  ever be corrected — reached from the other direction.
- **A grant that bedtime was going to swallow was reported as a plain success.** Screen
  time and bedtime are independent limits on that PC, so approving a time request during a
  curfew window adds minutes the child cannot use. nestwatch says so in `curfew_note` on
  the approve response, and this app discarded the body with `final (response, _)` —
  measured, the string appeared nowhere in this repository. It now reaches the parent: as
  a notice on the requests screen that waits to be dismissed rather than a snackbar that
  times out, and as a second notification when the answer came from a lock screen, where
  the app previously said nothing at all on success. The sentence is passed through
  verbatim; that PC owns the verdict, because it owns the clock the enforcer reads.

### Tooling

- **The screen tests wait for a reply, not for a length of time.** Five files paused for a
  fixed fraction of a second before looking at the screen, and on a busy machine the reply
  came later: a different handful failed each run, with nothing wrong in the app.
  `test/support/pump_until.dart` waits for the answer itself, and for the second read of a
  list after an action. Measured with every reply held back 1.5 s, all of them pass; the
  fixed pauses already failed at 0.4 s. One fixed pause is left, for "nothing was sent",
  which has no moment to wait for.
- Continuous integration (`.github/workflows/ci.yml`): analyze, format, tests, both platform
  builds, the dependency audit, the version check, and the mutation audit.
- The contract job checks out `emrecdr/nestwatch` and runs `tool/check_golden.sh` against it
  on every push — the cross-repo gate had previously needed both checkouts on one machine
  and a person choosing to run it (see `nestwatch#O72`).
- `tool/check_version.sh`, holding `pubspec.yaml`, `CHANGELOG.md` and the git tag together,
  and reporting the contract version separately because it is not this app's.
- `tool/check_findings.sh` now separates a same-file dangling reference (an error here, exit
  1) from a cross-repo one (not decidable here, exit 3) instead of failing on both.
- Three mutations covering the two fixes above, and a re-anchored fourth. The audit
  reported `ANCHOR MISSING` for that one rather than counting it as a pass — which is the
  third outcome earning its keep: `approveTimeRequest` returning a `Decision` turned the
  line it named into a block, and a run that had called it `killed` would have been lying.
- `tool/mutate.sh` says at the top not to edit `lib/` while it runs. `restore` replaces the
  whole tree rather than the mutated file, so an edit made mid-run is silently reverted from
  a snapshot taken before it — including in files the script never mutates. Found by losing
  one.
- **`tool/mutate.sh` repeats survivors at the end**, so a caller that pipes it through
  `tail` still learns *which* mutation survived. A run reported `survived=1` with the name
  already scrolled past, and identifying it meant re-running four mutations by hand. The
  obvious fix — piping through `grep` — is worse than it looks on this machine, where a
  bare top-level `grep` gets rewritten and turned an entire audit's output into
  `error: unknown option '-G'`. A summary the script prints itself needs no filter at the
  call site. Guarded for bash 3.2, where `${arr[@]}` on an empty array is an unbound
  variable under `set -u`, and watched to fire in both the empty and non-empty case.
  <br>Found by breaking it: that change was made *while an audit was running*, which the
  file's own header warns against because bash reads a script incrementally. The run died
  on a variable declared in a line it had already passed. The `trap` restored `lib/` intact,
  which is the half that mattered.
- **The mutation audit caught a comment arguing for something no test defended — mine.**
  `Refusals.total` is taken as nestwatch sends it rather than re-added from the three parts,
  and a doc comment said so at length. Replacing it with a local sum **survived**: the test
  making that argument built a `Refusals` by hand, so it exercised the rendering and never
  once went through `fromJson`, which is where the decision lives. The parts and the total
  agree in today's payload, so nothing else noticed. The replacement test parses JSON whose
  total exceeds the parts — not a hypothetical server but the next one, since the whole
  reason the field is sent is the day a fourth kind of refusal is counted and only the sum
  moves.
- The first wire coverage of a **mutating** response. All nine golden files are `GET`
  payloads on both sides of the contract, which is how a field on the approve reply went
  unread with every gate green; the approve and deny bodies are now stubbed from shapes
  captured off a live 0.5.1 on 2026-09-02.

### Verified

- The pin refuses a wrong certificate **before any body is sent** — observed as 0
  application bytes at a byte-counting sink, against a control that saw 255 bytes with the
  marker header once the sink's own certificate was pinned.
- ATS does not govern `dart:io`, settled inside a running iOS app rather than from
  documentation.
- Alignment with nestwatch **0.7.0**: nine golden files byte-identical, 11 contract checks,
  and all eight live harnesses green as of 0.5.1. `testedAgainst` moved to `0.7.0` **with**
  the files, which is the rule that constant exists under.
  <br>**This entry said `0.6.0`, and the goldens it described were never in a 0.6.0.** They
  were taken from `git archive origin/main` — correctly, because that is the tree CI clones
  and the sibling working tree was three commits past it. But `origin/main` was then *past
  the v0.6.0 tag*, carrying the unreleased `scope` work, while `testedAgainst` was set from
  `Cargo.toml`, which holds the last **released** version throughout development. So the
  constant named 0.6.0 and the files came from something later, and `tool/check_golden.sh`
  compared the two and agreed — it was comparing a version to itself. Checked against the
  tags rather than inferred: `git show v0.6.0:tests/golden/session-signed-in.json` has no
  `scope` key at all; `v0.7.0` has it. Every comment in this repo dating scopes to 0.6.0 was
  wrong for the same reason and has been corrected. The behaviour was not: `scopeRefusal`
  reads the key's *presence* and never the version, which is why nothing was mis-decided —
  and that is only true because a surviving mutation forced it off the version in the first
  place. See M27.
- **`curfew_note` observed on the wire, with a control.** A dev nestwatch 0.5.1 was
  installed on a throwaway port on 2026-09-02, a request submitted through `POST
  /time-request` and approved twice. With bedtime off the reply was
  `{"curfew_note":null,"minutes":30,"ok":true}`; with a curfew window covering the current
  time, the same call returned the sentence. The control matters as much as the test — a
  reader that cannot tell `null` from a string would satisfy one and warn on every grant.
  <br>The first attempt measured nothing: a `wire_sink.py` left listening on the intended
  port by an earlier harness run answered `ok` to every path, and my server had bound the
  wildcard address and lost to the more specific bind. "ok" reads like success, which is why
  the run was repeated on a port checked to be free and against `/session` returning a real
  `{"authenticated":false,"version":"0.5.1"}` before anything was concluded.

### Known gaps

Tracked in [docs/OPEN-FINDINGS.md](docs/OPEN-FINDINGS.md). The ones between here and a
store release are `M7` (Play Console paperwork), `M15` (iOS local-network privacy, unproven
on hardware) and `M12` (no screen-reader map of any screen).

[Unreleased]: https://github.com/emrecdr/nestwatch-mobile/commits/main
