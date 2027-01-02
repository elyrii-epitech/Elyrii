import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/mascot_themes.dart';
import '../../../../core/constants/avatar_options.dart';
import '../../../../core/constants/profile_option_labels.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/services/secure_storage_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/elyrii_mark.dart';
import '../../../../core/widgets/accueil_scene.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../../../routes/app_routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/widgets/arrival_widgets.dart';
import '../../../dashboard/data/accueil_activities.dart';
import '../../../dashboard/presentation/appearance_labels.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../mascot/data/models/mascot_appearance.dart';
import '../../../mascot/data/models/mascot_model.dart';
import '../../../mascot/presentation/providers/mascot_provider.dart';
import '../../../settings/models/user_profile.dart';
import '../../../settings/providers/settings_provider.dart';
import '../widgets/profile_controls.dart';

enum _Step {
  about('Ton profil', Icons.person_outline_rounded),
  goal('Choisis un objectif', Icons.favorite_outline_rounded),
  mood('Ton humeur', Icons.mood_rounded),
  look('Décor et tenue', Icons.checkroom_rounded);

  final String detail;
  final IconData icon;
  const _Step(this.detail, this.icon);

  String title(BuildContext context) => switch (this) {
    _Step.about => context.l10n.setupAbout,
    _Step.goal => context.l10n.yourGoal,
    _Step.mood => context.l10n.setupMood,
    _Step.look => context.l10n.setupLook,
  };
}

