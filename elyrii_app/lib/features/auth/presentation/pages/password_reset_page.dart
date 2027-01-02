import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/elyrii_mark.dart';
import '../../../../routes/app_routes.dart';
import '../widgets/arrival_widgets.dart';
import '../widgets/new_password_fields.dart';

enum _ResetStep { request, confirm, done }

class PasswordResetPage extends StatefulWidget {
  final String initialEmail;
  const PasswordResetPage({super.key, this.initialEmail = ''});
  @override
  State<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends State<PasswordResetPage> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  _ResetStep _step = _ResetStep.request;
  bool _busy = false;
  String? _error;
  String? _status;
  @override
  void dispose() {
    for (final field in [_email, _code, _password, _confirmation]) {
      field.dispose();
    }
    super.dispose();
  }

  void _backToLogin() {
    if (context.canPop()) {
      context.pop(_step == _ResetStep.done ? _email.text.trim() : null);
    } else {
      context.go(AppRoutes.login);
    }
  }

  Future<void> _submit() async {
    if (_busy || !validateArrivalForm(_form.currentState!)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = context.read<ApiClient>();
      if (_step == _ResetStep.confirm) {
        await api.post(
          '${ApiConfig.baseUrl}/auth/password-reset/confirm',
          auth: false,
          body: {'code': _code.text.trim(), 'password': _password.text},
        );
        if (!mounted) return;
        _password.clear();
        _confirmation.clear();
        _code.clear();
        setState(() {
          _step = _ResetStep.done;
          _status = null;
        });
      } else {
        await api.post(
          '${ApiConfig.baseUrl}/auth/password-reset/request',
          auth: false,
          body: {'email': _email.text.trim()},
        );
        if (mounted) {
          setState(() {
            _step = _ResetStep.confirm;
            _status = 'Si ce compte existe, un code a été envoyé. Il expire après 15 minutes.';
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Impossible de terminer la récupération. Réessaie.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ArrivalFrame(
    title: context.l10n.resetPassword,
    scene: false,
    onBack: _backToLogin,
    onInfo: () => showArrivalInfo(
      context,
      context.l10n.resetPassword,
      'Utilise le code reçu par email pour choisir un nouveau mot de passe. Il expire après 15 minutes.',
    ),
    child: AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          key: ValueKey(_step),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: ElyriiMark(size: AppDimensions.profileEditAvatar),
            ),
            const SizedBox(height: AppDimensions.spacing24),
            Text(
              _step == _ResetStep.done
                  ? 'Mot de passe modifié'
                  : _step == _ResetStep.confirm
                  ? context.l10n.newPassword
                  : 'Mot de passe oublié ?',
              textAlign: TextAlign.center,
              style: AppTextStyles.titleLarge(color: context.textPrimary),
            ),
            const SizedBox(height: AppDimensions.spacing12),
            Text(
              _step == _ResetStep.done
                  ? 'Tu peux te reconnecter avec ton nouveau mot de passe.'
                  : _step == _ResetStep.confirm
                  ? 'Colle le code reçu par email, puis choisis ton nouveau mot de passe.'
                  : 'Entre ton email pour recevoir un code de réinitialisation.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium(color: context.textSecondary),
            ),
            const SizedBox(height: AppDimensions.spacing24),
            ArrivalFeedback(_status),
            ArrivalFeedback(_error),
            if (_step == _ResetStep.request)
              ArrivalField(
                controller: _email,
                label: context.l10n.accountEmail,
                icon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                validator: (value) =>
                    Validators.isValidEmail(value?.trim() ?? '')
                    ? null
                    : 'Entre une adresse email valide.',
              ),
            if (_step == _ResetStep.confirm) ...[
              ArrivalField(
                controller: _code,
                label: context.l10n.emailCode,
                autofillHints: const [AutofillHints.oneTimeCode],
                icon: Icons.key_rounded,
                enabled: !_busy,
                validator: (value) =>
                    RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(value?.trim() ?? '')
                    ? null
                    : 'Colle le code complet reçu par email.',
              ),
              const SizedBox(height: AppDimensions.spacing12),
              NewPasswordFields(
                password: _password,
                confirmation: _confirmation,
                label: context.l10n.newPassword,
                enabled: !_busy,
                onSubmit: _submit,
              ),
            ],
            const SizedBox(height: AppDimensions.spacing12),
            if (_step != _ResetStep.done) ...[
              ArrivalButton(
                label: _step == _ResetStep.confirm
                    ? context.l10n.changePassword
                    : context.l10n.receiveCode,
                busy: _busy,
                onPressed: _submit,
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _step = _step == _ResetStep.confirm
                            ? _ResetStep.request
                            : _ResetStep.confirm;
                        _code.clear();
                        _password.clear();
                        _confirmation.clear();
                        _error = null;
                        _status = null;
                      }),
                child: Text(
                  _step == _ResetStep.confirm
                      ? 'Demander un nouveau code'
                      : 'J’ai déjà un code',
                ),
              ),
            ] else
              ArrivalButton(
                label: context.l10n.backToLogin,
                onPressed: _backToLogin,
              ),
          ],
        ),
      ),
    ),
  );
}
