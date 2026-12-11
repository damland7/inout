// Permission tests for ../firestore.rules (H3).
//
// Run against the local Firestore emulator only:
//   cd firestore_rules_test && npm install && npm test
// `npm test` starts the emulator for the demo-inout project (an
// emulator-only project id; nothing reaches a real Firebase project).

import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  runTransaction,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

const A = 'alice-uid';
const B = 'bob-uid';

// Documents exactly as lib/data/firestore_schema.dart writes them.
const profile = {
  name: 'Alice Example',
  email: 'alice@example.com',
  dailyGoalKcal: 2000,
  createdDay: '2026-12-11',
};
const meal = {
  foodName: 'Oatmeal',
  kcalPerServing: 150.5,
  servings: 1.5,
  mealType: 'breakfast',
  day: '2026-12-11',
  addedAt: 1765400000000,
};
const workout = {
  activity: 'Running',
  minutes: 30,
  kcalBurned: 250,
  day: '2026-12-11',
  addedAt: 1765400000000,
};
const food = {
  name: 'Apple',
  servingLabel: '1 medium apple',
  kcalPerServing: 95,
};

const entries = [
  ['meals', 'meal-1', meal],
  ['workouts', 'workout-1', workout],
];

let env;

const asA = () =>
  env.authenticatedContext(A, { email: 'alice@example.com' }).firestore();
const asB = () =>
  env.authenticatedContext(B, { email: 'bob@example.com' }).firestore();
const signedOut = () => env.unauthenticatedContext().firestore();

/** Seeds A's profile, one meal, one workout and one catalog item. */
async function seed() {
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users', A), profile);
    await setDoc(doc(db, 'users', A, 'meals', 'meal-1'), meal);
    await setDoc(doc(db, 'users', A, 'workouts', 'workout-1'), workout);
    await setDoc(doc(db, 'foodCatalog', 'apple'), food);
  });
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-inout',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
  await seed();
});

after(async () => {
  await env?.cleanup();
});

describe('users/{uid} profile', () => {
  test('owner reads the profile and creates it once in a transaction (H2)', async () => {
    await env.clearFirestore();
    const db = asA();
    const ref = doc(db, 'users', A);
    // Same shape as FirestoreUserDataRepository.createProfileIfAbsent.
    await assertSucceeds(
      runTransaction(db, async (tx) => {
        if (!(await tx.get(ref)).exists()) tx.set(ref, profile);
      }),
    );
    await assertSucceeds(getDoc(ref));
  });

  test('owner edits only name and daily goal (B2)', async () => {
    const ref = doc(asA(), 'users', A);
    await assertSucceeds(updateDoc(ref, { name: 'Alice New', dailyGoalKcal: 2400 }));
    await assertFails(updateDoc(ref, { email: 'other@example.com' }));
    await assertFails(updateDoc(ref, { createdDay: '2020-01-01' }));
    await assertFails(updateDoc(ref, { name: 'Alice', isAdmin: true }));
    await assertFails(updateDoc(ref, { dailyGoalKcal: 900 }));
    await assertFails(updateDoc(ref, { dailyGoalKcal: 2000.5 }));
    await assertFails(updateDoc(ref, { name: '   ' }));
  });

  test('a new profile must have exactly the contract fields', async () => {
    await env.clearFirestore();
    const ref = doc(asA(), 'users', A);
    await assertFails(setDoc(ref, { ...profile, role: 'admin' }));
    await assertFails(setDoc(ref, { ...profile, createdDay: '11.12.2026' }));
    const { email, ...withoutEmail } = profile;
    await assertFails(setDoc(ref, withoutEmail));
    await assertSucceeds(setDoc(ref, profile));
  });

  test('owner cannot delete the profile or list users', async () => {
    const db = asA();
    await assertFails(deleteDoc(doc(db, 'users', A)));
    await assertFails(getDocs(collection(db, 'users')));
  });

  test('B is denied get/create/update/delete on A’s profile', async () => {
    const db = asB();
    const ref = doc(db, 'users', A);
    await assertFails(getDoc(ref));
    await assertFails(updateDoc(ref, { name: 'Bob was here', dailyGoalKcal: 2000 }));
    await assertFails(deleteDoc(ref));
    await env.clearFirestore();
    await assertFails(setDoc(ref, { ...profile, name: 'Bob' }));
  });

  test('a signed-out request is denied', async () => {
    const db = signedOut();
    await assertFails(getDoc(doc(db, 'users', A)));
    await assertFails(setDoc(doc(db, 'users', A), profile));
  });
});

