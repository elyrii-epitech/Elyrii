import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../app/app_dependencies.dart';
import '../../../core/config/api_config.dart';
import '../../../core/diagnostics/app_diagnostics.dart';
import '../../../core/export/private_export.dart';
import '../../../core/localization/localization.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_sheet_route.dart';
import '../../../core/widgets/document_link.dart';
import '../../../routes/app_routes.dart';
import '../../profile_setup/presentation/widgets/profile_controls.dart';
import '../providers/settings_provider.dart';

const exportConsent =
    'Le fichier contient tes notes et conversations lisibles. Choisis où le conserver ou le partager. Une copie temporaire sur cet appareil est supprimée après 24 heures au prochain lancement.';

Future<void> showProfileInfo(
  BuildContext context,
  String title,
  String message, {
  Uri? document,
}) async {
  await profileSheet<void>(
    context,
    title,
    Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            style: AppTextStyles.bodyMedium(color: sheet.textSecondary),
          ),
          if (document != null) DocumentLink(document),
          const SizedBox(height: AppDimensions.spacing16),
          ProfileButton(
            label: sheet.l10n.understood,
            filled: false,
            onPressed: () => Navigator.pop(sheet),
          ),
        ],
      ),
    ),
  );
}

Future<void> exportAccount(BuildContext context) async {
  final approved = await profileSheet<bool>(
    context,
    context.l10n.exportData,
    Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Exporte une copie de ton profil, de tes réglages, de ton journal, de tes conversations et de tes activités au format JSON.',
            style: AppTextStyles.bodyMedium(color: sheet.textPrimary),
          ),
          const SizedBox(height: AppDimensions.spacing16),
          Text(
            exportConsent,
            style: AppTextStyles.bodyMedium(color: sheet.textSecondary),
          ),
          const SizedBox(height: AppDimensions.spacing16),
          ProfileButton(
            label: sheet.l10n.export,
            onPressed: () => Navigator.pop(sheet, true),
          ),
        ],
      ),
    ),
  );
  if (approved != true || !context.mounted) return;
  final services = context.read<AppDependencies>();
  final owner = services.auth.accountId;
  final revision = services.auth.sessionRevision;
  if (owner == null) return;
  try {
    await services.chat.flushed;
    await services.user.flushed;
    await services.accueilActivities.flushed;
    final remote = await services.api.get(ApiConfig.userExportUrl);
    final local = await services.history.exportOwner(owner);
    final drafts = await services.journalStore.exportDrafts(owner);
    final journey = await services.parcours.exportOwner(owner);
    final home = await services.accueilActivities.exportOwner(owner);
    if (!context.mounted ||
        services.auth.accountId != owner ||
        revision != services.auth.sessionRevision) {
      return;
    }
    await PrivateExport.share(
      context,
      {
        'server': remote,
        'localConversations': local,
        'localDrafts': drafts,
        'localJourney': journey,
        'localHome': home,
      },
      title: 'Mes données Elyrii',
      isCurrentOwner: () =>
          services.auth.accountId == owner &&
          services.auth.sessionRevision == revision,
    );
  } catch (error) {
    if (context.mounted) {
      await showProfileInfo(
        context,
        context.l10n.exportUnavailable,
        error is ApiException
            ? error.message
            : 'Impossible de préparer ou partager le fichier. Réessaie.',
      );
    }
  }
}

Future<void> exportDiagnostics(BuildContext context) async {
  try {
    final data = await AppDiagnostics.export();
    if (context.mounted) {
      await PrivateExport.share(context, data, title: 'Diagnostic Elyrii');
    }
  } catch (_) {
    if (context.mounted) {
      await showProfileInfo(
        context,
        context.l10n.diagnosticsUnavailable,
        'Impossible de partager le diagnostic. Réessaie.',
      );
    }
  }
}

sealed class _DeletionChoice {
  const _DeletionChoice();
}

final class _ExportBeforeDeletion extends _DeletionChoice {
  const _ExportBeforeDeletion();
}

final class _ConfirmDeletion extends _DeletionChoice {
  final String password;
  const _ConfirmDeletion(this.password);
}

Future<void> confirmAccountDeletion(BuildContext context) async {
  final controller = TextEditingController();
  String? error;
  var allowClose = false;
  final route = AppSheetRoute<_DeletionChoice>(
    reduced: MediaQuery.disableAnimationsOf(context),
    canDismiss: () => allowClose,
    dragDismissible: false,
    cardOrigin: Offset.zero & MediaQuery.sizeOf(context),
    builder: (dialog) => Center(
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.spacing32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.maxContentWidth,
          ),
          child: Material(
            color: Colors.transparent,
            child: ProfileCard(
              color: AppColors.sheetSurface(
                Theme.of(dialog).brightness == Brightness.dark,
              ),
              radius: AppDimensions.radius28,
              padding: const EdgeInsets.all(AppDimensions.spacing24),
              child: StatefulBuilder(
                builder: (dialog, setState) => SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.delete_rounded,
                        color: AppColors.profileDanger(
                          Theme.of(dialog).brightness == Brightness.dark,
                        ),
                        size: AppDimensions.accueilHeaderControl,
                      ),
                      const SizedBox(height: AppDimensions.spacing12),
                      Text(
                        'Supprimer le compte ?',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.titleLarge(
                          color: dialog.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacing12),
                      Text(
                        "Ton profil, ton journal, tes défis et les conversations sur cet appareil seront supprimés. Tu peux exporter une copie avant de continuer.",
                        textAlign: TextAlign.center,
                        style: AppTextStyles.bodyMedium(
                          color: dialog.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacing12),
                      TextField(
                        controller: controller,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: dialog.l10n.password,
                          errorText: error,
                        ),
                        onChanged: (_) {
                          if (error != null) setState(() => error = null);
                        },
                      ),
                      const SizedBox(height: AppDimensions.spacing16),
                      ProfileButton(
                        label: dialog.l10n.exportFirst,
                        filled: false,
                        onPressed: () {
                          allowClose = true;
                          Navigator.pop(dialog, const _ExportBeforeDeletion());
                        },
                      ),
                      const SizedBox(height: AppDimensions.spacing8),
                      ProfileButton(
                        label: dialog.l10n.delete,
                        danger: true,
                        onPressed: () {
                          if (controller.text.trim().isEmpty) {
                            setState(
                              () => error =
                                  'Entre ton mot de passe pour confirmer.',
                            );
                            return;
                          }
                          allowClose = true;
                          Navigator.pop(
                            dialog,
                            _ConfirmDeletion(controller.text.trim()),
                          );
                        },
                      ),
                      TextButton(
                        onPressed: () {
                          allowClose = true;
                          Navigator.pop(dialog);
                        },
                        child: const Text('Annuler'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final choice = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  controller.dispose();
  if (!context.mounted || choice == null) return;
  if (choice is _ExportBeforeDeletion) {
    await exportAccount(context);
    return;
  }
  final password = (choice as _ConfirmDeletion).password;
  final user = context.read<UserProvider>();
  bool success = false;
  String? localError;
  try {
    success = await context.read<AppDependencies>().deleteAccount(password);
  } catch (_) {
    localError = 'Le compte a été supprimé, mais le nettoyage local a échoué. Redémarre Elyrii pour réessayer le nettoyage.';
  }
  if (!context.mounted) return;
  if (success) {
    context.go(AppRoutes.login);
    return;
  }
  await showProfileInfo(
    context,
    context.l10n.deleteFailed,
    localError ?? user.error ?? 'Impossible de supprimer le compte. Vérifie ton mot de passe et réessaie.',
  );
}
