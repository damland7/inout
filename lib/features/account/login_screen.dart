import 'package:flutter/material.dart';

import '../../app/app_routes.dart';
import '../../data/account_service.dart';
import '../../shared/contracts.dart';
import '../../shared/widgets/form_widgets.dart';
import 'account_feedback.dart';
import 'account_layout.dart';

/// S01 Login. Signs in through [AccountService] (Firebase Auth in the app,
/// the demo account in previews). A wrong password or a connection problem
/// is shown in the form; the button is locked while the request runs.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with AccountFailureState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitted = false;
  bool _loading = false;

  @override
  List<TextEditingController> get sentFields => [_email, _password];

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _logIn() async {
    if (_loading) return;
    setState(() {
      _submitted = true;
      failure = null;
    });
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    final service = accountServiceOf(context);
    final result = await service.logIn(
      email: _email.text,
      password: _password.text,
    );
    if (!mounted) return;
    if (result != null) {
      _loading = false;
      showFailure(result);
      return;
    }
    // With a backend the auth gate replaces this navigator with Home, so the
    // spinner stays until then. Either way Home becomes the only route and
    // Back never returns to Login.
    if (!service.sessionDriven) AppRoutes.openHome(context);
  }

  void _forgotPassword() => Navigator.pushNamed(
    context,
    AppRoutes.forgotPassword,
    arguments: ForgotPasswordArguments(_email.text.trim()),
  );

  @override
  Widget build(BuildContext context) {
    final validators = AppScope.of(context).validators;
    final theme = Theme.of(context);
    return Scaffold(
      body: AccountLayout(
        children: [
          const SizedBox(height: 32),
          const Center(child: AppLogo()),
          const SizedBox(height: 16),
          Text(
            'InOut',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Track what you eat and what you burn',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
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
                    key: const ValueKey('login-email'),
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
                    key: const ValueKey('login-password'),
                    label: 'Password',
                    controller: _password,
                    validator: validators.loginPassword,
                    errorText: fieldError(failure, AccountField.password),
                    isPassword: true,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _logIn(),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _forgotPassword,
              child: const Text('Forgot password?'),
            ),
          ),
          const SizedBox(height: 8),
          AccountFormError(failure),
          AppButton(label: 'Log In', loading: _loading, onPressed: _logIn),
          const SizedBox(height: 24),
          AccountLinkRow(
            question: "Don't have an account?",
            action: 'Sign Up',
            onPressed: () => Navigator.pushNamed(context, AppRoutes.signUp),
          ),
        ],
      ),
    );
  }
}
