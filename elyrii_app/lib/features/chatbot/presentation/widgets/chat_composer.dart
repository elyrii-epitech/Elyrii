import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/localization/localization.dart';
import '../../../../core/widgets/text_fit.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';

class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSend,
    required this.bottomClearance,
    required this.availableHeight,
    required this.keyboardOpen,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback? onSend;
  final double bottomClearance;
  final double availableHeight;
  final bool keyboardOpen;
  static const double _chromeHeight =
      AppDimensions.spacing8 + 2 * AppDimensions.spacing4 + 2;

  static double _lineHeight(BuildContext context, TextStyle style) =>
      (MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!)
          .ceilToDouble();

  static double minimumHeight(
    BuildContext context, {
    required double bottomClearance,
  }) {
    final lineHeight = _lineHeight(context, AppTextStyles.bodyLarge());
    return _chromeHeight +
        bottomClearance +
        math.max(AppDimensions.controlSize, lineHeight);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = context.textPrimary;
    final inputStyle = AppTextStyles.bodyLarge(color: foreground);
    final fieldBudget = (availableHeight - bottomClearance - _chromeHeight)
        .clamp(0.0, double.infinity);
    final lineHeight = _lineHeight(context, inputStyle);
    final contentVerticalPadding = ((fieldBudget - lineHeight) / 2).clamp(
      0.0,
      AppDimensions.spacing12,
    );
    final inputHeight = (fieldBudget - 2 * contentVerticalPadding).clamp(
      0.0,
      double.infinity,
    );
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
            const SizedBox(width: AppDimensions.spacing12),
            Expanded(
              child: Semantics(
                label: context.l10n.chatField,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: fieldBudget),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final space =
                          constraints.maxWidth - 2 * AppDimensions.spacing8;
                      final hint =
                          [
                            context.l10n.messageHint,
                            context.l10n.messageShort,
                          ].firstWhere(
                            (text) =>
                                fitsOnOneLine(context, text, inputStyle, space),
                            orElse: () => context.l10n.write,
                          );
                      return TextField(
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
                          hintText: hint,
                          hintMaxLines: 1,
                          hintStyle: AppTextStyles.bodyLarge(
                            color: isDark
                                ? const Color(0xFFAAA9AF)
                                : const Color(0xFF6B6972),
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppDimensions.spacing8,
                            vertical: contentVerticalPadding,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppDimensions.spacing8),
            IconButton.filled(
              onPressed: onSend,
              tooltip: context.l10n.sendMessage,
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
