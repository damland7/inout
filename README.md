# InOut — CS310 Group 8

InOut is the CS310 Group 8 Flutter calorie tracker. It tracks meals, workouts, a daily goal, and a seven-day history.

## Run the current app

Flutter **3.47.8 stable** and Dart **3.13.7** were used for this branch. Install the Flutter SDK and the Android SDK or Xcode, then run:

```sh
flutter pub get
flutterfire configure
flutter run
```

`flutterfire configure` must target the team's Firebase project and generate the local Firebase options for Android or iOS. Sign in to use account data. For a UI-only preview without Firebase, run `flutter run -t lib/main_preview.dart`. Run `flutter analyze --no-pub` and `flutter test --no-pub` after dependency setup.

For an Android presentation on a machine that does not have the team's private
Firebase files, run the complete in-memory presentation build:

```sh
flutter run -d <android-device-id> -t lib/main_presentation.dart
```

This target uses the production Home, meal, food, workout, History, Profile and
Appearance screens. Meal/workout/profile changes last for the current run and
appearance is persisted with SharedPreferences. It is a presentation fallback,
not evidence of a live Firebase connection; use `lib/main.dart` after
`flutterfire configure` to demonstrate Firebase Authentication and Firestore.

History uses the signed-in account's `users/{uid}/meals` and `users/{uid}/workouts` records, the current profile goal, and the last seven local calendar days ending today.

## Authoritative design and ownership

Use the 18-page CS310_Group8_Step2.1.pdf, dated 8 November 2026, especially page 18.
The older 15-screen social design is superseded.

| Member | Screens | Shared work |
| --- | --- | --- |
| Hüseyin Vakkasoğlu | S01 Login, S02 Sign Up, S03 Forgot Password, S04 Goal Setup | Models, placeholder data, state, form widgets |
| Damla Kandemir | S05 Home, S07 Add/Edit Meal | Setup, README, bottom navigation/+ menu, display widgets |
| Berre Özçanak | S06 Food List, S08 Add/Edit Workout, S12 Appearance | Theme/Inter/logo, calculations/validation, History chart |
| Bedirhan Ceylan | S09 History, S10 Profile, S11 Edit Profile | Routes/placeholders, responsive testing, final PDF/screenshots/submission coordination |

## Implemented here

- S09 History: last seven calendar days, average metrics, newest-first day rows, selected-day Home navigation, empty state and Food List action.
- S10 Profile: initials/name/email/goal/theme/member-since, Edit/Appearance routes, password-reset demo dialog, About and confirmed logout clearing the private back stack.
- S11 Edit Profile: name/goal form, read-only email, injected inline validation, shared-state save, snackbar and discard/keep-editing handling.
- All 12 route names, typed form arguments and placeholders for teammates.
- Contracts for state/calculation/validation/theme/chart integration.
- Own-screen tests and commit-review tooling.

The production models/state/forms implementation belongs to Hüseyin; production calculations/validators/theme/chart belong to Berre. `lib/preview/` contains isolated temporary adapters to run this package. The chart slot and bottom navigation/Home shell are deliberate placeholders. Berre supplies the real chart and Damla supplies the real shell. Other owners' screens and shared implementations are not complete in this branch.

## Run the own-screen preview

SDK used: **Flutter 3.47.8 stable / Dart 3.13.7**.
Dart package identifier: inout_app; display name: InOut.

```sh
flutter pub get
flutter run
flutter run --dart-define=PREVIEW_SCREEN=profile
```

Default opens History; the second command opens Profile and its Edit flow.
For Android/iOS, select an installed emulator/simulator using flutter devices and flutter run -d DEVICE_ID.
Generated platform scaffolding is included to run this isolated package; Damla remains the final project-setup owner.
No Firebase, real authentication or email delivery is implemented in Step 2.2.

## Step 3 Firebase (H1)

