import 'package:cloud_firestore/cloud_firestore.dart';

import '../shared/formatters.dart';
import '../shared/models.dart';
import 'firestore_schema.dart';
import 'user_data_repository.dart';

/// [UserDataRepository] backed by Cloud Firestore.
class FirestoreUserDataRepository implements UserDataRepository {
  FirestoreUserDataRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final FirebaseFirestore _db;
  final DateTime Function() _clock;

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection(FirestorePaths.users).doc(uid);

  CollectionReference<Map<String, dynamic>> _meals(String uid) =>
      _user(uid).collection(FirestorePaths.meals);

  CollectionReference<Map<String, dynamic>> _workouts(String uid) =>
      _user(uid).collection(FirestorePaths.workouts);

  @override
  Stream<AccountProfile?> watchProfile(String uid) =>
      _user(uid).snapshots().map((doc) {
        final data = doc.data();
        if (!doc.exists || data == null) return null;
        return FirestoreCodec.profileFromFirestore(
          data,
          fallbackCreatedAt: calendarDate(_clock()),
        );
      });

  @override
  Future<void> createProfileIfAbsent(String uid, AccountProfile profile) async {
    final fields = FirestoreCodec.profileToFirestore(profile);
    fields.addAll(
      FirestoreCodec.profileEdit(profile.name, profile.dailyGoalKcal),
    );
    final ref = _user(uid);
    await _db.runTransaction((tx) async {
      if (!(await tx.get(ref)).exists) tx.set(ref, fields);
    });
  }

  @override
  Future<void> updateProfile(
    String uid, {
    required String name,
    required int dailyGoalKcal,
  }) async {
    await _user(uid).update(FirestoreCodec.profileEdit(name, dailyGoalKcal));
  }

  @override
  Stream<List<MealEntry>> watchMeals(String uid) => _meals(uid).snapshots().map(
    (snapshot) => FirestoreCodec.mealsFromDocs(
      snapshot.docs.map((doc) => (doc.id, doc.data())),
    ),
  );

  @override
  Stream<List<MealEntry>> watchMealsForDay(String uid, DateTime day) =>
      _meals(uid)
          .where(MealFields.day, isEqualTo: dayKey(day))
          .snapshots()
          .map(
            (snapshot) => FirestoreCodec.mealsFromDocs(
              snapshot.docs.map((doc) => (doc.id, doc.data())),
            ),
          );

  @override
  Stream<List<WorkoutEntry>> watchWorkouts(String uid) =>
      _workouts(uid).snapshots().map(
        (snapshot) => FirestoreCodec.workoutsFromDocs(
          snapshot.docs.map((doc) => (doc.id, doc.data())),
        ),
      );

  @override
  Future<void> saveMeal(String uid, MealEntry entry, {required bool isNew}) =>
      _meals(uid)
          .doc(entry.id)
          .set(
            FirestoreCodec.mealToFirestore(entry, addedAtMs: _addedAt(isNew)),
            SetOptions(merge: true),
          );

  @override
  Future<void> saveWorkout(
    String uid,
    WorkoutEntry entry, {
    required bool isNew,
  }) async {
    final data = FirestoreCodec.workoutToFirestore(
      entry,
      addedAtMs: _addedAt(isNew),
    );
    await _workouts(uid).doc(entry.id).set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteMeal(String uid, String id) =>
      _meals(uid).doc(id).delete();

  @override
  Future<void> deleteWorkout(String uid, String id) =>
      _workouts(uid).doc(id).delete();

  int? _addedAt(bool isNew) => isNew ? _clock().millisecondsSinceEpoch : null;
}
