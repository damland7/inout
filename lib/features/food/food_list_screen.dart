import 'package:flutter/material.dart';

import '../../app/app_routes.dart';
import '../../data/food_catalog_repository.dart';
import '../../shared/contracts.dart';
import '../../shared/formatters.dart';
import '../../shared/models.dart';
import '../../shared/placeholder_data.dart';
import '../../shared/theme/app_spacing.dart';
import '../../shared/widgets/form_widgets.dart';

/// S06 Food List — first step of adding a meal.
///
/// The user searches the common foods (network images) and taps one to open
/// S07 with the name and calories filled in, or adds a custom food.
/// Route argument: the day to log on (`DateTime`); defaults to the day
/// selected on Home.
class FoodListScreen extends StatefulWidget {
  const FoodListScreen({
    super.key,
    this.foods = PlaceholderData.foods,
    this.repository,
  });

  final List<FoodItem> foods;
  final FoodCatalogRepository? repository;

  @override
  State<FoodListScreen> createState() => _FoodListScreenState();
}

class _FoodListScreenState extends State<FoodListScreen> {
  final _search = TextEditingController();
  String _query = '';
  Future<List<FoodItem>>? _request;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
    _search.addListener(() {
      final query = _search.text.trim();
      if (query != _query) setState(() => _query = query);
    });
  }

  @override
  void didUpdateWidget(FoodListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) _loadCatalog();
  }

  void _loadCatalog() {
    final repository = widget.repository;
    _request = repository == null ? null : Future.sync(repository.fetchFoods);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  DateTime _logDate(BuildContext context) {
    final argument = ModalRoute.of(context)?.settings.arguments;
    if (argument is DateTime) return calendarDate(argument);
    return AppScope.of(context).state.selectedDate;
  }

  List<FoodItem> _matches(List<FoodItem> foods) {
    if (_query.isEmpty) return foods;
    final query = _query.toLowerCase();
    return foods
        .where((food) => food.name.toLowerCase().contains(query))
        .toList();
  }

  void _openEditor(FoodItem? food) {
    Navigator.pushNamed(
      context,
      AppRoutes.mealEditor,
      arguments: MealEditorArguments(food: food, date: _logDate(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Meal')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                AppSpacing.sm,
                AppSpacing.screenMargin,
                AppSpacing.sm,
              ),
              child: TextField(
                key: const ValueKey('food-search'),
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search foods',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: _search.clear,
                        ),
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<FoodItem>>(
                future: _request,
                builder: (context, snapshot) {
                  if (_request == null) return _catalog(widget.foods);
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return _NoResults(
                      query: _query,
                      loading: true,
                      onAddCustom: () => _openEditor(null),
                    );
                  }
                  if (snapshot.hasError) {
                    return _NoResults(
                      query: _query,
                      onRetry: () => setState(_loadCatalog),
                      onAddCustom: () => _openEditor(null),
                    );
                  }
                  return _catalog(snapshot.data ?? const []);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _catalog(List<FoodItem> foods) {
    final theme = Theme.of(context);
    final matches = _matches(foods);
    if (matches.isEmpty) {
      return _NoResults(query: _query, onAddCustom: () => _openEditor(null));
    }
    return ListView(
      key: const PageStorageKey('food-list'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        AppSpacing.sm,
        AppSpacing.screenMargin,
        AppSpacing.lg,
      ),
      children: [
        Text(
          _query.isEmpty ? 'COMMON FOODS' : 'RESULTS',
          style: theme.textTheme.labelSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final food in matches)
          _FoodRow(food: food, onTap: () => _openEditor(food)),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Can’t find your food?',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          key: const ValueKey('add-custom-food'),
          label: '+ Add custom food',
          variant: AppButtonVariant.outline,
          onPressed: () => _openEditor(null),
        ),
        if (widget.repository == null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'Food photos are placeholder images from placehold.co.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _FoodRow extends StatelessWidget {
  const _FoodRow({required this.food, required this.onTap});
  final FoodItem food;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('food-${food.name}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              FoodImage(url: food.imageUrl, label: food.name),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(food.name, style: theme.textTheme.titleMedium),
                    Text(food.servingLabel, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                '${kcal(food.kcalPerServing)} kcal',
                style: theme.textTheme.titleSmall,
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Network food photo with a fixed size. While loading, or if the photo
/// cannot be loaded, a grey placeholder keeps the row the same height.
class FoodImage extends StatelessWidget {
  const FoodImage({super.key, required this.url, required this.label});
  final String url;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = AppSpacing.foodImage;
    Widget placeholder({bool failed = false}) => Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        failed ? Icons.no_food_outlined : Icons.restaurant,
        size: 24,
        color: scheme.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
      child: url.trim().isEmpty
          ? placeholder(failed: true)
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              semanticLabel: 'Photo of $label',
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : placeholder(),
              errorBuilder: (context, error, stackTrace) =>
                  placeholder(failed: true),
            ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({
    required this.query,
    required this.onAddCustom,
    this.loading = false,
    this.onRetry,
  });
  final String query;
  final VoidCallback onAddCustom;
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = switch ((loading, onRetry != null, query.isEmpty)) {
      (true, _, _) => 'Loading foods…',
      (_, true, _) => 'Could not load foods',
      (_, _, true) => 'No foods available',
      _ => 'No foods match “$query”',
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          const SizedBox(height: AppSpacing.lg),
          if (loading)
            const CircularProgressIndicator()
          else
            Icon(
              onRetry == null ? Icons.search_off : Icons.cloud_off,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            query.isNotEmpty && onRetry == null && !loading
                ? 'Check the spelling or add the food yourself.'
                : 'You can still add a custom food.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          if (onRetry case final retry?)
            TextButton(onPressed: retry, child: const Text('Retry')),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const ValueKey('add-custom-food'),
            label: '+ Add custom food',
            variant: AppButtonVariant.outline,
            onPressed: onAddCustom,
          ),
        ],
      ),
    );
  }
}
