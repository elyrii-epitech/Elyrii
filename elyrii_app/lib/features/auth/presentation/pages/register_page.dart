import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/content/account_information.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import '../../../../routes/app_routes.dart';
import '../../../dashboard/data/accueil_activities.dart' show MascotDecor;
import '../../../settings/providers/settings_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/arrival_widgets.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  static final _uppercase = RegExp(r'[A-Z]');
  static final _digit = RegExp(r'[0-9]');
  static List<String> _passwordIssues(String password) => [
    if (password.length < 8) 'Utilise au moins 8 caractères.',
    if (password.length > 128) 'Utilise au maximum 128 caractères.',
    if (!_uppercase.hasMatch(password)) 'Ajoute une majuscule.',
    if (!_digit.hasMatch(password)) 'Ajoute au moins un chiffre.',
  ];

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _focus = List.generate(4, (_) => FocusNode());
  bool _submitted = false;
  bool _consent = false;
  String? _message;
  @override
  void dispose() {
    for (final node in _focus) {
      node.dispose();
    }
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;
    setState(() => _submitted = true);
    final invalid = _form.currentState!.validateGranularly();
    if (!_consent) {
      setState(
        () => _message = 'Lis les informations sur Elyrii et tes données avant de créer ton compte.',
      );
    }
    if (invalid.isNotEmpty) {
      final first = invalid.first;
      first.context
          .findAncestorWidgetOfExactType<ArrivalField>()
          ?.focusNode
          ?.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (first.mounted) {
          Scrollable.ensureVisible(first.context, alignment: .25);
        }
      });
      return;
    }
    if (!_consent) return;
    setState(() => _message = null);
    final user = context.read<UserProvider>();
    final name = _name.text.trim();
    final success = await auth.register(
      firstName: name,
      lastName: name,
      email: _email.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    if (success) {
      await user.loadProfile();
      if (mounted) context.go(AppRoutes.profileSetup);
      return;
    }
    final error =
        auth.error ?? 'La création du compte n’a pas abouti. Réessaie.';
    final normalized = error.toLowerCase();
    if (normalized.contains('verification required') ||
        normalized.contains('activate your account')) {
      await showArrivalInfo(
        context,
        'Vérifie ton email',
        'Ouvre l’email de confirmation pour activer ton compte, puis connecte-toi.',
      );
      if (mounted) context.go(AppRoutes.login);
    } else {
      setState(() => _message = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<AuthProvider>().isLoading;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final password = _password.text;
    final strength = 3 - _passwordIssues(password).length;
    final matches =
        _confirmation.text.isNotEmpty && _confirmation.text == password;
    return ArrivalFrame(
      title: 'Créer un compte',
      decor: MascotDecor.clearing,
      bubble: 'Inscris-toi avec ton email.',
      onBack: () => context.go(AppRoutes.login),
      onInfo: () => showArrivalInfo(
        context,
        'Avec ou sans compte',
        'Connecte-toi ou essaie la démo sans créer de compte.',
      ),
      child: AutofillGroup(
        child: Form(
          key: _form,
          autovalidateMode: _submitted
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArrivalField(
                controller: _name,
                focusNode: _focus[0],
                label: 'Prénom',
                icon: Icons.person_outline_rounded,
                enabled: !busy,
                autofillHints: const [AutofillHints.givenName],
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Comment peut-on t’appeler ?'
                    : null,
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _email,
                focusNode: _focus[1],
                label: 'Email',
                icon: Icons.mail_outline_rounded,
                enabled: !busy,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                validator: (value) =>
                    Validators.isValidEmail(value?.trim() ?? '')
                    ? null
                    : 'Entre une adresse email valide.',
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _password,
                focusNode: _focus[2],
                label: 'Mot de passe',
                icon: Icons.lock_outline_rounded,
                password: true,
                enabled: !busy,
                autofillHints: const [AutofillHints.newPassword],
                onChanged: (_) => setState(() {}),
                validator: (value) => _passwordIssues(value ?? '').firstOrNull,
              ),
              const SizedBox(height: AppDimensions.spacing8),
              Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Expanded(
                      child: Container(
                        height: AppDimensions.arrivalProgressHeight,
                        margin: const EdgeInsets.symmetric(
                          horizontal: AppDimensions.spacing2,
                        ),
                        decoration: BoxDecoration(
                          color: i < strength
                              ? (dark
                                    ? AppColors.primaryDark
                                    : AppColors.primary)
                              : AppColors.track(dark),
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radius4,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppDimensions.spacing8),
              Text(
                strength == 3
                    ? 'Les trois règles du mot de passe sont respectées.'
                    : '8 à 128 caractères, une majuscule et un chiffre.',
                style: AppTextStyles.bodySmall(color: context.textSecondary),
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _confirmation,
                focusNode: _focus[3],
                label: 'Confirmer le mot de passe',
                icon: matches
                    ? Icons.check_circle_outline_rounded
                    : Icons.lock_outline_rounded,
                password: true,
                enabled: !busy,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _register(),
                helperText: matches ? 'Les mots de passe correspondent.' : null,
                validator: (value) =>
                    value != null && value.isNotEmpty && value == _password.text
                    ? null
                    : 'Les mots de passe doivent être identiques.',
              ),
              const SizedBox(height: AppDimensions.spacing12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _consent,
                    shape: const CircleBorder(),
                    semanticLabel: 'Confirmer la lecture des informations sur Elyrii et les données',
                    onChanged: busy
                        ? null
                        : (value) => setState(() {
                            _consent = value ?? false;
                            _message = null;
                          }),
                  ),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'J’ai lu les ',
                          style: AppTextStyles.bodySmall(
                            color: context.textSecondary,
                          ),
                        ),
                        TextButton(
                          onPressed: () => showArrivalInfo(
                            context,
                            AccountInformation.serviceTitle,
                            AccountInformation.service,
                          ),
                          child: const Text('informations sur Elyrii'),
                        ),
                        Text(
                          'et les ',
                          style: AppTextStyles.bodySmall(
                            color: context.textSecondary,
                          ),
                        ),
                        TextButton(
                          onPressed: () => showArrivalInfo(
                            context,
                            AccountInformation.dataTitle,
                            AccountInformation.data,
                          ),
                          child: const Text('informations sur mes données'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ArrivalFeedback(_message),
              ArrivalButton(
                label: 'Créer mon compte',
                busy: busy,
                onPressed: _register,
              ),
              const SizedBox(height: AppDimensions.spacing16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Déjà un compte ?',
                    style: AppTextStyles.bodySmall(
                      color: context.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => context.go(AppRoutes.login),
                    child: const Text('Se connecter'),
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
