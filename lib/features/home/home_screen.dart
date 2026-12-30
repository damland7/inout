import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../data/account_sync.dart';
import '../../shared/contracts.dart';
import '../../shared/formatters.dart';
import '../../shared/models.dart';
import '../../shared/theme/app_spacing.dart';
import '../history/history_screen.dart';
import '../profile/profile_screen.dart';
import '../workout/workout_feedback.dart';
import 'day_balance.dart';

/// S05 Home and the shared three-tab shell.
///
/// Home reads every value from [AppState]. History and Profile stay mounted in
/// the indexed stack, so switching tabs preserves their scroll positions.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context).state;
    final tab = state.activeTab;
    return PopScope(
      canPop: tab == MainTab.home,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && state.activeTab != MainTab.home) {
          state.selectTab(MainTab.home);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: tab.index,
          children: const [_HomeTab(), HistoryScreen(), ProfileScreen()],
        ),
        floatingActionButton: tab == MainTab.home
            ? FloatingActionButton(
                key: const ValueKey('home-add'),
                tooltip: 'Add meal or workout',
                onPressed: () => _showAddMenu(context),
                child: const Icon(Icons.add),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          key: const ValueKey('main-navigation'),
          selectedIndex: tab.index,
          onDestinationSelected: (index) {
            state.selectTab(MainTab.values[index]);
          },
          destinations: const [
            NavigationDestination(
              key: ValueKey('nav-home'),
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              key: ValueKey('nav-history'),
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'History',
            ),
            NavigationDestination(
              key: ValueKey('nav-profile'),
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showAddMenu(BuildContext context) async {
  final date = AppScope.of(context).state.selectedDate;
  final route = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          0,
          AppSpacing.screenMargin,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add to ${dayLabel(date)}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            ListTile(
              key: const ValueKey('home-add-meal'),
              leading: const Icon(Icons.restaurant_outlined),
              title: const Text('Add Meal'),
              subtitle: const Text('Pick a food or add your own'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, AppRoutes.foodList),
            ),
            ListTile(
              key: const ValueKey('home-add-workout'),
              leading: const Icon(Icons.directions_run_outlined),
              title: const Text('Add Workout'),
              subtitle: const Text('Enter calories from your watch'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, AppRoutes.workoutEditor),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
  if (route == null || !context.mounted) return;
  await _openAdd(context, route, date);
}

/// S06 Food List (then S07) or S08 for [date]; used by the + menu and the
/// empty day.
Future<void> _openAdd(BuildContext context, String route, DateTime date) {
  final arguments = route == AppRoutes.foodList
      ? date
      : WorkoutEditorArguments(date: date);
  return Navigator.pushNamed(context, route, arguments: arguments);
}

class _HomeTab extends StatelessWidget {
  const _HomeTab();

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final state = services.state;
    final balance = DayBalance.selected(services);
    final date = balance.day;
    final today = calendarDate(state.today);
    final isToday = date == today;
    return SafeArea(
      child: ListView(
        key: const PageStorageKey('home-scroll'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          AppSpacing.sm,
          AppSpacing.screenMargin,
          104,
        ),
        children: [
          _DateBar(date: date, today: today),
          if (!isToday)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                key: const ValueKey('home-back-today'),
                onPressed: () => state.selectDate(today),
                child: const Text('Back to today'),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          if (_accountSyncOf(context) case final sync?) _DayDataNotice(sync),
          _BalanceCard(balance: balance),
          const SizedBox(height: AppSpacing.lg),
          if (balance.isEmpty)
            _EmptyDay(date: date)
          else ...[
            _SectionHeader(label: 'Meals', total: balance.eaten),
            const SizedBox(height: AppSpacing.sm),
            for (final type in MealType.values)
              _MealGroup(type: type, meals: balance.mealsOf(type)),
            const SizedBox(height: AppSpacing.md),
            _SectionHeader(label: 'Workouts', total: balance.burned),
            const SizedBox(height: AppSpacing.sm),
            if (balance.workouts.isEmpty)
              Text(
                'No workouts logged yet',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final workout in balance.workouts)
                _WorkoutCard(key: ValueKey(workout.id), workout: workout),
          ],
        ],
      ),
    );
  }
}

/// The signed-in account's sync, or null for previews and Step 2 tests that
/// run Home without the session providers.
AccountSync? _accountSyncOf(BuildContext context) {
  try {
    return Provider.of<AccountSync>(context);
  } on ProviderNotFoundException {
    return null;
  }
}

/// Waiting and error state for the day's data after Home opened (D3). The
/// totals below keep showing the last data that reached the app.
class _DayDataNotice extends StatelessWidget {
  const _DayDataNotice(this.sync);

  final AccountSync sync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failedMeals = sync.mealReadError != null;
    final failedWorkouts = sync.workoutReadError != null;
    if (failedMeals || failedWorkouts) {
      final what = failedMeals && failedWorkouts
          ? 'meals and workouts'
          : failedMeals
          ? 'meals'
          : 'workouts';
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Card(
          key: const ValueKey('home-read-error'),
          color: theme.colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Could not refresh your $what. The totals show the last '
                    'loaded data.',
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                TextButton(
                  key: const ValueKey('home-read-retry'),
                  onPressed: () {
                    if (failedMeals) sync.retryMeals();
                    if (failedWorkouts) sync.retryWorkouts();
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (sync.isRefreshingMeals || sync.isRefreshingWorkouts) {
      return Padding(
        key: const ValueKey('home-refreshing'),
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text('Refreshing your entries…', style: theme.textTheme.bodySmall),
          ],
        ),
      );
    }
    if (sync.isShowingCachedData) {
      final onColor = theme.colorScheme.onSecondaryContainer;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Card(
          key: const ValueKey('home-offline-banner'),
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(Icons.cloud_off_outlined, color: onColor),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    _offlineMessage(sync, AppScope.of(context).state.today),
                    style: TextStyle(color: onColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Step 5.2: the data on Home came from Firestore's device cache. Says when
/// the server last confirmed it and whether changes are still waiting.
String _offlineMessage(AccountSync sync, DateTime today) {
  final updated = sync.lastServerUpdate;
  final day = updated == null || calendarDate(updated) == calendarDate(today)
      ? ''
      : '${dayLabel(updated)}, ';
  final when = updated == null ? '' : ' (updated $day${_clockLabel(updated)})';
  final pending = sync.hasPendingWrites
      ? ' Your changes will sync when you are back online.'
      : '';
  return 'Offline: showing saved data$when.$pending';
}

String _clockLabel(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

class _DateBar extends StatelessWidget {
  const _DateBar({required this.date, required this.today});

  final DateTime date;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context).state;
    final isToday = date == today;
    return Row(
      children: [
        IconButton(
          key: const ValueKey('home-date-previous'),
          tooltip: 'Previous day',
          onPressed: () =>
              state.selectDate(DateTime(date.year, date.month, date.day - 1)),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            '${isToday ? 'Today, ' : ''}${dayLabel(date)}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          key: const ValueKey('home-date-next'),
          tooltip: 'Next day',
          onPressed: isToday
              ? null
              : () => state.selectDate(
                  DateTime(date.year, date.month, date.day + 1),
                ),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.balance});

  final DayBalance balance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final DayBalance(:goal, :eaten, :burned, :remaining) = balance;
    final over = balance.isOverGoal;
    final color = over ? theme.colorScheme.error : theme.colorScheme.primary;
    final progress = balance.progress;
    return Card(
      key: const ValueKey('home-balance'),
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(over ? 'Over goal' : 'Remaining'),
            Text(
              '${_displayKcal(over ? -remaining : remaining)} kcal',
              style: theme.textTheme.headlineMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${_displayKcal(goal)} goal − ${_displayKcal(eaten)} eaten + '
              '${_displayKcal(burned)} burned',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: _BalanceMetric(value: goal, label: 'Goal'),
                ),
                Expanded(
                  child: _BalanceMetric(value: eaten, label: 'Eaten'),
                ),
                Expanded(
                  child: _BalanceMetric(value: burned, label: 'Burned'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BalanceMetric extends StatelessWidget {
  const _BalanceMetric({required this.value, required this.label});

  final double value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        _displayKcal(value),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('home-empty'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        children: [
          Icon(
            Icons.restaurant_menu,
            size: 64,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.md),
          Text('No entries yet', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Log your first meal or workout for this day.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                key: const ValueKey('home-empty-add-meal'),
                onPressed: () => _openAdd(context, AppRoutes.foodList, date),
                icon: const Icon(Icons.restaurant_outlined),
                label: const Text('Add Meal'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('home-empty-add-workout'),
                onPressed: () =>
                    _openAdd(context, AppRoutes.workoutEditor, date),
                icon: const Icon(Icons.directions_run_outlined),
                label: const Text('Add Workout'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.total});

  final String label;
  final double total;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(label, style: Theme.of(context).textTheme.titleLarge),
      ),
      Text('${_displayKcal(total)} kcal'),
    ],
  );
}

class _MealGroup extends StatelessWidget {
  const _MealGroup({required this.type, required this.meals});

  final MealType type;
  final List<MealEntry> meals;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final total = meals.fold<double>(
      0,
      (sum, meal) => sum + services.calculations.mealTotal(meal),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  type.label.toUpperCase(),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text('${_displayKcal(total)} kcal'),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          if (meals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Text(
                'No ${type.label.toLowerCase()} logged yet',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (final meal in meals)
              _MealCard(key: ValueKey(meal.id), meal: meal),
        ],
      ),
    );
  }
}

class _MealCard extends StatefulWidget {
  const _MealCard({super.key, required this.meal});

  final MealEntry meal;

  @override
  State<_MealCard> createState() => _MealCardState();
}

/// After the delete is confirmed the card is locked until Firestore answers,
/// so a slow write cannot be started twice. The confirmation dialog itself
/// is modal, so the card needs no spinner while it is open.
class _MealCardState extends State<_MealCard> {
  bool _busy = false;
  bool _deleting = false;

  MealEntry get meal => widget.meal;

  Future<void> _delete() async {
    if (_busy) return;
    _busy = true;
    try {
      await _deleteMeal(
        context,
        meal,
        onConfirmed: () {
          if (mounted) setState(() => _deleting = true);
        },
      );
    } finally {
      _busy = false;
      if (mounted && _deleting) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = AppScope.of(context).calculations.mealTotal(meal);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('home-meal-${meal.id}'),
        onTap: _deleting
            ? null
            : () => Navigator.pushNamed(
                context,
                AppRoutes.mealEditor,
                arguments: MealEditorArguments(entry: meal, date: meal.date),
              ),
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.md),
          child: Row(
            children: [
              Icon(
                Icons.restaurant_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.foodName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${_servings(meal.servings)} serving${meal.servings == 1 ? '' : 's'} × '
                        '${_displayKcal(meal.kcalPerServing)} kcal',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                _displayKcal(total),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              IconButton(
                key: ValueKey('home-delete-${meal.id}'),
                tooltip: _deleting
                    ? 'Deleting ${meal.foodName}'
                    : 'Delete ${meal.foodName}',
                onPressed: _deleting ? null : _delete,
                icon: _deleting
                    ? const SizedBox.square(
                        key: ValueKey('home-meal-deleting'),
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkoutCard extends StatefulWidget {
  const _WorkoutCard({super.key, required this.workout});

  final WorkoutEntry workout;

  @override
  State<_WorkoutCard> createState() => _WorkoutCardState();
}

class _WorkoutCardState extends State<_WorkoutCard> {
  bool _deleting = false;

  WorkoutEntry get workout => widget.workout;

  Future<void> _delete() async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      await _deleteWorkout(context, workout);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: ValueKey('home-workout-${workout.id}'),
      onTap: _deleting
          ? null
          : () => Navigator.pushNamed(
              context,
              AppRoutes.workoutEditor,
              arguments: WorkoutEditorArguments(
                entry: workout,
                date: workout.date,
              ),
            ),
      child: Padding(
        padding: const EdgeInsets.only(left: AppSpacing.md),
        child: Row(
          children: [
            Icon(
              Icons.directions_run_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workout.activity,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '${workout.minutes} min',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            Text(
              _displayKcal(workout.kcalBurned),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            IconButton(
              key: ValueKey('home-delete-${workout.id}'),
              tooltip: 'Delete ${workout.activity}',
              onPressed: _deleting ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _deleteMeal(
  BuildContext context,
  MealEntry meal, {
  VoidCallback? onConfirmed,
}) async {
  final services = AppScope.of(context);
  final total = services.calculations.mealTotal(meal);
  final confirmed = await _confirmDelete(
    context,
    title: 'Delete this meal?',
    message:
        '${meal.foodName} (${_servings(meal.servings)} servings, '
        '${_displayKcal(total)} kcal) '
        'will be removed from ${meal.mealType.label}.',
  );
  if (confirmed != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  onConfirmed?.call();
  try {
    await services.state.deleteMeal(meal.id);
  } catch (_) {
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          key: ValueKey('meal-write-error'),
          content: Text(
            'Meal could not be deleted. Check your connection and try again.',
          ),
        ),
      );
    return;
  }
  if (!context.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('${meal.foodName} deleted'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () async {
            try {
              await services.state.restoreMeal(meal);
            } catch (_) {
              messenger.showSnackBar(
                const SnackBar(
                  key: ValueKey('meal-write-error'),
                  content: Text('Meal could not be restored. Try again.'),
                ),
              );
            }
          },
        ),
      ),
    );
}

Future<void> _deleteWorkout(BuildContext context, WorkoutEntry workout) async {
  final state = AppScope.of(context).state;
  final sessionKey = state.sessionKey;
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirmDelete(
    context,
    title: 'Delete this workout?',
    message:
        '${workout.activity} (${workout.minutes} min, '
        '${_displayKcal(workout.kcalBurned)} kcal) will be removed.',
  );
  if (confirmed != true || !context.mounted || state.sessionKey != sessionKey) {
    return;
  }
  final WorkoutEntry? deleted;
  try {
    deleted = await state.deleteWorkout(workout.id);
  } catch (_) {
    if (messenger.mounted && state.sessionKey == sessionKey) {
      showWorkoutWriteError(messenger, 'deleted');
    }
    return;
  }
  if (deleted == null || !messenger.mounted || state.sessionKey != sessionKey) {
    return;
  }
  showWorkoutDeleted(
    messenger,
    state,
    sessionKey,
    deleted,
    message: '${deleted.activity} deleted',
  );
}

Future<bool?> _confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('home-delete-confirm'),
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Delete'),
      ),
    ],
  ),
);

String _servings(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

String _displayKcal(double value) => value.round().toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (match) => '${match[1]},',
);
