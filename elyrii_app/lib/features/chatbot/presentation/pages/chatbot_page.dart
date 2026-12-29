import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design_system/haptics/elyrii_haptics.dart';
import '../../../../core/localization/app_dates.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_sheet_route.dart';
import '../../../../core/widgets/elyrii_page_header.dart';
import '../../../../core/widgets/glass/liquid_glass_button.dart';
import '../providers/chatbot_provider.dart';
import '../widgets/chat_composer.dart';
import '../widgets/chat_history_sheet.dart';
import '../widgets/chat_message_bubble.dart';
import '../widgets/chat_scene.dart';
import '../widgets/conversation_suggestions.dart';
import '../widgets/crisis_detection_banner.dart';
import '../widgets/ai_report_sheet.dart';
import '../widgets/emergency_resources_button.dart';
import '../widgets/typing_indicator.dart';

class ChatbotPage extends StatefulWidget {
  const ChatbotPage({super.key});
  @override
  State<ChatbotPage> createState() => _ChatbotPageState();
}

class _ChatbotPageState extends State<ChatbotPage> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  String? _editingSessionId;
  String _previousText = '';
  bool _hasText = false;
  final _submitting = <String?>{};
  int _draftRevision = 0;
  ({String? previous, String session, TextEditingValue draft})? _undo;
  bool _showCrisisBanner = false;
  bool _keyboardWasOpen = false;
  double _restingBottomInset = 0;
  int _lastMessageCount = 0;
  String? _lastSessionId;
  bool _loadingOlderMessages = false;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_handleTextChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  void _handleTextChanged() {
    final text = _textController.text;
    if (text == _previousText) return;
    _previousText = text;
    _draftRevision++;
    _undo = null;
    final hasText = text.trim().isNotEmpty;
    final showCrisisBanner = _showCrisisBanner || containsCrisisKeyword(text);
    if (_hasText != hasText || _showCrisisBanner != showCrisisBanner) {
      setState(() {
        _hasText = hasText;
        _showCrisisBanner = showCrisisBanner;
      });
    }
  }

  void _dismissKeyboard() {
    if (_focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    setState(() {
      if (_focusNode.hasFocus) {
        _editingSessionId = context.read<ChatbotProvider>().activeSessionId;
      }
    });
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    _scrollController.dispose();
    _focusNode
      ..removeListener(_handleFocusChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    final provider = context.read<ChatbotProvider>();
    final sessionId = provider.activeSessionId;
    if (text.isEmpty ||
        _submitting.contains(sessionId) ||
        provider.loadingSession) {
      return;
    }
    final draftRevision = _draftRevision;
    ElyriiHaptics.selection();
    setState(() => _submitting.add(sessionId));
    try {
      final accepted = await provider.sendMessage(text);
      if (!mounted || !accepted || provider.activeSessionId != sessionId) {
        return;
      }
      if (_draftRevision == draftRevision) {
        _textController.clear();
      }
      _scrollToLatestMessage();
    } finally {
      if (mounted) setState(() => _submitting.remove(sessionId));
    }
  }

  void _scrollToLatestMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients || !mounted) return;
      if (_scrollController.offset == 0) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(0);
        return;
      }
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _useSuggestion(String text) {
    _textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
  }

  Future<void> _startNewConversation() async {
    _focusNode.unfocus();
    final provider = context.read<ChatbotProvider>();
    final previous = provider.activeSessionId;
    final hasHistory = provider.messages.isNotEmpty;
    final draft = _textController.value;
    final revision = _draftRevision;
    await provider.startNewConversation();
    if (!mounted ||
        previous == provider.activeSessionId ||
        revision != _draftRevision) {
      return;
    }
    final session = provider.activeSessionId;
    _textController.clear();
    setState(() {
      _showCrisisBanner = false;
      _undo = session != null && draft.text.trim().isNotEmpty
          ? (
              previous: hasHistory ? previous : null,
              session: session,
              draft: draft,
            )
          : null;
    });
  }

  Future<void> _undoNewConversation() async {
    final undo = _undo;
    final provider = context.read<ChatbotProvider>();
    if (undo == null || provider.activeSessionId != undo.session) return;
    if (undo.previous case final previous?) {
      await provider.loadSession(previous);
      if (!mounted ||
          _undo != undo ||
          provider != context.read<ChatbotProvider>() ||
          (provider.activeSessionId != previous &&
              provider.activeSessionId != undo.session)) {
        return;
      }
    }
    _textController.value = undo.draft;
    _focusNode.requestFocus();
  }

  void _showHistory() {
    _focusNode.unfocus();
    ChatHistorySheet.show(context, onNewConversation: _startNewConversation);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = keyboardHeight > 0;
    if (keyboardOpen != _keyboardWasOpen) {
      _keyboardWasOpen = keyboardOpen;
      if (!_scrollController.hasClients ||
          _scrollController.position.extentBefore < 100) {
        _scrollToLatestMessage();
      }
    }
    final empty = context.select<ChatbotProvider, bool>(
      (provider) => provider.messages.isEmpty,
    );
    final loadingSession = context.select<ChatbotProvider, bool>(
      (provider) => provider.loadingSession,
    );
    final sessionId = context.select<ChatbotProvider, String?>(
      (provider) => provider.activeSessionId,
    );
    final showWelcomeScene =
        empty &&
        !_hasText &&
        !_focusNode.hasFocus &&
        !keyboardOpen &&
        (sessionId == null || _editingSessionId != sessionId);
    if (!keyboardOpen) {
      _restingBottomInset = MediaQuery.paddingOf(context).bottom;
    }
    final composerClearance =
        (_restingBottomInset + AppDimensions.spacing12 - keyboardHeight).clamp(
          AppDimensions.spacing8,
          double.infinity,
        );
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.capsuleCompact;
    final barHeight = ElyriiHeaderBar.extentOf(context);
    final minBodyHeight = ChatComposer.minimumHeight(
      context,
      bottomClearance: composerClearance,
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: AppColors.sectionBody(isDark),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ChatScene(
              showUndo: _undo != null && _undo!.session == sessionId,
              showWelcomeScene: showWelcomeScene,
              keyboardHeight: keyboardHeight,
              restingBottomInset: _restingBottomInset,
              barHeight: barHeight,
              minBodyHeight: minBodyHeight,
              motion: motion,
              header: ElyriiHeaderBar(
                showBand: !showWelcomeScene,
                title: 'Elyrii',
                leading: LiquidGlassIconButton(
                  tooltip: context.l10n.chatHistory,
                  icon: Icons.menu_rounded,
                  onPressed: _showHistory,
                ),
                actions: [
                  if (keyboardOpen || _focusNode.hasFocus)
                    LiquidGlassIconButton(
                      tooltip: context.l10n.closeKeyboard,
                      icon: Icons.keyboard_hide_rounded,
                      onPressed: _dismissKeyboard,
                    ),
                  LiquidGlassIconButton(
                    tooltip: context.l10n.newConversation,
                    icon: Icons.edit_square,
                    onPressed: _startNewConversation,
                  ),
                  const EmergencyResourcesButton(compact: true),
                ],
              ),
              child: _buildChatBody(
                composerClearance: composerClearance,
                sessionId: sessionId,
                loadingSession: loadingSession,
                showWelcomeScene: showWelcomeScene,
                keyboardOpen: keyboardOpen,
                motion: motion,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChatBody({
    required double composerClearance,
    required String? sessionId,
    required bool loadingSession,
    required bool showWelcomeScene,
    required bool keyboardOpen,
    required Duration motion,
  }) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.translucent,
            onTap: keyboardOpen || _focusNode.hasFocus
                ? _dismissKeyboard
                : null,
            child: LayoutBuilder(
              builder: (context, threadConstraints) => Column(
                children: [
                  Expanded(
                    child: Consumer<ChatbotProvider>(
                      builder: (context, provider, _) =>
                          provider.messages.isEmpty
                          ? AnimatedSwitcher(
                              duration: motion,
                              switchInCurve: Curves.easeOut,
                              switchOutCurve: Curves.easeIn,
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.center,
                                children: [
                                  for (final child in previous)
                                    ExcludeSemantics(
                                      child: IgnorePointer(child: child),
                                    ),
                                  ?current,
                                ],
                              ),
                              child: showWelcomeScene
                                  ? _buildWelcomeState()
                                  : _buildEmptyThread(),
                            )
                          : _buildConversation(provider),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: threadConstraints.maxHeight * .5,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Selector<ChatbotProvider, String?>(
                            selector: (_, provider) => provider.error,
                            builder: (_, error, _) => error == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppDimensions.spacing20,
                                      vertical: AppDimensions.spacing8,
                                    ),
                                    child: Semantics(
                                      liveRegion: true,
                                      container: true,
                                      child: Text(
                                        error,
                                        style: AppTextStyles.bodySmall(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          if (_undo != null && _undo!.session == sessionId)
                            Semantics(
                              liveRegion: true,
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    context.l10n.conversationOpened,
                                    style: AppTextStyles.bodySmall(
                                      color: context.textSecondary,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: loadingSession
                                        ? null
                                        : _undoNewConversation,
                                    child: Text(context.l10n.cancel),
                                  ),
                                ],
                              ),
                            ),
                          CrisisDetectionBanner(
                            visible: _showCrisisBanner,
                            onDismiss: () =>
                                setState(() => _showCrisisBanner = false),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ChatComposer(
          controller: _textController,
          focusNode: _focusNode,
          onSend:
              _hasText && !_submitting.contains(sessionId) && !loadingSession
              ? _sendMessage
              : null,
          bottomClearance: composerClearance,
          availableHeight: constraints.maxHeight,
          keyboardOpen: keyboardOpen,
        ),
      ],
    ),
  );

  static const _aiNotice =
      'Elyrii est une IA et ne remplace pas un professionnel de santé.';

  Widget _buildEmptyThread() => Center(
    child: SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(AppDimensions.pageHorizontalPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ChatMascotAvatar(),
          const SizedBox(height: AppDimensions.spacing12),
          Text(
            'De quoi veux-tu parler ?',
            textAlign: TextAlign.center,
            style: AppTextStyles.titleLarge(color: context.textPrimary),
          ),
          const SizedBox(height: AppDimensions.spacing8),
          Text(
            _aiNotice,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall(color: context.textSecondary),
          ),
        ],
      ),
    ),
  );

  Widget _buildWelcomeState() => LayoutBuilder(
    builder: (context, constraints) {
      const padding = EdgeInsets.fromLTRB(
        AppDimensions.pageHorizontalPadding,
        AppDimensions.accueilSectionGap,
        AppDimensions.pageHorizontalPadding,
        AppDimensions.spacing12,
      );
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - padding.vertical).clamp(
              0.0,
              double.infinity,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Discuter avec Elyrii',
                  style: AppTextStyles.pageTitle(color: context.textPrimary),
                ),
              ),
              const SizedBox(height: AppDimensions.spacing4),
              Text(
                'De quoi veux-tu parler ?',
                style: AppTextStyles.bodyLarge(color: context.textSecondary),
              ),
              const SizedBox(height: AppDimensions.spacing20),
              ConversationSuggestions(onSuggestionTap: _useSuggestion),
              const SizedBox(height: AppDimensions.spacing16),
              Text(
                _aiNotice,
                style: AppTextStyles.bodySmall(color: context.textTertiary),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildConversation(ChatbotProvider provider) {
    final messages = provider.messages;
    final olderOffset = provider.hasMoreMessages ? 1 : 0;
    final typingOffset = provider.isTyping ? 1 : 0;
    final itemCount = messages.length + olderOffset + typingOffset;
    if (_lastMessageCount != itemCount ||
        _lastSessionId != provider.activeSessionId) {
      final followLatest =
          _lastSessionId != provider.activeSessionId ||
          !_scrollController.hasClients ||
          _scrollController.position.extentBefore < 100;
      _lastMessageCount = itemCount;
      _lastSessionId = provider.activeSessionId;
      if (followLatest && !_loadingOlderMessages) _scrollToLatestMessage();
    }
    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.spacing12),
      itemCount: itemCount,
      findChildIndexCallback: (key) {
        if (key == const ValueKey('chat-typing')) {
          return typingOffset == 1 ? 0 : null;
        }
        if (key == const ValueKey('chat-older-page')) {
          return olderOffset == 1 ? itemCount - 1 : null;
        }
        if (key is! ValueKey<String>) return null;
        final index = provider.messageIndex(key.value);
        return index == null
            ? null
            : messages.length - 1 - index + typingOffset;
      },
      itemBuilder: (context, index) {
        if (typingOffset == 1 && index == 0) {
          return TypingIndicator(
            key: const ValueKey('chat-typing'),
            turn: provider.typingTurn,
          );
        }
        if (olderOffset == 1 && index == itemCount - 1) {
          return TextButton(
            key: const ValueKey('chat-older-page'),
            onPressed: provider.loadingOlder
                ? null
                : () => _loadOlder(provider),
            child: Text(
              provider.loadingOlder
                  ? context.l10n.loading
                  : context.l10n.olderMessages,
            ),
          );
        }
        final messageIndex = messages.length - 1 - index + typingOffset;
        final message = messages[messageIndex];
        final localDate = message.timestamp.toLocal();
        final showDate =
            messageIndex == 0 ||
            !DateUtils.isSameDay(
              localDate,
              messages[messageIndex - 1].timestamp.toLocal(),
            );
        return Column(
          key: ValueKey(message.id),
          children: [
            if (showDate) _buildDateLabel(localDate),
            ChatMessageBubble(
              key: ValueKey(message.id),
              delivery: message.delivery,
              onReport: message.isUser
                  ? null
                  : () => Navigator.of(context, rootNavigator: true).push<void>(
                      AppSheetRoute<void>(
                        reduced: MediaQuery.disableAnimationsOf(context),
                        builder: (_) => AiReportSheet(
                          message: message,
                          conversationId:
                              context.read<ChatbotProvider>().activeSessionId ??
                              'default',
                        ),
                      ),
                    ),
              onRetry: () =>
                  context.read<ChatbotProvider>().retryMessage(message.id),
              message: message.content,
              isUser: message.isUser,
              deliveryError: message.deliveryError,
            ),
          ],
        );
      },
    );
  }

  Future<void> _loadOlder(ChatbotProvider provider) async {
    if (_loadingOlderMessages || provider.loadingOlder) return;
    _loadingOlderMessages = true;
    await provider.loadOlderMessages();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadingOlderMessages = false;
    });
  }

  Widget _buildDateLabel(DateTime date) {
    final label = AppDates.chatDay(date, DateTime.now(), strings: context.l10n);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.spacing20),
      child: Text(
        label,
        style: AppTextStyles.bodySmall(color: context.textTertiary),
      ),
    );
  }
}
