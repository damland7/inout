import 'package:flutter/material.dart';

import 'app/app_routes.dart';
import 'app/inout_app.dart';
import 'data/appearance_preferences.dart';
import 'features/account/account_routes.dart';
import 'features/food_workout_appearance_routes.dart';
import 'features/home/home_screen.dart';
import 'features/home_meal_routes.dart';
import 'shared/app_services.dart';
import 'shared/app_state.dart';
import 'shared/theme/app_theme.dart';

/// Local, in-memory presentation build for machines that do not have the
/// team's private Firebase platform files.
///
/// This entry point uses the same production screens, validators,
/// calculations and Provider state as the Firebase build. Meal, workout and
/// profile changes last for the current run; appearance still persists on the
/// device through SharedPreferences. Use `lib/main.dart` to demonstrate real
/// Firebase Authentication and Cloud Firestore.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appearance = await AppearancePreferences.load();
  final state = InOutState(
    loggedIn: true,
    initialThemeMode: appearance.mode,
    initialAccent: appearance.accent,
    onAppearanceChanged: appearance.save,
  );
  final services = createAppServices(state: state);

  runApp(
    InOutApp(
      services: services,
      initialRoute: AppRoutes.home,
      themeBuilder: buildAppTheme,
      homeBuilder: (_) => const HomeScreen(),
      featureRoutes: {
        ...accountRoutes,
        ...foodWorkoutAppearanceRoutes,
        ...homeMealRoutes,
      },
    ),
  );
}
