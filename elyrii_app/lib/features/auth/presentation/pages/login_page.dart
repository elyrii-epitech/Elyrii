import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/app_dependencies.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import '../../../../routes/app_routes.dart';
import '../providers/auth_provider.dart';
import '../widgets/arrival_widgets.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _welcome = true;
  String? _error;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading || !_form.currentState!.validate()) return;
    setState(() => _error = null);
    final success = await auth.login(
      email: _email.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    if (success) {
      context.go(AppRoutes.home);
    } else {
      setState(
        () => _error = auth.error ?? 'La connexion n’a pas abouti. Réessaie.',
      );
    }
  }

  Future<void> _recoverPassword() async {
    FocusScope.of(context).unfocus();
    _password.clear();
    setState(() => _error = null);
    final email = await context.push<String>(
      AppRoutes.passwordReset,
      extra: _email.text.trim(),
    );
    if (mounted && email != null && email.isNotEmpty) _email.text = email;
  }

  Future<void> _demo() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;
    final deps = context.read<AppDependencies?>();
    if (deps != null) {
      await deps.startFreshDemoSession();
    } else {
      await auth.startDemoSession();
    }
    if (!mounted) return;
    if (!auth.isDemoSession) {
      setState(
        () => _error = auth.error ?? 'La démo est indisponible. Réessaie.',
      );
      return;
    }
    context.read<ValueNotifier<bool>?>()?.value = false;
    context.go(AppRoutes.profileSetup);
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<AuthProvider>().isLoading;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_welcome) {
      return Scaffold(
        backgroundColor: AppColors.sectionBody(dark),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppDimensions.maxContentWidth,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final actions = SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(
                    AppDimensions.pageHorizontalPadding,
                    AppDimensions.spacing16,
                    AppDimensions.pageHorizontalPadding,
                    AppDimensions.spacing32,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppDimensions.spacing12,
                      children: [
                        if (_error != null) ArrivalFeedback(_error),
                        ArrivalButton(
                          label: 'Se connecter',
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  _welcome = false;
                                  _error = null;
                                }),
                        ),
                        ArrivalButton(
                          label: 'Explorer sans compte',
                          busy: busy,
                          secondary: true,
                          onPressed: _demo,
                        ),
                      ],
                    ),
                  ),
                );
                const hero = Expanded(child: ArrivalScene(launch: true));
                if (box.maxWidth > box.maxHeight * 1.25) {
                  return Row(
                    children: [
                      hero,
                      Expanded(child: actions),
                    ],
                  );
                }
                return Column(
                  children: [
                    hero,
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: box.maxHeight * .64,
                      ),
                      child: actions,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }
    return ArrivalFrame(
      title: 'Connexion',
      onBack: () => setState(() => _welcome = true),
      onInfo: () => showArrivalInfo(
        context,
        'Avec ou sans compte',
        'Connecte-toi ou essaie la démo sans créer de compte.',
      ),
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Content de te revoir.',
                style: AppTextStyles.titleLarge(color: context.textPrimary),
              ),
              const SizedBox(height: AppDimensions.spacing20),
              ArrivalField(
                controller: _email,
                label: 'Email',
                icon: Icons.mail_outline_rounded,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (value) =>
                    Validators.isValidEmail(value?.trim() ?? '')
                    ? null
                    : 'Entre une adresse email valide.',
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _password,
                label: 'Mot de passe',
                icon: Icons.lock_outline_rounded,
                password: true,
                enabled: !busy,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _login(),
                validator: (value) => value == null || value.isEmpty
                    ? 'Entre ton mot de passe.'
                    : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: busy ? null : _recoverPassword,
                  child: const Text('Mot de passe oublié ?'),
                ),
              ),
              ArrivalFeedback(_error),
              ArrivalButton(
                label: 'Se connecter',
                busy: busy,
                onPressed: _login,
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalButton(
                label: 'Essayer la démo',
                secondary: true,
                onPressed: busy ? null : _demo,
                icon: Icons.arrow_forward_rounded,
              ),
              const SizedBox(height: AppDimensions.spacing16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Pas encore de compte ?',
                    style: AppTextStyles.bodySmall(
                      color: context.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => context.push(AppRoutes.register),
                    child: const Text('Créer un compte'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
