# D3 Home balance and coordinator check

D3 was taken over by Hüseyin from Damla's plan. It was built on `main` at `390c912` (Merge B3 History and Step 3 submission preparation), after D2, R2, B2, H3 and R3 were merged.

## What Home does now

Home shows `goal − eaten + burned` for the selected day. `AccountSync` keeps the whole account's meals, workouts and profile in `InOutState`. Home filters that state by calendar day through `DayBalance`. A day change is a synchronous filter, so a late Firestore result from the old day cannot replace the new day. The tab state (`IndexedStack`), meal groups and "Back to today" are unchanged.

D1's `watchMealsForDay` is not used by Home. A second per-day listener would duplicate the account listener that History and Home already share.

| For the next person | Where | Use |
|---|---|---|
| `DayBalance.selected(services)` | `lib/features/home/day_balance.dart` | goal, eaten, burned, remaining, `isEmpty`, `isOverGoal`, `progress`, `mealsOf(type)` for the selected day |
| `DayBalance.of(day:, dailyGoalKcal:, meals:, workouts:, calculations:)` | same | the same numbers for any day, for tests or other screens |
| `mealReadError`, `workoutReadError` | `AccountSync` | a read failed after the account had loaded; Home stays open with the last data |
| `retryMeals()`, `retryWorkouts()` | `AccountSync` | listen again after a read error |
| `isRefreshingMeals`, `isRefreshingWorkouts` | `AccountSync` | true from a retry until the next snapshot |
| `home-read-error`, `home-read-retry`, `home-refreshing` | Home keys | error card, its retry button, waiting row |
| `home-empty-add-meal`, `home-empty-add-workout` | Home keys | add actions on an empty day, for the selected date |
| `home-meal-deleting` | Home key | spinner while a meal delete is saving; the card is locked |

A read error before the account first loads still goes to the existing load-error screen.

## Scenarios

All rows below were checked with test doubles: `FakeUserData` streams shaped like the Firestore account documents, and `InOutState` with a fixed clock of 11 December 2026. None of them were run against real Firebase or on an Android device.

| Acceptance item | Test |
|---|---|
| 2000 goal, 360 eaten, 100 burned → 1,740 | `day_balance_test.dart`, `home_day_states_test.dart` |
| One serving → 1,920, edited through the meal editor and saved to the backend | `home_day_states_test.dart` (D3 acceptance) |
| Yesterday's records stay on yesterday (1,460 there, 1,740 today) | `day_balance_test.dart`, `home_day_states_test.dart` |
| Empty day: 2,000 left, add meal / add workout for that date | `home_meal_test.dart` (D3 empty day) |
| Meal or workout read error after load, retry, totals return | `home_day_states_test.dart`, `account_read_retry_test.dart` |
| Delete waits for the write, cannot start twice, UNDO restores 1,740 | `home_day_states_test.dart` |
| Failed delete keeps the meal and the totals | `home_day_states_test.dart` |
| Server change while another day is open does not move the screen | `home_day_states_test.dart` |
| Restart on the same account shows the same totals | `home_day_states_test.dart` |

Analysis and tests run in the push review (`python3 scripts/push_review.py --record`). Record its `flutter test` count in the pull request.

## Open items

- The repository has no real Firebase options, so the Android check below has not been done.
- Android check, once the team's Firebase config is on the machine: add a 360 kcal meal and a 100 kcal workout on a 2000 goal (1,740), set the meal to one serving (1,920), delete and undo, go to yesterday and back, turn off the network and retry, then close and reopen the app. Note the result and the `main` SHA here.
- The final report's Member Contributions should list D3 under Hüseyin.