`lib/main.dart` starts Firebase, registers the session providers and opens a splash until the auth session is known, then Log In (signed out) or Home (after the account's data has arrived). The repo holds no Firebase config: someone with access to the InOut Firebase project runs `flutterfire configure` for Android and iOS first. Without it the app shows "Firebase is not configured". `lib/main_account.dart` and `lib/main_preview.dart` still run without Firebase.

Shared data contract (`lib/data/firestore_schema.dart`): `users/{uid}`, `users/{uid}/meals/{id}`, `users/{uid}/workouts/{id}`. Days are stored as `yyyy-MM-dd` of the device's local calendar day. Screens keep reading the typed shared state; Firestore calls live in `lib/data/`.

### Account flow (H2)

S01–S04 call `AccountService` (`lib/data/account_service.dart`), registered with Provider by `InOutRoot`: `logIn`, `signUp`, `sendPasswordReset` and `completeGoalSetup` return `null` on success or an `AccountFailure` shown in the form. With Firebase the auth gate decides the next screen: signed in without `users/{uid}` opens S04 (also after a restart), and S04 creates the profile with B1's `createProfileIfAbsent`, so a retry never overwrites the goal or creation day. Log out goes through `state.logOut()`, which signs out of Firebase; Log In is then the only route. Without the provider (previews, `main_account.dart`, Step 2 tests) the screens use `DemoAccountService`.

### Firestore rules (H3)

`firestore.rules` limits `users/{uid}` and its `meals` and `workouts` subcollections to the signed-in owner (`request.auth.uid == uid`) for every read and write. The profile is created once with exactly `name`, `email`, `dailyGoalKcal`, `createdDay`, and later edits may change only `name` and `dailyGoalKcal` (B2). Entries must match the D2/R2 codecs (bounds from `InOutValidators`, `yyyy-MM-dd` day, `addedAt` kept on edit). `foodCatalog/{id}` is readable by any signed-in account and closed to client writes; seed it from the console or the Admin SDK. Everything else is denied.

Permission tests run on the local emulator only, for the emulator-only project `demo-inout` (needs Node 20+ and Java 21+):

```sh
cd firestore_rules_test
npm install
npm test
```

Deploying the rules to the real project needs its project id: `firebase deploy --only firestore:rules --project <project-id>`.

## Shared interfaces

Read [docs/step2_contract.md](docs/step2_contract.md) and `lib/shared/contracts.dart` before integration.
- AppScope.of(context) -> AppServices.
- AppState: profile/logs/today/selectedDate/activeTab and mutations.
- AppCalculations: per-serving meals, user-entered workout burn and seven-day history.
- AppValidators: PDF rules; goal 1200..5000, signup password >=6.
- HistoryChartBuilder: chronological seven days and current goal.
- InOutApp accepts featureRoutes, homeBuilder and themeBuilder.
- Damla's shell consumes state.activeTab and reuses HistoryScreen/ProfileScreen.
- Theme colours/styles are read through Theme.of; production Inter/assets are Berre's task.

Remaining = Goal - Eaten + Burned. No BMR, MET, macros, social feed or Monday-Sunday weekly summary.

## Verify

```sh
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze --no-pub
flutter test --no-pub
python3 -m unittest discover -s test_tools -v
flutter build bundle --debug --no-pub
```

See [docs/verification.md](docs/verification.md) for recorded evidence and pending checks. [docs/d3_home_balance.md](docs/d3_home_balance.md) records the Home balance check and its open Android items. A bundle build/headless widget test is not an Android/iOS simulator run.

## Commits and push review

Eight meaningful task commits per member are the coordination target, not a grading quota. At final team review the largest and smallest actual member counts should differ by at most one. Never create empty/backdated/artificial commits.

The current package is on local branch `feature/bedirhan-history-profile`; it has not been published, and `main` is unchanged. Local commits are reviewed one at a time. Push still requires showing the actual commit list and receiving explicit approval.

```sh
git config core.hooksPath .githooks
python3 scripts/push_review.py --local --base origin/main
```

Before push, show real authors/count/branch/SHA/diff/tests and obtain owner approval.
--local uses cached refs and does not approve a push.
--record fetches current refs, requires a clean worktree, runs Flutter analysis/tests and asks for exact typed approval. Each checkout must install the hook. Never bypass it.

Teammates branch from the coordinator's published starting commit after its remote branch and SHA are verified. Until then, do not assume this local feature branch exists remotely. Author and committer must match each member's actual GitHub account; no automatic co-author trailer.

## Submission

[docs/submission_checklist.md](docs/submission_checklist.md) tracks the final group deliverable.
The final PDF is prepared after the three teammates' screens, chart/theme/assets and shared implementations are integrated.
Follow the syllabus's contribution and AI-use rules; every member must understand and explain submitted work.

### Step 3 profile handoff (B1)

Use the signed-in Firebase UID from AuthSession as the document ID under
`users/{uid}`. H2 initializes the profile once the user supplies a valid goal.
B2 observes the same typed stream as H1 and edits only the name and daily goal.

```dart
await repository.createProfileIfAbsent(uid, initialProfile); // H2, safe to retry
final profileChanges = repository.watchProfile(uid); // Stream<AccountProfile?>
await repository.updateProfile(uid, name: 'Ada K', dailyGoalKcal: 1900); // B2
```

The document stores name and email as strings, dailyGoalKcal as an integer
(1200–5000), and the model's createdAt as createdDay (local yyyy-MM-dd).
An edit requires an existing document and preserves email, creation day and
any other fields. Theme and accent remain device preferences.