for (const [name, id, data] of entries) {
  describe(`users/{uid}/${name}`, () => {
    test('owner reads, lists, queries by day, creates, edits and deletes', async () => {
      const db = asA();
      const items = collection(db, 'users', A, name);
      await assertSucceeds(getDoc(doc(items, id)));
      await assertSucceeds(getDocs(items));
      await assertSucceeds(getDocs(query(items, where('day', '==', '2026-12-11'))));
      await assertSucceeds(setDoc(doc(items, 'new-1'), data));
      // An edit is a merge without addedAt; the stored addedAt stays.
      const { addedAt, ...edit } = data;
      await assertSucceeds(setDoc(doc(items, id), edit, { merge: true }));
      await assertSucceeds(deleteDoc(doc(items, 'new-1')));
    });

    test('an edit cannot rewrite addedAt', async () => {
      const ref = doc(asA(), 'users', A, name, id);
      await assertFails(updateDoc(ref, { addedAt: 1 }));
    });

    test('B knows the document id and is still denied get/list/create/update/delete', async () => {
      const db = asB();
      const items = collection(db, 'users', A, name);
      await assertFails(getDoc(doc(items, id)));
      await assertFails(getDocs(items));
      await assertFails(getDocs(query(items, where('day', '==', '2026-12-11'))));
      await assertFails(setDoc(doc(items, 'from-bob'), data));
      await assertFails(setDoc(doc(items, id), data, { merge: true }));
      await assertFails(updateDoc(doc(items, id), { day: '2026-12-12' }));
      await assertFails(deleteDoc(doc(items, id)));
    });

    test('a signed-out request is denied', async () => {
      const db = signedOut();
      const items = collection(db, 'users', A, name);
      await assertFails(getDoc(doc(items, id)));
      await assertFails(getDocs(items));
      await assertFails(setDoc(doc(items, 'anon'), data));
      await assertFails(deleteDoc(doc(items, id)));
    });
  });
}

describe('entry validation mirrors the app contract', () => {
  const meals = () => collection(asA(), 'users', A, 'meals');
  const workouts = () => collection(asA(), 'users', A, 'workouts');

  test('meals outside the D1/D2 bounds are rejected', async () => {
    await assertFails(setDoc(doc(meals(), 'x1'), { ...meal, kcalPerServing: 0 }));
    await assertFails(setDoc(doc(meals(), 'x2'), { ...meal, servings: 25 }));
    await assertFails(setDoc(doc(meals(), 'x3'), { ...meal, mealType: 'brunch' }));
    await assertFails(setDoc(doc(meals(), 'x4'), { ...meal, day: '2026-12-1' }));
    await assertFails(setDoc(doc(meals(), 'x5'), { ...meal, foodName: ' ' }));
    await assertFails(setDoc(doc(meals(), 'x6'), { ...meal, extra: true }));
  });

  test('workouts outside the R2 bounds are rejected', async () => {
    await assertFails(setDoc(doc(workouts(), 'y1'), { ...workout, minutes: 0 }));
    await assertFails(setDoc(doc(workouts(), 'y2'), { ...workout, minutes: 30.5 }));
    await assertFails(setDoc(doc(workouts(), 'y3'), { ...workout, kcalBurned: 3001 }));
    await assertFails(setDoc(doc(workouts(), 'y4'), { ...workout, activity: '' }));
  });

  test('a document without addedAt is still a valid entry', async () => {
    const { addedAt, ...legacy } = meal;
    await assertSucceeds(setDoc(doc(meals(), 'legacy'), legacy));
  });
});

describe('foodCatalog policy: signed-in read, no client writes', () => {
  test('any signed-in account reads the shared catalog', async () => {
    await assertSucceeds(getDocs(collection(asA(), 'foodCatalog')));
    await assertSucceeds(getDoc(doc(asB(), 'foodCatalog', 'apple')));
  });

  test('signed-in clients cannot create, edit or delete catalog items', async () => {
    const db = asA();
    await assertFails(setDoc(doc(db, 'foodCatalog', 'pizza'), { ...food, name: 'Pizza' }));
    await assertFails(updateDoc(doc(db, 'foodCatalog', 'apple'), { kcalPerServing: 1 }));
    await assertFails(deleteDoc(doc(db, 'foodCatalog', 'apple')));
  });

  test('a signed-out request cannot read the catalog', async () => {
    await assertFails(getDocs(collection(signedOut(), 'foodCatalog')));
  });

  test('collections outside the contract are closed', async () => {
    await assertFails(setDoc(doc(asA(), 'anything', 'x'), { a: 1 }));
    await assertFails(getDoc(doc(asA(), 'users', A, 'secrets', 'x')));
  });
});
