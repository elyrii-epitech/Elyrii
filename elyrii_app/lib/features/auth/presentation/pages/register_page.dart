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
import '../providers/auth_provider.dart';
import '../widgets/arrival_widgets.dart';

class RegisterPage extends StatefulWidget {
  final bool optionalLastName;
  const RegisterPage({
    super.key,
    this.optionalLastName = const bool.fromEnvironment(
      'ELYRII_OPTIONAL_LAST_NAME',
    ),
  });
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _lastName = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _focus = List.generate(5, (_) => FocusNode());
  bool _submitted = false;
  bool _consent = false;
  String? _message;
  @override
  void dispose() {
    for (final node in _focus) {
      node.dispose();
    }
    _name.dispose();
    _lastName.dispose();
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
    final name = _name.text.trim();
    final success = await auth.register(
      firstName: name,
      lastName: widget.optionalLastName ? null : _lastName.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    if (success) {
      context.go(AppRoutes.profileSetup);
      return;
    }
    final error =
        auth.error ?? 'La création du compte n’a pas abouti. Réessaie.';
    if (auth.status == AuthStatus.awaitingVerification) {
      await showArrivalInfo(
        context,
        'Vérifie ton email',
        'Ouvre l’email de confirmation pour activer ton compte, puis connecte-toi.',
      );
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(_email.text.trim());
      } else {
        context.go(AppRoutes.login, extra: _email.text.trim());
      }
    } else {
      setState(() => _message = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<AuthProvider>().isLoading;
    final password = _password.text;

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
              if (!widget.optionalLastName) ...[
                ArrivalField(
                  controller: _lastName,
                  focusNode: _focus[1],
                  label: 'Nom de famille',
                  icon: Icons.badge_outlined,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.familyName],
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Entre ton nom de famille.'
                      : null,
                ),
                const SizedBox(height: AppDimensions.spacing12),
              ],
              ArrivalField(
                controller: _email,
                focusNode: _focus[2],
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
                focusNode: _focus[3],
                label: 'Mot de passe',
                icon: Icons.lock_outline_rounded,
                password: true,
                enabled: !busy,
                autofillHints: const [AutofillHints.newPassword],
                onChanged: (_) => setState(() {}),
                validator: NewPassword.validate,
              ),
              const SizedBox(height: AppDimensions.spacing8),
              _PasswordRules(password),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _confirmation,
                focusNode: _focus[4],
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
                            document: AccountInformation.termsUrl,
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
                            document: AccountInformation.privacyUrl,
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

class _PasswordRules extends StatelessWidget {
  const _PasswordRules(this.password);
  final String password;

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty || NewPassword.validate(password) == null) {
      return Text(
        password.isEmpty
            ? NewPassword.hint
            : 'Les trois règles du mot de passe sont respectées.',
        style: AppTextStyles.bodySmall(color: context.textSecondary),
      );
    }
    return Wrap(
      spacing: AppDimensions.spacing12,
      runSpacing: AppDimensions.spacing4,
      children: [
        for (final (label, valid) in [
          ('12 à 128 caractères', NewPassword.validLength(password)),
          ('1 majuscule', NewPassword.hasUppercase(password)),
          ('1 chiffre', NewPassword.hasDigit(password)),
        ])
          Semantics(
            label: '$label, ${valid ? "validé" : "à compléter"}',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  valid
                      ? Icons.check_circle_outline_rounded
                      : Icons.circle_outlined,
                  size: AppDimensions.iconSm,
                  color: valid ? context.textPrimary : context.textSecondary,
                ),
                const SizedBox(width: AppDimensions.spacing4),
                Flexible(
                  child: Text(
                    label,
                    style: AppTextStyles.bodySmall(
                      color: context.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
