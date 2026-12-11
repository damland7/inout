import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app/app_routes.dart';
import 'app/auth_gate.dart';
import 'app/inout_app.dart';
import 'app/inout_root.dart';
import 'data/appearance_preferences.dart';
import 'data/firestore_food_catalog_repository.dart';
import 'features/account/account_routes.dart';
import 'features/food/food_list_screen.dart';
import 'features/food_workout_appearance_routes.dart';
import 'features/home/home_screen.dart';
import 'features/home_meal_routes.dart';
import 'data/firebase_auth_gateway.dart';
import 'data/firestore_user_data_repository.dart';
import 'shared/app_services.dart';
import 'shared/app_state.dart';
import 'shared/theme/app_theme.dart';

/// InOut. Starts Firebase, registers the session providers and lets
/// [InOutRoot]'s auth gate pick the first screen: a splash while the session
/// loads, S01 Log In when signed out, Home once the account's data arrived.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appearance = await AppearancePreferences.load();

  try {
    // Uses the platform files written by `flutterfire configure`
    // (android/app/google-services.json, ios/Runner/GoogleService-Info.plist).
    // No Firebase options are written by hand here.
    await Firebase.initializeApp();
  } catch (error) {
    debugPrint('Firebase.initializeApp failed: $error');
    runApp(
      SessionSplash(
        key: const ValueKey('firebase-not-configured'),
        message:
            'Firebase is not configured for this build.\n'
            'Run `flutterfire configure` for the InOut Firebase project, '
            'then start the app again.',
        showProgress: false,
        themeMode: appearance.mode,
        accent: appearance.accent,
        themeBuilder: buildAppTheme,
      ),
    );
    return;
  }

  final services = createAppServices(
    state: InOutState(
      initialThemeMode: appearance.mode,
      initialAccent: appearance.accent,
      onAppearanceChanged: appearance.save,
    ),
  );
  final db = FirebaseFirestore.instance;
  final foodCatalog = FirestoreFoodCatalogRepository(db);
  runApp(
    InOutRoot(
      services: services,
      auth: FirebaseAuthGateway(FirebaseAuth.instance),
      userData: FirestoreUserDataRepository(db),
      themeBuilder: buildAppTheme,
      appBuilder: (key, initialRoute) => InOutApp(
        key: key,
        services: services,
        initialRoute: initialRoute,
        themeBuilder: buildAppTheme,
        homeBuilder: (_) => const HomeScreen(),
        featureRoutes: {
          ..._featureRoutes,
          AppRoutes.foodList: (_) => FoodListScreen(repository: foodCatalog),
        },
      ),
    ),
  );
}

final Map<String, WidgetBuilder> _featureRoutes = {
  ...accountRoutes,
  ...foodWorkoutAppearanceRoutes,
  ...homeMealRoutes,
};
