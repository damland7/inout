import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/firestore_user_data_repository.dart';

void main() {
  final profile = AccountProfile(
    name: 'Ada',
    email: 'ada@example.com',
    dailyGoalKcal: 2000,
    createdAt: DateTime(2026, 12, 8),
  );
  late FakeFirebaseFirestore db;
  late FirestoreUserDataRepository repo;
  setUp(() {
    db = FakeFirebaseFirestore();
    repo = FirestoreUserDataRepository(db);
  });

  test(
    'authenticated document id scopes create, edit and create retry',
    () async {
      await repo.createProfileIfAbsent('uid-a', profile);
      final ref = db.doc('users/uid-a');
      final initial = (await ref.get()).data()!;
      expect(initial['createdDay'], '2026-12-08');
      await ref.update({'extra': true});
      await repo.updateProfile('uid-a', name: '  Ada K  ', dailyGoalKcal: 1900);
      await repo.createProfileIfAbsent('uid-a', profile);
      expect((await ref.get()).data(), {
        ...initial,
        'extra': true,
        'name': 'Ada K',
        'dailyGoalKcal': 1900,
      });
      expect((await repo.watchProfile('uid-a').first)!.dailyGoalKcal, 1900);
      expect(await repo.watchProfile('uid-b').first, isNull);
      await expectLater(
        repo.updateProfile('uid-b', name: 'B', dailyGoalKcal: 2000),
        throwsA(anything),
      );
      expect((await db.doc('users/uid-b').get()).exists, isFalse);
    },
  );
  test('invalid edits preserve existing document', () async {
    await repo.createProfileIfAbsent('a', profile);
    for (final (name, goal) in [(' ', 1900), ('Ada', 1199), ('Ada', 5001)]) {
      await expectLater(
        repo.updateProfile('a', name: name, dailyGoalKcal: goal),
        throwsArgumentError,
      );
    }
    expect(
      (await db.doc('users/a').get()).data(),
      FirestoreCodec.profileToFirestore(profile),
    );
  });
  test(
    'missing optional fields use defaults and malformed goals are rejected',
    () {
      final fields = {'name': 'Ada', 'email': 'a@example.com'};
      AccountProfile? read(Map<String, Object?> m) =>
          FirestoreCodec.profileFromFirestore(
            m,
            fallbackCreatedAt: profile.createdAt,
          );
      expect(read(fields)!.createdAt, profile.createdAt);
      expect(read(fields)!.dailyGoalKcal, 2000);
      for (final value in [
        1199,
        5001,
        1800.6,
        double.nan,
        double.infinity,
        '2000',
      ]) {
        expect(read({...fields, 'dailyGoalKcal': value}), isNull);
      }
      expect(read({...fields, 'dailyGoalKcal': 2000.0})!.dailyGoalKcal, 2000);
    },
  );
}
