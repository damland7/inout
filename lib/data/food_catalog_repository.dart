import '../shared/models.dart';

/// Read access to the shared food catalog.
abstract interface class FoodCatalogRepository {
  /// Returns an empty list when the catalog has no entries.
  Future<List<FoodItem>> fetchFoods();
}
