import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../../core/content/account_information.dart';
import '../../../core/services/daily_reminder.dart';
import '../../../core/design_system/haptics/elyrii_haptics.dart';
import '../../../core/localization/localization.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/pushed_page.dart';
import '../../../routes/app_routes.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../../profile_setup/presentation/widgets/profile_controls.dart';
import '../providers/settings_provider.dart';
import 'account_sheets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _version = 'Chargement…';
  TimeOfDay? _scheduled;
  bool? _reminderReady;
  bool _savingReminder = false;

  Future<void> _loadReminder() async {
    try {
      if (_reminderReady == false) setState(() => _reminderReady = null);
      final active = await DailyReminder.instance.scheduledTime();
      if (mounted) {
        setState(() {
          _scheduled = active;
          _reminderReady = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _reminderReady = false);
    }
  }

  Future<void> _chooseTime() async {
    final auth = context.read<AuthProvider>();
    final session = auth.sessionRevision;
    final selected = await showTimePicker(
      context: context,
      initialTime: _scheduled ?? DailyReminder.defaultTime,
      helpText: context.l10n.reminderTime,
      confirmText: context.l10n.save,
    );
    if (!mounted ||
        auth.sessionRevision != session ||
        selected == null ||
        selected == _scheduled) {
      return;
    }
    await _toggleReminder(true, time: selected);
  }

  Future<void> _toggleReminder(
    bool enabled, {
    TimeOfDay time = DailyReminder.defaultTime,
  }) async {
    if (_savingReminder) return;
    setState(() => _savingReminder = true);
    try {
      if (enabled) {
        final allowed = await DailyReminder.instance.enable(time: time);
        if (!mounted) return;
        if (!allowed) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Autorise les notifications d’Elyrii dans les réglages de ton téléphone.',
              ),
            ),
          );
          return;
        }
      } else {
        await DailyReminder.instance.cancel();
      }
      if (mounted) setState(() => _scheduled = enabled ? time : null);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible de modifier le rappel. Réessaie.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingReminder = false);
    }
  }

  bool _deleting = false;
  bool _exporting = false;
  @override
  void initState() {
    super.initState();
    if (DailyReminder.supported) _loadReminder();
    PackageInfo.fromPlatform()
        .then((info) {
          if (mounted) setState(() => _version = info.version);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _version = 'Indisponible');
        });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserProvider>().loadSettings();
    });
  }

  Future<void> _delete() async {
    setState(() => _deleting = true);
    await confirmAccountDeletion(context);
    if (mounted) setState(() => _deleting = false);
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    await exportAccount(context);
    if (mounted) setState(() => _exporting = false);
  }

  Future<void> _logout() async {
    final logout = await profileSheet<bool>(
      context,
      context.l10n.logoutTitle,
      Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Tes notes et ton historique sur cet appareil seront conservés pour ta prochaine connexion.',
              style: AppTextStyles.bodyMedium(color: sheet.textSecondary),
            ),
            const SizedBox(height: AppDimensions.spacing16),
            ProfileButton(
              label: sheet.l10n.signOut,
              danger: true,
              onPressed: () => Navigator.pop(sheet, true),
            ),
            const SizedBox(height: AppDimensions.spacing8),
            TextButton(
              onPressed: () => Navigator.pop(sheet, false),
              child: Text(sheet.l10n.cancel),
            ),
          ],
        ),
      ),
    );
    if (!mounted || logout != true) return;
    await context.read<AuthProvider>().logout();
    if (mounted) context.go(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    final settings = user.settings;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PushedPage(
      title: context.l10n.settings,
      scene: Landscape.stones,
      children: [
        if (user.error != null)
          Semantics(
            liveRegion: true,
            child: Column(
              children: [
                Text(
                  user.error!,
                  style: AppTextStyles.bodyMedium(
                    color: AppColors.errorText(dark),
                  ),
                ),
                TextButton(
                  onPressed: user.isLoading ? null : user.loadSettings,
                  child: Text(context.l10n.reloadSettings),
                ),
              ],
            ),
          ),
        ProfileSection(
          title: context.l10n.appearance,
          child: ProfileCard(
            child: ProfileSegments<String>(
              options: {
                'DARK': context.l10n.dark,
                'LIGHT': context.l10n.light,
                'SYSTEM': context.l10n.system,
              },
              selected: settings?.themeMode ?? 'SYSTEM',
              onChanged: settings == null
                  ? null
                  : (value) => user.updateSettings(themeMode: value),
            ),
          ),
        ),
        ProfileSection(
          title: context.l10n.languageTitle,
          footer: context.l10n.languageDetail,
          child: ProfileCard(
            child: ProfileSegments<String>(
              options: {'fr': context.l10n.french, 'en': context.l10n.english},
              selected: appLocale(settings?.language).languageCode,
              onChanged: settings == null
                  ? null
                  : (value) => user.updateSettings(language: value),
            ),
          ),
        ),
        ProfileSection(
          title: context.l10n.reminders,
          footer: DailyReminder.supported
              ? 'Le rappel est silencieux et reste sur cet appareil.'
              : null,
          child: ProfileGroup(
            children: [
              if (DailyReminder.supported)
                ProfileRow(
                  title: context.l10n.dailyReminder,
                  icon: Icons.notifications_none_rounded,
                  color: AppColors.teal(dark),
                  trailing: _reminderReady == null
                      ? const CupertinoActivityIndicator()
                      : _reminderReady == false
                      ? IconButton(
                          tooltip: context.l10n.readReminder,
                          onPressed: _loadReminder,
                          icon: const Icon(Icons.refresh_rounded),
                        )
                      : ProfileToggle(
                          value: _scheduled != null,
                          onChanged: _savingReminder ? null : _toggleReminder,
                        ),
                ),
              if (DailyReminder.supported && _scheduled != null)
                ProfileRow(
                  title: context.l10n.reminderTime,
                  value: _scheduled!.format(context),
                  icon: Icons.schedule_rounded,
                  color: AppColors.teal(dark),
                  onTap: _savingReminder ? null : _chooseTime,
                ),
              ProfileRow(
                title: context.l10n.haptics,
                icon: Icons.vibration_rounded,
                color: AppColors.pink(dark),
                trailing: ProfileToggle(
                  value: settings?.hapticsEnabled ?? true,
                  onChanged: settings == null
                      ? null
                      : (value) {
                          ElyriiHaptics.setEnabled(value);
                          user.updateSettings(hapticsEnabled: value);
                          if (value) ElyriiHaptics.medium();
                        },
                ),
              ),
            ],
          ),
        ),
        ProfileSection(
          title: context.l10n.about,
          child: ProfileGroup(
            children: [
              ProfileRow(
                title: context.l10n.version,
                icon: Icons.info_rounded,
                color: AppColors.violet(dark),
                value: _version,
              ),
              ProfileRow(
                title: context.l10n.aboutElyrii,
                icon: Icons.description_rounded,
                color: AppColors.violet(dark),
                onTap: () => showProfileInfo(
                  context,
                  context.l10n.aboutElyrii,
                  AccountInformation.service,
                  document: AccountInformation.termsUrl,
                ),
              ),
              ProfileRow(
                title: context.l10n.dataUse,
                icon: Icons.policy_rounded,
                color: AppColors.violet(dark),
                onTap: () => showProfileInfo(
                  context,
                  context.l10n.dataUse,
                  AccountInformation.data,
                  document: AccountInformation.privacyUrl,
                ),
              ),
              ProfileRow(
                title: context.l10n.diagnostics,
                icon: Icons.monitor_heart_rounded,
                color: AppColors.orange(dark),
                onTap: () async {
                  final export = await profileSheet<bool>(
                    context,
                    context.l10n.diagnostics,
                    Builder(
                      builder: (sheet) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ProfileGroup(
                            children: [
                              ProfileRow(
                                title: sheet.l10n.version,
                                icon: Icons.info_rounded,
                                color: AppColors.violet(dark),
                                value: _version,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppDimensions.spacing16),
                          Text(
                            'Événements techniques sans tes contenus ni tes identifiants',
                            style: AppTextStyles.bodyMedium(
                              color: sheet.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.spacing16),
                          ProfileButton(
                            label: sheet.l10n.exportTechnical,
                            onPressed: () => Navigator.pop(sheet, true),
                          ),
                        ],
                      ),
                    ),
                  );
                  if (context.mounted && export == true) {
                    await exportDiagnostics(context);
                  }
                },
              ),
            ],
          ),
        ),
        ProfileSection(
          title: context.l10n.account,
          child: ProfileGroup(
            children: [
              ProfileRow(
                title: context.l10n.exportData,
                icon: Icons.download_rounded,
                color: AppColors.green(dark),
                onTap: _exporting ? null : _export,
                trailing: _exporting
                    ? const CupertinoActivityIndicator()
                    : null,
              ),
              ProfileRow(
                title: context.l10n.signOut,
                icon: Icons.logout_rounded,
                color: AppColors.profileDanger(dark),
                destructive: true,
                onTap: _logout,
              ),
            ],
          ),
        ),
        ProfileGroup(
          children: [
            ProfileRow(
              title: context.l10n.deleteAccount,
              icon: Icons.delete_rounded,
              color: AppColors.pink(dark),
              destructive: true,
              onTap: _deleting ? null : _delete,
              trailing: _deleting ? const CupertinoActivityIndicator() : null,
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.spacing32),
        Text(
          'Elyrii · fait avec soin',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodySmall(color: context.textTertiary),
        ),
      ],
    );
  }
}
