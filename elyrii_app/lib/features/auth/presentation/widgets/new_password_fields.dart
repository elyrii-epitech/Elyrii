import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import 'arrival_widgets.dart';

class NewPasswordFields extends StatelessWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirmation,
    required this.label,
    required this.enabled,
    required this.onSubmit,
  });

  final TextEditingController password;
  final TextEditingController confirmation;
  final String label;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([password, confirmation]),
    builder: (context, child) {
      final matches =
          confirmation.text.isNotEmpty && confirmation.text == password.text;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArrivalField(
            controller: password,
            label: label,
            icon: Icons.lock_outline_rounded,
            password: true,
            enabled: enabled,
            autofillHints: const [AutofillHints.newPassword],
            validator: NewPassword.validate,
          ),
          const SizedBox(height: AppDimensions.spacing8),
          _PasswordRules(password.text),
          const SizedBox(height: AppDimensions.spacing12),
          ArrivalField(
            controller: confirmation,
            label: 'Confirmer le mot de passe',
            icon: matches
                ? Icons.check_circle_outline_rounded
                : Icons.lock_outline_rounded,
            password: true,
            enabled: enabled,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => onSubmit(),
            helperText: matches ? 'Les mots de passe correspondent.' : null,
            validator: (value) =>
                value != null && value.isNotEmpty && value == password.text
                ? null
                : 'Les mots de passe doivent être identiques.',
          ),
        ],
      );
    },
  );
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
