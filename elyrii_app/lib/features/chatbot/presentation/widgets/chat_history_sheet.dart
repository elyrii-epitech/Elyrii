import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design_system/haptics/elyrii_haptics.dart';
import '../../../../core/localization/app_dates.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_sheet_route.dart';
import '../../../../core/widgets/section_status.dart';
import '../../data/entities/chat_session.dart';
import '../providers/chatbot_provider.dart';

class ChatHistorySheet extends StatelessWidget {
  const ChatHistorySheet({super.key, this.onNewConversation});
  final VoidCallback? onNewConversation;

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onNewConversation,
  }) {
    unawaited(context.read<ChatbotProvider>().refreshHistory());
    return Navigator.of(context, rootNavigator: true).push<void>(
      AppSheetRoute<void>(
        reduced: MediaQuery.disableAnimationsOf(context),
        builder: (context) => AppSheetPanel(
          title: 'Historique',
          scrollable: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .7,
            child: ChatHistorySheet(onNewConversation: onNewConversation),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<ChatbotProvider>(
      builder: (context, provider, _) {
        final sessions = provider.conversations;
        final activeId = provider.activeSessionId;

        return CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: [
            if (provider.loadingSession || provider.loadingHistory)
              SliverToBoxAdapter(
                child: MediaQuery.disableAnimationsOf(context)
                    ? const SectionStatus.loading(
                        'Chargement de la conversation…',
                      )
                    : const LinearProgressIndicator(
                        semanticsLabel: 'Chargement de la conversation…',
                      ),
              ),
            if (sessions.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.spacing20,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () {
                        ElyriiHaptics.medium();
                        (onNewConversation ?? provider.startNewConversation)();
                        Navigator.pop(context);
                      },
                      child: Text(
                        'Nouvelle conversation',
                        style: AppTextStyles.titleSmall(
                          color: AppColors.readableAccent(
                            AppColors.primary,
                            isDark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (provider.error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.spacing20),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      provider.error!,
                      style: AppTextStyles.bodyMedium(
                        color: AppColors.errorText(isDark),
                      ),
                    ),
                  ),
                ),
              ),
            if (provider.hasLegacyHistory)
              SliverToBoxAdapter(
                child: TextButton.icon(
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Récupérer mon ancien historique'),
                  onPressed: () => _importLegacy(context, provider),
                ),
              ),
            if (sessions.isEmpty &&
                !provider.loadingHistory &&
                !provider.loadingSession &&
                provider.error == null)
              const SliverPadding(
                padding: EdgeInsets.all(AppDimensions.spacing20),
                sliver: SliverToBoxAdapter(
                  child: SectionStatus.empty(
                    'Aucune conversation pour le moment',
                    detail: 'Tu retrouveras tes échanges ici après ton premier message à Elyrii.',
                    icon: Icons.forum_outlined,
                  ),
                ),
              ),
            if (sessions.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.spacing20,
                  AppDimensions.spacing16,
                  AppDimensions.spacing20,
                  AppDimensions.spacing24,
                ),
                sliver: SliverList.separated(
                  itemCount: sessions.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppDimensions.spacing8),
                  itemBuilder: (context, index) {
                    final session = sessions[index];
                    final isActive = session.id == activeId;
                    return _buildSessionTile(
                      context,
                      provider: provider,
                      session: session,
                      isActive: isActive,
                      isDark: isDark,
                    );
                  },
                ),
              ),
            if (provider.hasMoreSessions)
              SliverToBoxAdapter(
                child: TextButton(
                  onPressed: provider.loadMoreSessions,
                  child: const Text('Conversations précédentes'),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height:
                    MediaQuery.paddingOf(context).bottom +
                    AppDimensions.spacing16,
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _importLegacy(
    BuildContext context,
    ChatbotProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Récupérer cet historique ?'),
        content: const Text(
          'Cet ancien historique est enregistré sur cet appareil sans compte associé. Confirme qu’il t’appartient avant de l’importer dans ton compte.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Importer'),
          ),
        ],
      ),
    );
    if (confirmed == true) await provider.importLegacyHistory();
  }

  Widget _buildSessionTile(
    BuildContext context, {
    required ChatbotProvider provider,
    required ChatSession session,
    required bool isActive,
    required bool isDark,
  }) {
    final title = session.messageCount == 0
        ? 'Conversation vide'
        : session.title;
    final subtitle = _relativeDate(session.updatedAt);

    return Semantics(
      button: true,
      selected: isActive,
      label: 'Conversation $title, $subtitle',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: provider.loadingSession
              ? null
              : () async {
                  ElyriiHaptics.selection();
                  final selected = await provider.loadSession(session.id);
                  if (selected && context.mounted) Navigator.pop(context);
                },
          borderRadius: BorderRadius.circular(AppDimensions.radius16),
          child: Material(
            color: isDark ? AppColors.cardDark : AppColors.cardLight,
            borderRadius: BorderRadius.circular(AppDimensions.radius16),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.spacing16,
                vertical: AppDimensions.spacing12,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppDimensions.radius16),
                border: isActive
                    ? Border.all(color: AppColors.primaryText(isDark))
                    : null,
              ),
              child: Row(
                children: [
                  Icon(
                    isActive ? Icons.chat_bubble_rounded : Icons.forum_outlined,
                    size: AppDimensions.iconSm,
                    color: isActive
                        ? AppColors.primaryText(isDark)
                        : (isDark
                              ? AppColors.iconDefaultDark
                              : AppColors.iconDefaultLight),
                  ),
                  const SizedBox(width: AppDimensions.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.titleSmall(
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacing2),
                        Text(
                          '$subtitle · ${session.messageCount} messages',
                          style: AppTextStyles.bodySmall(
                            color: context.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: context.textTertiary,
                    ),
                    tooltip: 'Supprimer la conversation',
                    onPressed: () =>
                        _confirmDelete(context, provider, session.id),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ChatbotProvider provider,
    String sessionId,
  ) async {
    ElyriiHaptics.light();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: const Text(
          'Cette conversation sera définitivement effacée de ton compte et de cet appareil.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await provider.deleteSession(sessionId);
    }
  }

  String _relativeDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Aujourd\'hui';
    if (diff == 1) return 'Hier';
    if (diff < 7) return 'Il y a $diff jours';
    return AppDates.format(date, 'd MMMM');
  }
}
