# R2 provisional food catalog

The app reads `foodCatalog/{id}` from the configured Firestore project. The
catalog is shared across signed-in accounts. The adapter is read-only and
uses the R1 food codec. Empty collections and invalid documents leave custom
food entry available. A failed server request offers Retry and custom entry.

## Emulator setup

1. Use the team's existing Firebase configuration and connect both Firebase
   Auth and Cloud Firestore to a local emulator before constructing the app's
   repositories. Keep emulator wiring local to that test environment.
2. With the Emulator Suite running, create a top-level `foodCatalog` collection
   in the emulator UI. Add the sample documents below. Store calories as numeric
   fields and serving labels as strings.
3. Sign in with an emulator account whose profile is initialized. Ensure the
   emulator's test rules allow that account to read the catalog. Open **Add
   Meal**, select **Plain yogurt**, and check that the Meal Editor shows
   `64.25` kcal per serving. Remove the sample documents in the emulator and
   verify the empty catalog and custom entry paths.

| Document ID | name | servingLabel | kcalPerServing | imageUrl |
| --- | --- | --- | --- | --- |
| `plain-yogurt` | Plain yogurt | 100 g | 64.25 | Omit the field |
| `apple` | Apple | 1 medium apple | 95 | Omit the field |

A deployable collection path, catalog data source and read permissions still
need team confirmation. This change does not seed a live project or ship
security rules.
