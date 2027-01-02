import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/avatar_options.dart';
import '../../../../core/constants/profile_option_labels.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/pushed_page.dart';
import '../../../../core/widgets/section_status.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../../../routes/app_routes.dart';
import '../../../settings/providers/settings_provider.dart';
import '../widgets/profile_controls.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});
  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _form = GlobalKey<FormState>();
  final _firstFocus = FocusNode();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _age = TextEditingController();
  final _pronouns = TextEditingController();
  final _bio = TextEditingController();
  bool _initialized = false;
  bool _saving = false;
  String? _pfp;
  String? _gender;
  String? _goal;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<UserProvider>().profile;
    if (_initialized || profile == null) return;
    _firstName.text = profile.firstName ?? '';
    _lastName.text = profile.lastName ?? '';
    _age.text = profile.age?.toString() ?? '';
    _pronouns.text = profile.pronouns ?? '';
    _bio.text = profile.bio ?? '';
    _pfp = profile.pfp;
    _goal = profile.wellnessGoal;
    _gender = normalizeProfileGender(profile.gender);
    _initialized = true;
  }

  @override
  void dispose() {
    _firstFocus.dispose();
    for (final controller in [_firstName, _lastName, _age, _pronouns, _bio]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _avatar() async {
    final result = await context.push<String>(
      AppRoutes.avatarPicker,
      extra: _pfp,
    );
    if (mounted && result != kAvatarPickerCancelled) {
      setState(() => _pfp = result);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (_firstName.text.trim().isEmpty) {
      _firstFocus.requestFocus();
      profileToast(context, 'Ajoute ton prénom pour enregistrer.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final user = context.read<UserProvider>();
    final success = await user.updateProfile(
      firstName: _firstName.text.trim(),
      lastName: _lastName.text.trim().isEmpty ? null : _lastName.text.trim(),
      age: int.tryParse(_age.text),
      pfp: _pfp,
      clearPfp: _pfp == null && user.profile?.pfp != null,
      bio: _bio.text.trim(),
      gender: _gender,
      pronouns: _pronouns.text.trim(),
      wellnessGoal: _goal,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    profileToast(
      context,
      success ? 'Profil enregistré.' : user.error ?? 'Une erreur est survenue',
    );
    if (success) context.pop();
  }

  InputDecoration _decoration({required bool required}) => InputDecoration(
    hintText: required ? context.l10n.requiredField : context.l10n.optional,
    hintMaxLines: 2,
    errorMaxLines: 6,
    filled: false,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    contentPadding: const EdgeInsets.symmetric(
      vertical: AppDimensions.spacing12,
    ),
    isDense: true,
    counterText: '',
  );
  bool get _stackFields =>
      MediaQuery.textScalerOf(context).scale(14) > 18 ||
      MediaQuery.sizeOf(context).width < AppDimensions.dockMinWidth;

  Widget _identityRow(String label, Widget input) {
    final caption = ExcludeSemantics(
      child: Text(
        label,
        style: AppTextStyles.bodyMedium(color: context.textPrimary),
      ),
    );
    final field = Semantics(label: label.replaceAll(' *', ''), child: input);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.spacing16,
        vertical: AppDimensions.spacing8,
      ),
      child: _stackFields
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [caption, field],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: AppDimensions.profileFieldLabel,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: AppDimensions.spacing12,
                    ),
                    child: caption,
                  ),
                ),
                Expanded(child: field),
              ],
            ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    FocusNode? focus,
    bool numeric = false,
    bool required = false,
    int? maxLength,
    ValueChanged<String>? onChanged,
  }) => _identityRow(
    label,
    TextFormField(
      controller: controller,
      focusNode: focus,
      enabled: !_saving,
      textInputAction: TextInputAction.next,
      textCapitalization: numeric
          ? TextCapitalization.none
          : TextCapitalization.words,
      autofillHints: controller == _firstName
          ? const [AutofillHints.givenName]
          : controller == _lastName
          ? const [AutofillHints.familyName]
          : null,
      textAlign: _stackFields ? TextAlign.start : TextAlign.end,
      maxLength: maxLength,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      inputFormatters: numeric
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      style: AppTextStyles.bodyMedium(color: context.textPrimary),
      decoration: _decoration(required: required),
      autovalidateMode: required ? AutovalidateMode.onUserInteraction : null,
      onChanged: onChanged,
      validator: required
          ? (text) => (text?.trim().isEmpty ?? true)
                ? 'Ton prénom est obligatoire.'
                : null
          : numeric
          ? (text) {
              if (text == null || text.isEmpty) return null;
              final age = int.tryParse(text);
              return age == null || age < 1 || age > 120
                  ? 'Entre 1 et 120 ans.'
                  : null;
            }
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canSave = _initialized && _firstName.text.trim().isNotEmpty;
    return PushedPage(
      title: 'Mon profil',
      trailing: _saving
          ? const CupertinoActivityIndicator()
          : _stackFields
          ? IconButton(
              style: IconButton.styleFrom(
                backgroundColor: AppColors.glassSurface(context),
                foregroundColor: context.textPrimary,
              ),
              tooltip: context.l10n.save,
              onPressed: canSave ? _save : null,
              icon: const Icon(Icons.check_rounded),
            )
          : TextButton(
              onPressed: canSave ? _save : null,
              style: TextButton.styleFrom(
                backgroundColor: AppColors.glassSurface(context),
                side: BorderSide(
                  color: dark
                      ? AppColors.glassBorderDark
                      : AppColors.glassBorderLight,
                  width: AppDimensions.glassStroke,
                ),
              ),
              child: Text(
                context.l10n.save,
                style: AppTextStyles.pillLabel(
                  color: canSave ? context.textPrimary : context.textTertiary,
                ),
              ),
            ),
      children: [
        if (!_initialized)
          if (user.error == null)
            SectionStatus.loading(context.l10n.profileLoading)
          else
            SectionStatus.retry(user.error!, onRetry: user.loadProfile)
        else
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: TextButton(
                    onPressed: _saving ? null : _avatar,
                    child: Wrap(
                      spacing: AppDimensions.spacing12,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        UserAvatar(
                          pfp: _pfp,
                          name: user.profile?.displayName ?? '',
                          size: AppDimensions.profileEditAvatar,
                          showBorder: false,
                        ),
                        const Text("Changer l'avatar"),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppDimensions.spacing20),
                ProfileSection(
                  title: 'Identité',
                  footer: 'À part ton prénom, tout est facultatif.',
                  child: ProfileCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _field(
                          '${context.l10n.firstName} *',
                          _firstName,
                          focus: _firstFocus,
                          maxLength: 40,
                          required: true,
                          onChanged: (_) => setState(() {}),
                        ),
                        const Divider(height: AppDimensions.profileHairline),
                        _field(context.l10n.familyName, _lastName),
                        const Divider(height: AppDimensions.profileHairline),
                        _field(context.l10n.age, _age, numeric: true),
                        const Divider(height: AppDimensions.profileHairline),
                        _field(context.l10n.pronouns, _pronouns, maxLength: 80),
                        const Divider(height: AppDimensions.profileHairline),
                        _identityRow(
                          context.l10n.gender,
                          DropdownButtonFormField<String>(
                            initialValue: _gender,
                            isExpanded: true,
                            itemHeight: null,
                            isDense: !_stackFields,
                            decoration: _decoration(required: false),
                            style: AppTextStyles.bodyMedium(
                              color: _gender == null
                                  ? context.textSecondary
                                  : context.textPrimary,
                            ),
                            items: [
                              DropdownMenuItem<String>(
                                value: null,
                                child: Text(context.l10n.unspecified),
                              ),
                              for (final value in {...profileGenders, ?_gender})
                                DropdownMenuItem(
                                  value: value,
                                  child: Text(
                                    profileOptionLabel(context, value),
                                  ),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _gender = value),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ProfileCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        context.l10n.bio,
                        style: AppTextStyles.titleSmall(
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacing8),
                      TextFormField(
                        controller: _bio,
                        maxLength: 200,
                        minLines: 3,
                        maxLines: 5,
                        style: AppTextStyles.bodyMedium(
                          color: context.textPrimary,
                        ),
                        decoration: InputDecoration(
                          filled: false,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          hintText: context.l10n.bioHint,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppDimensions.spacing20),
                ProfileGroup(
                  children: [
                    ProfileRow(
                      title: 'Ton objectif',
                      icon: Icons.favorite_rounded,
                      color: AppColors.pink(dark),
                      value: _goal == null
                          ? null
                          : profileOptionLabel(context, _goal!),
                      onTap: () async {
                        final goal = await chooseWellnessGoal(context, _goal);
                        if (mounted && goal != null) {
                          setState(() => _goal = goal);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
