part of 'firestore_schema.dart';

/// Fields of a food catalog document.
abstract final class FoodFields {
  static const name = 'name';
  static const servingLabel = 'servingLabel';
  static const kcalPerServing = 'kcalPerServing';
  static const imageUrl = 'imageUrl';
}

abstract final class _FoodItemCodec {
  static const _validators = InOutValidators();

  static Map<String, Object?> encode(FoodItem item) {
    final id = item.id;
    if ((id != null && !_isDocumentId(id)) ||
        !_isValid(item.name, item.servingLabel, item.kcalPerServing)) {
      throw ArgumentError('Invalid food item: ${item.name}');
    }

    return {
      FoodFields.name: item.name,
      FoodFields.servingLabel: item.servingLabel,
      FoodFields.kcalPerServing: item.kcalPerServing,
      FoodFields.imageUrl: item.imageUrl,
    };
  }

  static FoodItem? decode(String id, Map<String, Object?> data) {
    final name = data[FoodFields.name];
    final servingLabel = data[FoodFields.servingLabel];
    final kcal = data[FoodFields.kcalPerServing];
    final imageUrl = data[FoodFields.imageUrl];
    if (!_isDocumentId(id) ||
        name is! String ||
        servingLabel is! String ||
        kcal is! num ||
        (imageUrl != null && imageUrl is! String) ||
        !_isValid(name, servingLabel, kcal)) {
      return null;
    }

    return FoodItem(
      id: id,
      name: name,
      servingLabel: servingLabel,
      kcalPerServing: kcal.toDouble(),
      imageUrl: (imageUrl as String?)?.trim() ?? '',
    );
  }

  static bool _isValid(String name, String servingLabel, num kcal) =>
      _validators.foodName(name) == null &&
      servingLabel.trim().isNotEmpty &&
      _validators.caloriesPerServing(kcal.toString()) == null;
}
