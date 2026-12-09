import 'package:flutter/material.dart';

import '../../app/app_routes.dart';
import '../../data/account_service.dart';
import '../../shared/contracts.dart';
import '../../shared/widgets/form_widgets.dart';
import 'account_feedback.dart';
import 'account_layout.dart';

/// S02 Sign Up (step 1 of 2). Creates the account through [AccountService]
/// (Firebase Auth in the app); the password is never stored by the app. The
/// daily goal is asked on S04, which also creates the profile document.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen>
    with AccountFailureState<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _submitted = false;
  bool _loading = false;

  @override
  List<TextEditingController> get sentFields => [
    _name,
    _email,
    _password,
    _confirm,
  ];

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (_loading) return;
    setState(() {
      _submitted = true;
      failure = null;
    });
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    final service = accountServiceOf(context);
    final result = await service.signUp(
      name: _name.text,
      email: _email.text,
      password: _password.text,
    );
    if (!mounted) return;
    if (result != null) {
      _loading = false;
      showFailure(result);
      return;
    }
    // With a backend the auth gate opens S04 in a new navigator. Either way
    // the account exists now, so S04 has no way back to the sign-up forms.
    if (service.sessionDriven) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppRoutes.goalSetup,
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final validators = AppScope.of(context).validators;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: AccountLayout(
        children: [
          const StepLabel('Step 1 of 2'),
          const SizedBox(height: 4),
          Text(
            'Start tracking in under a minute.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Form(
            key: _form,
            autovalidateMode: _submitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    key: const ValueKey('signup-name'),
                    label: 'Full name',
                    controller: _name,
                    validator: validators.fullName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                  ),
                  const SizedBox(height: 16),
                  AppTextField(
                    key: const ValueKey('signup-email'),
                    label: 'Email',
                    hintText: 'name@example.com',
                    controller: _email,
                    validator: validators.email,
                    errorText: fieldError(failure, AccountField.email),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                  ),
                  const SizedBox(height: 16),
                  AppTextField(
                    key: const ValueKey('signup-password'),
                    label: 'Password',
                    helperText: 'At least 6 characters',
                    controller: _password,
                    validator: validators.signUpPassword,
                    errorText: fieldError(failure, AccountField.password),
                    isPassword: true,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.newPassword],
                  ),
                  const SizedBox(height: 16),
                  AppTextField(
                    key: const ValueKey('signup-confirm'),
                    label: 'Confirm password',
                    controller: _confirm,
                    validator: (value) =>
                        validators.confirmPassword(value, _password.text),
                    isPassword: true,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _createAccount(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          AccountFormError(failure),
          AppButton(
            label: 'Create Account',
            loading: _loading,
            onPressed: _createAccount,
          ),
          const SizedBox(height: 16),
          AccountLinkRow(
            question: 'Already have an account?',
            action: 'Log In',
            onPressed: () => backToLogin(context),
          ),
        ],
      ),
    );
  }
}
