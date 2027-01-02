import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/content/account_information.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import '../../../../routes/app_routes.dart';
import '../../../dashboard/data/accueil_activities.dart' show MascotDecor;
import '../providers/auth_provider.dart';
import '../widgets/arrival_widgets.dart';
import '../widgets/new_password_fields.dart';

class RegisterPage extends StatefulWidget {
  final bool optionalLastName;
  const RegisterPage({
    super.key,
    this.optionalLastName = const bool.fromEnvironment(
      'ELYRII_OPTIONAL_LAST_NAME',
      defaultValue: true,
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
  bool _submitted = false;
  bool _consent = false;
  String? _message;
  @override
  void dispose() {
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
    final valid = validateArrivalForm(_form.currentState!);
    if (!_consent) {
      setState(
        () => _message = 'Lis les informations sur Elyrii et tes données avant de créer ton compte.',
      );
    }
    if (!valid || !_consent) return;
    FocusScope.of(context).unfocus();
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
        context.l10n.checkEmail,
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
    return ArrivalFrame(
      title: 'Créer un compte',
      decor: MascotDecor.clearing,
      bubble: 'Inscris-toi avec ton email.',
      onBack: () => context.go(AppRoutes.login),
      onInfo: () => showArrivalInfo(
        context,
        context.l10n.accountInfo,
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
                label: context.l10n.firstName,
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
                  label: context.l10n.lastName,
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
                label: context.l10n.email,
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
              NewPasswordFields(
                password: _password,
                confirmation: _confirmation,
                label: context.l10n.password,
                enabled: !busy,
                onSubmit: _register,
              ),
              const SizedBox(height: AppDimensions.spacing12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _consent,
                    shape: const CircleBorder(),
                    semanticLabel: context.l10n.confirmInformation,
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
                            context.l10n.aboutElyrii,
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
                            context.l10n.dataUse,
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
                label: context.l10n.register,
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
                    child: Text(context.l10n.signIn),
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
