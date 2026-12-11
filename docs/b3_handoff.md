# B3 History and submission handoff

The seven-day report uses the signed-in account state supplied by `AccountSync`. Its window ends on the device's current local calendar day, independent of Home's selected date. The shared calculation service sums in-window meal and workout records, divides weekly totals by seven, and uses the latest profile goal. History rows open Home on the tapped day. The chart compares eaten calories to the current goal. Its goal label updates after profile changes.

Verification on 11 December 2026: `flutter analyze --no-pub` reported no issues and `flutter test --no-pub` passed 146 tests. The focused test suite covers a single prior day with 360 kcal eaten and 100 kcal burned, records outside the window, a year boundary, chart goal changes, and History-to-Home navigation. These are local tests with simulated state, not proof of a live Firebase session or device screenshots.

The PDF in `output/pdf/` is a draft. Before final submission, capture the app with the team's actual Firebase configuration, replace the draft's pending screenshot note with labeled images, verify all member contributions, and record the final merged `main` SHA. The repository does not contain the private Firebase options.