class ProfileSetupPage extends StatefulWidget {
  const ProfileSetupPage({super.key});
  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  _Step _step = _Step.about;
  final _aboutForm = GlobalKey<FormState>();
  final _lastName = TextEditingController();
  final _age = TextEditingController();
  final _pronouns = TextEditingController();
  final _bio = TextEditingController();
  bool _hydrated = false;
  bool _started = false;
  String? _pfp;
  bool _pfpChanged = false;
  String? _gender;
  String? _goal;
  MoodType? _mood;
  late MascotModel _draft;
  late MascotModel _original;
  late int _session;
  MascotDecor _decor = MascotDecor.arches;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = context.read<UserProvider>().profile;
    if (user != null) {
      _hydrateFrom(user);
    }
    final mascot = context.read<MascotProvider>();
    _draft = _original = mascot.mascot;
    _session = mascot.sessionRevision;
    _decor = context.read<AccueilActivities>().snapshot.decor;
  }

  void _hydrateFrom(UserProfile profile) {
    _lastName.text = profile.lastName ?? '';
    _age.text = profile.age?.toString() ?? '';
    _pronouns.text = profile.pronouns ?? '';
    _bio.text = profile.bio ?? '';
    _pfp = profile.pfp;
    _gender = normalizeProfileGender(profile.gender);
    _goal = profile.wellnessGoal;
    _hydrated = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<UserProvider>().profile;
    if (_hydrated || _started || _busy || profile == null) return;
    _hydrateFrom(profile);
  }

  @override
  void dispose() {
    for (final controller in [_lastName, _age, _pronouns, _bio]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final result = await context.push<String>(
      AppRoutes.avatarPicker,
      extra: _pfp,
    );
    if (mounted && result != kAvatarPickerCancelled) {
      setState(() {
        _pfp = result;
        _pfpChanged = true;
      });
    }
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_step.index > 0) {
      setState(() {
        _step = _Step.values[_step.index - 1];
        _error = null;
      });
    } else {
      await context.read<AuthProvider>().logout();
      if (mounted) context.go(AppRoutes.login);
    }
  }

  Future<void> _finish() async {
    await context.read<SecureStorageService>().setProfileSetupCompleted();
    if (!mounted) return;
    context.read<ValueNotifier<bool>?>()?.value = true;
    context.go(AppRoutes.home);
  }

  Future<void> _next({bool skip = false, bool skipAll = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _started = true;
    final user = context.read<UserProvider>();
    final dashboard = context.read<DashboardProvider>();
    try {
      if (skipAll) {
        await _finish();
        return;
      }
      if (!skip && _step == _Step.about) {
        if (!(_aboutForm.currentState?.validate() ?? true)) {
          return;
        }
        final lastName = _lastName.text.trim();
        final age = int.tryParse(_age.text.trim());
        final pronouns = _pronouns.text.trim();
        final bio = _bio.text.trim();
        final gender = _gender;
        final hasChanges =
            lastName.isNotEmpty ||
            age != null ||
            pronouns.isNotEmpty ||
            gender != null ||
            bio.isNotEmpty ||
            _pfpChanged;
        if (hasChanges) {
          final saved = await user.updateProfile(
            lastName: lastName.isEmpty ? null : lastName,
            age: age,
            pronouns: pronouns.isEmpty ? null : pronouns,
            gender: gender,
            bio: bio.isEmpty ? null : bio,
            pfp: _pfpChanged ? _pfp : null,
            clearPfp: _pfpChanged && _pfp == null && user.profile?.pfp != null,
          );
          if (!saved) {
            if (mounted) {
              setState(
                () => _error =
                    user.error ??
                    'Ton profil n’a pas été enregistré. Réessaie.',
              );
            }
            return;
          }
        }
      }
      if (!skip && _step == _Step.goal && _goal != null) {
        final saved = await user.updateProfile(wellnessGoal: _goal);
        if (!saved) {
          if (mounted) {
            setState(
              () => _error =
                  user.error ?? 'Ton profil n’a pas été enregistré. Réessaie.',
            );
          }
          return;
        }
      }
      if (!skip && _step == _Step.mood && _mood != null) {
        if (dashboard.selectedMood != _mood &&
            !await dashboard.selectMood(_mood!)) {
          if (mounted) {
            setState(
              () => _error =
                  dashboard.error ??
                  'Ton humeur n’a pas été enregistrée. Réessaie.',
            );
          }
          return;
        }
      }
      if (!mounted) return;
      if (_step == _Step.look) {
        final mascot = context.read<MascotProvider>();
        final store = context.read<AccueilActivities>();
        final saved = await mascot.saveCustomization(
          _draft,
          completedChallenges: 0,
          expectedSessionRevision: _session,
        );
        if (!mounted) return;
        if (!saved || !await store.setDecor(_decor, completedChallenges: 0)) {
          if (saved) {
            await mascot.saveCustomization(
              _original,
              completedChallenges: 0,
              expectedSessionRevision: _session,
            );
          }
          if (mounted) {
            setState(
              () => _error =
                  store.snapshot.error ??
                  mascot.error ??
                  'L’apparence n’a pas été enregistrée. Réessaie.',
            );
          }
          return;
        }
        await _finish();
      } else {
        setState(() => _step = _Step.values[_step.index + 1]);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'L’enregistrement n’a pas abouti. Réessaie.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? AppColors.primaryDark : AppColors.primary;
    final name = context.watch<UserProvider>().profile?.firstName?.trim() ?? '';
    final question = switch (_step) {
      _Step.about =>
        name.isEmpty
            ? 'Bienvenue.\nDis-m’en un peu plus sur toi (facultatif).'
            : 'Bienvenue, $name.\nDis-m’en un peu plus sur toi (facultatif).',
      _Step.goal => 'Qu’est-ce qui t’amène ici ?',
      _Step.mood => 'Comment tu te sens,\nlà, maintenant ?',
      _Step.look =>
        'Choisis l’apparence d’Elyrii.\nTu pourras la modifier plus tard.',
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ArrivalFrame(
        key: ValueKey(_step),
        title: _step == _Step.about
            ? 'Bienvenue sur Elyrii'
            : '${_step.index + 1} sur ${_Step.values.length}',
        onBack: _back,
        onInfo: () => showArrivalSteps(context),
        mascot: _draft,
        decor: _decor,
        scrollThreshold: _step == _Step.about
            ? AppDimensions.arrivalGoalThreshold
            : AppDimensions.arrivalStepThreshold,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: TextButton.icon(
                onPressed: () => showArrivalSteps(context),
                icon: Icon(_step.icon, size: AppDimensions.iconSm),
                label: Text(_step.title(context)),
              ),
            ),
            const SizedBox(height: AppDimensions.spacing12),
            LinearProgressIndicator(
              value: (_step.index + 1) / _Step.values.length,
              minHeight: AppDimensions.arrivalProgressHeight,
              color: accent,
              backgroundColor: AppColors.track(dark),
              borderRadius: BorderRadius.circular(AppDimensions.radius4),
            ),
            const SizedBox(height: AppDimensions.spacing8),
            Text(
              '${_step.index + 1} sur ${_Step.values.length} · ${_step.detail}',
              style: AppTextStyles.labelSmall(color: context.textTertiary),
            ),
            const SizedBox(height: AppDimensions.spacing16),
            ProfileCard(
              padding: const EdgeInsets.all(AppDimensions.spacing12),
              child: Row(
                children: [
                  const ElyriiMark(size: AppDimensions.journalTool),
                  const SizedBox(width: AppDimensions.spacing12),
                  Expanded(
                    child: Text(
                      question,
                      style: AppTextStyles.bodyLarge(
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.spacing16),
            switch (_step) {
              _Step.about => _about(dark),
              _Step.goal => _goals(dark),
              _Step.mood => _moods(dark),
              _Step.look => _look(dark),
            },
            ArrivalFeedback(_error),
            const SizedBox(height: AppDimensions.spacing16),
            ArrivalButton(
              label: _step == _Step.look
                  ? context.l10n.begin
                  : context.l10n.continueAction,
              icon: Icons.arrow_forward_rounded,
              busy: _busy,
              onPressed: _next,
            ),
            if (_step != _Step.look)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppDimensions.spacing12,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => _next(skip: true),
                    child: const Text('Passer'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _next(skipAll: true),
                    child: const Text('Tout passer'),
                  ),
                ],
              ),
            const SizedBox(height: AppDimensions.spacing12),
            if (_step == _Step.mood || _step == _Step.look)
              Text(
                switch (_step) {
                  _Step.mood => 'Tu pourras me le dire chaque jour.',
                  _Step.look =>
                    'Tu pourras modifier l’apparence depuis l’Accueil.',
                  _Step.about || _Step.goal => '',
                },
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall(color: context.textTertiary),
              ),
          ],
        ),
      ),
    );
  }

  static InputDecoration _aboutDecoration(
    String hint, {
    bool hideCounter = true,
  }) => InputDecoration(
    hintText: hint,
    hintMaxLines: 3,
    errorMaxLines: 3,
    filled: false,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    constraints: const BoxConstraints(minHeight: AppDimensions.controlSize),
    contentPadding: const EdgeInsets.symmetric(
      vertical: AppDimensions.spacing12,
    ),
    isDense: true,
    counterText: hideCounter ? '' : null,
  );

  Widget _aboutField(
    String label,
    TextEditingController controller, {
    required String hint,
    bool numeric = false,
    int? maxLength,
    int? minLines,
    int? maxLines = 1,
    bool hideCounter = true,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppDimensions.spacing16,
      vertical: AppDimensions.spacing12,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            label,
            style: AppTextStyles.titleSmall(color: context.textPrimary),
          ),
        ),
        const SizedBox(height: AppDimensions.spacing4),
        Semantics(
          label: label,
          child: TextFormField(
            controller: controller,
            enabled: !_busy,
            maxLength: maxLength,
            minLines: minLines,
            maxLines: maxLines,
            keyboardType: numeric
                ? TextInputType.number
                : (minLines != null && minLines > 1
                      ? TextInputType.multiline
                      : TextInputType.text),
            inputFormatters: numeric
                ? [FilteringTextInputFormatter.digitsOnly]
                : null,
            style: AppTextStyles.bodyMedium(color: context.textPrimary),
            decoration: _aboutDecoration(hint, hideCounter: hideCounter),
            validator: validator,
          ),
        ),
      ],
    ),
  );

  Widget _about(bool dark) => Form(
    key: _aboutForm,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: context.l10n.chooseAvatar,
              onPressed: _busy ? null : _pickAvatar,
              icon: UserAvatar(
                pfp: _pfp,
                name: context.watch<UserProvider>().profile?.displayName,
                size: AppDimensions.profileEditAvatar,
                showBorder: false,
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _pickAvatar,
              child: Text(context.l10n.chooseAvatar),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.spacing16),
        ProfileCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _aboutField(
                context.l10n.familyName,
                _lastName,
                hint: context.l10n.optional,
                maxLength: 80,
              ),
              const Divider(height: AppDimensions.profileHairline),
              _aboutField(
                context.l10n.age,
                _age,
                hint: context.l10n.optional,
                numeric: true,
                validator: (text) {
                  final trimmed = text?.trim() ?? '';
                  if (trimmed.isEmpty) return null;
                  final age = int.tryParse(trimmed);
                  return age == null || age < 1 || age > 120
                      ? 'Entre 1 et 120 ans.'
                      : null;
                },
              ),
              const Divider(height: AppDimensions.profileHairline),
              _aboutField(
                context.l10n.pronouns,
                _pronouns,
                hint: context.l10n.pronounsHint,
                maxLength: 80,
              ),
              const Divider(height: AppDimensions.profileHairline),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.spacing16,
                  vertical: AppDimensions.spacing12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExcludeSemantics(
                      child: Text(
                        context.l10n.gender,
                        style: AppTextStyles.titleSmall(
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacing4),
                    Semantics(
                      label: context.l10n.gender,
                      child: DropdownButtonFormField<String>(
                        initialValue: _gender,
                        isExpanded: true,
                        itemHeight: null,
                        decoration: _aboutDecoration(context.l10n.unspecified),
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
                              child: Text(profileOptionLabel(context, value)),
                            ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _gender = value),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppDimensions.spacing12),
        ProfileCard(
          padding: EdgeInsets.zero,
          child: _aboutField(
            context.l10n.bio,
            _bio,
            hint: context.l10n.optionalBioHint,
            maxLength: 200,
            minLines: 2,
            maxLines: 4,
            hideCounter: false,
          ),
        ),
      ],
    ),
  );

  Widget _goals(bool dark) => ProfileCard(
    padding: EdgeInsets.zero,
    child: RadioGroup<String>(
      groupValue: _goal,
      onChanged: (value) => setState(() {
        _started = true;
        _goal = value;
      }),
      child: Column(
        children: [
          for (final (index, goal) in wellnessGoals.indexed) ...[
            if (index > 0)
              const Divider(
                height: AppDimensions.borderWidthThin,
                indent: AppDimensions.spacing48,
              ),
            RadioListTile<String>(
              value: goal,
              enabled: !_busy,
              title: Text(
                profileOptionLabel(context, goal),
                style: AppTextStyles.titleSmall(color: context.textPrimary),
              ),
              secondary: Icon(
                const [
                  Icons.air_rounded,
                  Icons.bedtime_rounded,
                  Icons.spa_rounded,
                  Icons.self_improvement_rounded,
                  Icons.favorite_rounded,
                  Icons.explore_rounded,
                ][index],
                color: [
                  AppColors.teal(dark),
                  AppColors.violet(dark),
                  AppColors.green(dark),
                  AppColors.orange(dark),
                  AppColors.pink(dark),
                  AppColors.yellow(dark),
                ][index],
              ),
              controlAffinity: ListTileControlAffinity.trailing,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _moods(bool dark) => Column(
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final mood in MoodType.values)
            Expanded(
              child: Semantics(
                selected: _mood == mood,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppDimensions.radius14),
                  onTap: _busy ? null : () => setState(() => _mood = mood),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.spacing8,
                    ),
                    child: Column(
                      children: [
                        AnimatedScale(
                          scale: _mood == mood
                              ? AppDimensions.accueilMoodFaceSelectedScale
                              : 1,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.moodFaceTap,
                          curve: AppMotion.accueilEase,
                          child: Container(
                            width: AppDimensions.accueilMoodFace,
                            height: AppDimensions.accueilMoodFace,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: mood
                                  .colorFor(Theme.of(context).brightness)
                                  .withValues(alpha: _mood == mood ? 1 : .18),
                            ),
                            child: Icon(
                              mood.icon,
                              size: AppDimensions.meditationIcon,
                              color: _mood == mood
                                  ? AppColors.onTint(dark)
                                  : mood.colorFor(Theme.of(context).brightness),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacing8),
                        Text(
                          mood.localizedLabel(context),
                          style: AppTextStyles.labelSmall(
                            color: _mood == mood
                                ? context.textPrimary
                                : context.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppDimensions.spacing12),
      Text(
        'Choisis une humeur ou passe cette étape.',
        textAlign: TextAlign.center,
        style: AppTextStyles.bodyMedium(color: context.textSecondary),
      ),
      if (_mood == MoodType.verySad)
        TextButton(
          onPressed: () async {
            if (!await launchUrl(Uri(scheme: 'tel', path: '3114')) && mounted) {
              setState(
                () => _error = 'Appelle le 3114, gratuitement, à tout moment.',
              );
            }
          },
          child: Text(
            'Besoin d’aide maintenant ? 3114',
            style: AppTextStyles.bodyMedium(color: AppColors.helpInk(dark)),
          ),
        ),
    ],
  );

  Widget _look(bool dark) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Le décor',
        style: AppTextStyles.titleSmall(color: context.textPrimary),
      ),
      const SizedBox(height: AppDimensions.spacing8),
      Row(
        children: [
          for (final decor in const [
            MascotDecor.arches,
            MascotDecor.hills,
            MascotDecor.waves,
          ])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.spacing4),
                child: Semantics(
                  selected: _decor == decor,
                  child: InkWell(
                    onTap: _busy ? null : () => setState(() => _decor = decor),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: dark ? AppColors.cardDark : AppColors.cardLight,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radius14,
                        ),
                        border: Border.all(
                          width: AppDimensions.borderWidthMedium,
                          color: _decor == decor
                              ? (dark
                                    ? AppColors.primaryDark
                                    : AppColors.primary)
                              : Colors.transparent,
                        ),
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            height: AppDimensions.arrivalDecorHeight,
                            width: double.infinity,
                            child: AccueilScene(decor: decor, thumbnail: true),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(
                              AppDimensions.spacing8,
                            ),
                            child: Text(
                              decor.localizedName(context),
                              style: AppTextStyles.labelSmall(
                                color: context.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppDimensions.spacing16),
      Text(
        'Ses couleurs',
        style: AppTextStyles.titleSmall(color: context.textPrimary),
      ),
      const SizedBox(height: AppDimensions.spacing12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final theme in const [
            MascotThemes.nature,
            MascotThemes.cosmic,
            MascotThemes.zen,
            MascotThemes.sakura,
          ])
            Expanded(
              child: Semantics(
                selected: _draft.themeId == theme.id,
                child: InkWell(
                  onTap: _busy
                      ? null
                      : () => setState(
                          () => _draft = _draft.copyWith(
                            themeId: theme.id,
                            appearance: MascotAppearance.defaults,
                          ),
                        ),
                  child: Column(
                    children: [
                      Container(
                        width: AppDimensions.arrivalPalette,
                        height: AppDimensions.arrivalPalette,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: AppDimensions.borderWidthMedium,
                            color: _draft.themeId == theme.id
                                ? (dark
                                      ? AppColors.primaryDark
                                      : AppColors.primary)
                                : Colors.transparent,
                          ),
                        ),
                        child: ClipOval(
                          child: Row(
                            children: [
                              for (final color in theme.paletteColors)
                                Expanded(
                                  child: ColoredBox(
                                    color: color,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacing8),
                      Text(
                        theme.localizedName(context),
                        textAlign: TextAlign.center,
                        style: AppTextStyles.labelSmall(
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );
}
