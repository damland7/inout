# Step 5.4 QA and app identity

Damla Kandemir · CS310 Group 8 · InOut 1.0.0+1

The sweep started from `main` at `1e69ad8`. The team SDK was Flutter 3.47.8 / Dart 3.13.7. Both platform display names are InOut, the Android main manifest declares internet access, and the ignore rules cover APKs and signing files. Android and iOS launcher assets are generated from `assets/images/logo.png` with `dart run flutter_launcher_icons`.

## Reproduced and fixed

[Issue #28](https://github.com/damland7/inout/issues/28) covers the meal editor showing its usual confirmation while an offline edit is still queued. The widget regression reproduced the old dialog against the real account-sync code with a fake repository. The fixed dialog tells the user the meal is saved on the device and waiting to sync. See the [fix commit](https://github.com/damland7/inout/commit/5b924b9ac88a1e32951a3b674b4a1f8b9b194b84) after the branch is published.

## Automated evidence

`flutter analyze --no-pub` found no issues. `flutter test --no-pub` passed 185 tests. The automated checks use local fakes.

- The rapid-tap widget test delivers both Save Meal taps before a rebuild and verifies one repository write attempt and one saved meal.
- The empty-day widget test verifies the empty message, both add buttons and the selected date after returning from each flow.
- The queued-edit widget test holds server confirmation, verifies the pending-sync dialog after the timeout and checks the saved portion after confirmation.

| Sweep scenario | Related automated coverage |
| --- | --- |
| Empty and invalid forms | Account, meal, workout and profile widget tests exercise rejected input and inline feedback. |
| Offline and failed operations | Cache banners, queued writes, rejected writes, and authentication connection errors are exercised with fake data or fake auth. |
| Repeated taps | Meal save, Home meal deletion and workout save exercise the in-flight guard. |
| Back after logout | The auth flow tests check that Back cannot reopen Home, including with a delayed auth event. |
| Long text and small screens | Widget tests cover small viewports and large text in the account, Home, Meal, Workout, History and Profile flows. |
| Reopening after changes | The meal flow recreates state after create, edit, delete and undo. The profile flow recreates its signed-in session after editing. |

## Android build and manual evidence

The Android debug APK built successfully. Its packaged metadata reports InOut, version 1.0.0, build 1, the internet permission and the replacement launcher resource. The emulator reported version 1.0.0 installed. The iOS icon catalog's referenced files were present and its 1024-pixel asset has no alpha channel.

The API 37 emulator initially lost the Android activity service when launching the installed APK. Android's crash buffer reported a Launcher surface failure and system-process death. A cold start using the SwiftShader renderer recovered the emulator. InOut then opened to Home and displayed the saved-data banner and empty-day actions.

The full interactive sweep and final PDF captures still need verification. The observed Home day was empty, and airplane mode was off at the time of capture. The final captures are the InOut icon in the Android app drawer and Home on a cached day with a meal while airplane mode is on.
