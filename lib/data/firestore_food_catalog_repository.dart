import 'package:cloud_firestore/cloud_firestore.dart';

import '../shared/models.dart';
import 'firestore_schema.dart';
import 'food_catalog_repository.dart';

/// Provisional read-only source for the shared catalog.
class FirestoreFoodCatalogRepository implements FoodCatalogRepository {
  FirestoreFoodCatalogRepository(this._db);

  final FirebaseFirestore _db;

  @override
  Future<List<FoodItem>> fetchFoods() async {
    final snapshot = await _db
        .collection('foodCatalog')
        .orderBy(FieldPath.documentId)
        .get(const GetOptions(source: Source.server));
    return FirestoreCodec.foodsFromDocs(
      snapshot.docs.map((doc) => (doc.id, doc.data())),
    );
  }
}
