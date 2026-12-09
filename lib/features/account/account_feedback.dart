import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/account_service.dart';
import '../../shared/contracts.dart';

/// The [AccountService] for the account screens: the Firebase one registered
/// by `InOutRoot`, or [DemoAccountService] when the screen runs without it
/// (previews, `main_account.dart`, Step 2 tests).
AccountService accountServiceOf(BuildContext context) {
  try {
    return Provider.of<AccountService>(context, listen: false);
  } on ProviderNotFoundException {
    return DemoAccountService(AppScope.of(context).state);
  }
}

/// Keeps a server error on screen until the user changes what was sent.
///
/// Only a change of a field's text clears it; focus or selection changes
/// (for example when the button unfocuses the keyboard) do not.
mixin AccountFailureState<T extends StatefulWidget> on State<T> {
  AccountFailure? failure;
  List<String> _sentTexts = const [];

  /// Controllers whose text went into the request.
  List<TextEditingController> get sentFields;

  @override
  void initState() {
    super.initState();
    for (final field in sentFields) {
      field.addListener(_onFieldChanged);
    }
  }

  /// Shows [next] (or nothing) and remembers the texts it belongs to.
  void showFailure(AccountFailure? next) {
    setState(() {
      failure = next;
      _sentTexts = [for (final field in sentFields) field.text];
    });
  }

  void _onFieldChanged() {
    if (failure == null) return;
    final fields = sentFields;
    for (var i = 0; i < fields.length && i < _sentTexts.length; i++) {
      if (fields[i].text != _sentTexts[i]) {
        setState(() => failure = null);
        return;
      }
    }
  }
}

/// Message under a field when [failure] belongs to it.
String? fieldError(AccountFailure? failure, AccountField field) =>
    failure?.field == field ? failure!.message : null;

/// Form-level error (connection, too many attempts...) shown above the main
/// button. Empty when [failure] belongs to a field or is null.
class AccountFormError extends StatelessWidget {
  const AccountFormError(this.failure, {super.key});

  final AccountFailure? failure;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    if (failure == null || failure.field != AccountField.form) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Container(
          key: const ValueKey('account-form-error'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  failure.message,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
