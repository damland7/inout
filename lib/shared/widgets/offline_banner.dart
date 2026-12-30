import 'package:flutter/material.dart';

import '../../data/account_sync.dart';
import '../contracts.dart';
import '../formatters.dart';
import '../theme/app_spacing.dart';

/// All three tabs can open first when the phone is offline.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.sync});

  final AccountSync sync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onColor = theme.colorScheme.onSecondaryContainer;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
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
}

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
