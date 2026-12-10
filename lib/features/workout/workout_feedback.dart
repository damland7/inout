import 'package:flutter/material.dart';

import '../../shared/contracts.dart';
import '../../shared/models.dart';

void showWorkoutWriteError(ScaffoldMessengerState messenger, String action) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const ValueKey('workout-write-error'),
        content: Text('Workout could not be $action. Try again.'),
      ),
    );
}

void showWorkoutDeleted(
  ScaffoldMessengerState messenger,
  AppState state,
  Object sessionKey,
  WorkoutEntry entry, {
  required String message,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () async {
            if (state.sessionKey != sessionKey) return;
            try {
              await state.restoreWorkout(entry);
            } catch (_) {
              if (messenger.mounted && state.sessionKey == sessionKey) {
                showWorkoutWriteError(messenger, 'restored');
              }
            }
          },
        ),
      ),
    );
}
