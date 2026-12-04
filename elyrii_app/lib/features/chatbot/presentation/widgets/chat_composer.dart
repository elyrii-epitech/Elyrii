import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';

class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onShowActions,
    required this.onSend,
    required this.bottomClearance,
    required this.availableHeight,
    required this.keyboardOpen,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onShowActions;
  final VoidCallback? onSend;
  final double bottomClearance;
  final double availableHeight;
  final bool keyboardOpen;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = context.textPrimary;
    final inputStyle = AppTextStyles.bodyLarge(color: foreground);
    const verticalPadding =
        AppDimensions.spacing8 +
        2 * AppDimensions.spacing4 +
        2 * AppDimensions.spacing12 +
        2;
    final inputHeight = (availableHeight - bottomClearance - verticalPadding)
        .clamp(0.0, double.infinity);
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(inputStyle.fontSize!) *
        inputStyle.height!;
    final maxLines = (inputHeight / lineHeight).floor().clamp(
      1,
      keyboardOpen && availableHeight < 300 ? 3 : 5,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppDimensions.spacing12,
        AppDimensions.spacing8,
        AppDimensions.spacing12,
        bottomClearance,
      ),
      child: Container(
        key: const ValueKey('chat-composer'),
        padding: const EdgeInsets.all(AppDimensions.spacing4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF252527) : const Color(0xFFF0F0F2),
          borderRadius: BorderRadius.circular(AppDimensions.radius28),
          border: Border.all(
            color: isDark ? const Color(0xFF39393C) : const Color(0xFFE2E2E6),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              onPressed: onShowActions,
              tooltip: 'Actions de conversation',
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: foreground,
              ),
              icon: const Icon(Icons.add_rounded, size: 28),
            ),
            Expanded(
              child: Semantics(
                label: 'Message à l’assistant IA',
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: inputHeight + 2 * AppDimensions.spacing12,
                  ),
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    minLines: 1,
                    maxLines: maxLines,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.newline,
                    cursorColor: isDark
                        ? AppColors.primaryDark
                        : AppColors.primary,
                    style: inputStyle,
                    decoration: InputDecoration(
                      hintText: 'Message à Elyrii',
                      hintMaxLines: 1,
                      hintStyle: AppTextStyles.bodyLarge(
                        color: isDark
                            ? const Color(0xFFAAA9AF)
                            : const Color(0xFF6B6972),
                      ),
                      // Override all form defaults: the pill is the only
                      // surface and border, including while focused.
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppDimensions.spacing8,
                        vertical: AppDimensions.spacing12,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppDimensions.spacing8),
            IconButton.filled(
              onPressed: onSend,
              tooltip: 'Envoyer le message',
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                backgroundColor: AppColors.primaryText(isDark),
                foregroundColor: isDark
                    ? AppColors.backgroundDark
                    : Colors.white,
                disabledBackgroundColor: isDark
                    ? const Color(0xFF353537)
                    : const Color(0xFFE1E1E5),
                disabledForegroundColor: isDark
                    ? const Color(0xFF77777D)
                    : const Color(0xFF99989F),
              ),
              icon: const Icon(Icons.arrow_upward_rounded, size: 23),
            ),
          ],
        ),
      ),
    );
  }
}
