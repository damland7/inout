# Step 5.2 Caching and offline support (Hüseyin)

## What is stored on the device
- Firestore's built-in offline persistence (on by default on Android and iOS)
  keeps the last loaded `users/{uid}` profile, `meals`, `workouts` and the
  shared `foodCatalog` on the device. No separate cache file is needed.
- Changes made without a connection are kept in Firestore's local write queue
  and sent to the server when the connection is back, even after the app is
  closed and reopened.

## What works offline
- A signed-in user still sees Home, History and Profile with the last loaded
  data. Home shows a banner: "Offline: showing saved data (updated 14:32)".
- Adding, editing and deleting meals and workouts, and editing the profile,
  work offline. `AccountSync` waits at most 5 seconds for the server, so a
  save never keeps loading; the banner adds "Your changes will sync when you
  are back online."

## How cached data is refreshed
- `AccountSync` listens to the account's snapshots with
  `includeMetadataChanges: true` (`UserDataRepository.watchSyncStatus`).
  When Firestore reconnects, the listeners receive server snapshots, the
  pending writes are confirmed, and the banner disappears by itself.
- Creates, updates and deletes update the cache first, so the lists on screen
  are always the latest local state.

## Separate data per user
- All data lives under `users/{uid}` and the security rules allow only the
  owner. When the uid changes (logout, or account A to B), `AccountSync`
  cancels the previous account's listeners and clears the shared state, so
  the next user never sees the previous user's data
  (`test/offline_sync_test.dart`).
- The Firestore disk cache is not cleared on sign-out: the next account only
  queries its own `users/{uid}` path, and the rules deny other accounts on
  the server. Clearing it would need `terminate()` and break the open
  listeners.

## Tests
- `offline_sync_test.dart`: cached snapshots mark the data as out of date
  and clear after a server snapshot; the status starts over for the next
  account; a save the server never confirms stops waiting; a late failure
  is still reported; a quick server error still reaches the form; after
  logout the next account never sees the previous meals.
- `offline_banner_test.dart`: Home shows the offline banner over the cached
  meals and hides it when the connection is back.
