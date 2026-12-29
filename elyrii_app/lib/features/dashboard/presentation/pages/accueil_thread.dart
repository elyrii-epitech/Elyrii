part of 'dashboard_page.dart';

class _ThreadCard extends StatelessWidget {
  final AccueilThread thread;
  final AccueilActivities store;
  final VoidCallback onChat;
  const _ThreadCard({
    required this.thread,
    required this.store,
    required this.onChat,
  });
  @override
  Widget build(BuildContext context) {
    final answer = store.snapshot.threadAnswers[thread.entryId];
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            thread.preamble,
            style: AppTextStyles.bodySmall(color: context.textTertiary),
          ),
          Container(
            margin: const EdgeInsets.symmetric(
              vertical: AppDimensions.spacing8,
            ),
            padding: const EdgeInsets.only(left: AppDimensions.spacing12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: AppColors.violet(
                    Theme.of(context).brightness == Brightness.dark,
                  ),
                  width: 2,
                ),
              ),
            ),
            child: Text(
              '« ${thread.quote} »',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium(color: context.textSecondary),
            ),
          ),
          Text(
            answer == null ? thread.question : threadReplyLine(answer.reply),
            style: AppTextStyles.titleSmall(color: context.textPrimary),
          ),
          const SizedBox(height: AppDimensions.spacing12),
          Wrap(
            spacing: AppDimensions.spacing8,
            runSpacing: AppDimensions.spacing8,
            children: [
              if (answer == null)
                for (final reply in ThreadReply.values)
                  _SmallButton(
                    label: reply == ThreadReply.ratherGood
                        ? context.l10n.good
                        : context.l10n.moodNeutral,
                    onTap: store.snapshot.isWriting
                        ? null
                        : () => store.answerThread(
                            entryId: thread.entryId,
                            reply: reply,
                          ),
                  ),
              _SmallButton(
                label: context.l10n.talkItOver,
                plain: answer != null,
                onTap: onChat,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

BoxDecoration _cardDecoration(
  BuildContext context,
  double radius, {
  bool soft = false,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: soft
        ? Color.alphaBlend(
            AppColors.pink(dark).withValues(alpha: dark ? .17 : .13),
            dark ? const Color(0xFF15121F) : Colors.white,
          )
        : dark
        ? AppColors.surfaceDark
        : AppColors.surfaceLight,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: dark ? AppColors.borderDark : const Color(0x09140E30),
      width: .5,
    ),
    boxShadow: dark
        ? null
        : const [
            BoxShadow(
              color: Color(0x0A140E30),
              offset: Offset(0, 1),
              blurRadius: 2,
            ),
            BoxShadow(
              color: Color(0x0B140E30),
              offset: Offset(0, 8),
              blurRadius: 24,
            ),
          ],
  );
}
