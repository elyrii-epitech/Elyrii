import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/mascot_animations.dart';
import '../../../../core/design_system/haptics/elyrii_haptics.dart';
import '../../../../core/localization/app_dates.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../dashboard/data/accueil_activities.dart';
import '../../../dashboard/domain/accueil_content.dart'
    show gratitudePrompt, positiveDayPrompt, positiveMomentQuestion;
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../mascot/presentation/providers/mascot_provider.dart';
import '../../domain/journal_feed.dart';
import '../providers/journal_provider.dart';
import 'journal_sheets.dart';
import 'journal_autosave.dart';

part 'journal_editor_controls.dart';

class JournalEditorSheet extends StatefulWidget {
  final JournalProvider provider;
  final JournalEntry? entry;
  final String? draftKey;
  final String? initialPrompt;
  final MoodType? initialMood;
  final VoidCallback? onClose;
  const JournalEditorSheet({
    super.key,
    required this.provider,
    this.entry,
    this.draftKey,
    this.initialPrompt,
    this.initialMood,
    this.onClose,
  });

  @override
  State<JournalEditorSheet> createState() => _JournalEditorSheetState();
}

class _JournalEditorSheetState extends State<JournalEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late String _lastTitle;
  late String _lastContent;
  late final _autosave = JournalAutosave(
    persistDraft: _persistDraft,
    save: _save,
  );
  int? _localRevision;
  bool _draftFailed = false;
  String _clientRequestId = const Uuid().v4();
  bool _hasChanges = false;
  bool _isSaving = false;
  bool _closing = false;
  String? _createdEntryId;
  bool _saveFailed = false;
  int _revision = 0;
  late String? _prompt = widget.initialPrompt;
  MoodType? _mood;
  bool _moodResolved = false;
  late final String _draftKey =
      widget.entry?.id ?? widget.draftKey ?? 'new:${const Uuid().v4()}';
  final _bodyFocus = FocusNode();
  bool _needsContent = false;
  bool get _saved =>
      !_hasChanges && (widget.entry != null || _createdEntryId != null);
  String get _doneLabel => _saved ? context.l10n.done : context.l10n.save;
  late final String? _draftOwner;
  bool get _sameAccount => mounted && widget.provider.owner == _draftOwner;
  bool get _isNew => widget.entry == null;
  bool get _inline => widget.onClose != null;
  Color _mutedInk() => _inline ? context.textSecondary : context.textTertiary;

  void _leave() {
    if (widget.onClose case final close?) {
      close();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _persistDraft() async {
    if (!_sameAccount) return;
    final revision = _revision;
    try {
      if (_isNew &&
          _titleController.text.trim().isEmpty &&
          _contentController.text.trim().isEmpty) {
        await widget.provider.deleteDraft(_draftKey);
        return;
      }
      await widget.provider.saveDraft(_draftKey, {
        'title': _titleController.text,
        'content': _contentController.text,
        'entryId': _createdEntryId,
        'clientRequestId': _clientRequestId,
        'mood': _mood?.name,
        'prompt': _prompt,
      });
    } catch (_) {
      if (_sameAccount && _revision == revision) {
        setState(() => _draftFailed = true);
      }
      return;
    }
    if (_sameAccount &&
        _revision == revision &&
        _hasChanges &&
        _draftOwner != null) {
      setState(() {
        _localRevision = revision;
        _draftFailed = false;
      });
    }
  }

  Future<void> _restoreDraft() async {
    try {
      final draft = await widget.provider.readDraft(_draftKey);
      if (!mounted || !_sameAccount || _revision != 0 || draft == null) return;
      final title = draft['title'] as String? ?? '';
      final content = draft['content'] as String? ?? '';
      if (_isNew && title.isEmpty && content.isEmpty) return;
      _lastTitle = title;
      _titleController.text = title;
      _lastContent = content;
      _contentController.text = content;
      _createdEntryId = draft['entryId'] as String?;
      _clientRequestId =
          draft['clientRequestId'] as String? ?? _clientRequestId;
      _mood = parseJournalMood(draft['mood'] as String?) ?? _mood;
      _prompt = draft['prompt'] as String? ?? _prompt;
      setState(() {
        _hasChanges = true;
        _localRevision = _revision;
      });
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    }
  }

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _draftOwner = widget.provider.owner;
    _titleController = TextEditingController(text: entry?.title ?? '');
    _contentController = TextEditingController(text: entry?.content ?? '');
    _lastTitle = _titleController.text;
    _lastContent = _contentController.text;
    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onTextChanged);
    if (!_isNew || widget.draftKey != null) unawaited(_restoreDraft());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_moodResolved) return;
    _moodResolved = true;
    _mood = widget.entry != null
        ? parseJournalMood(widget.entry!.mood)
        : widget.initialMood ??
              context.read<DashboardProvider?>()?.selectedMood;
  }

  @override
  void dispose() {
    _autosave.dispose();
    if (_hasChanges) unawaited(_persistDraft());
    _bodyFocus.dispose();
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final title = _titleController.text;
    final content = _contentController.text;
    if (title == _lastTitle && content == _lastContent) return;
    if (_needsContent && content.trim().isNotEmpty) {
      setState(() => _needsContent = false);
    }
    _lastTitle = title;
    _lastContent = content;
    _onChanged();
  }

  void _onChanged() {
    final refresh =
        !_hasChanges ||
        _localRevision == _revision ||
        _saveFailed ||
        _draftFailed;
    _revision++;
    _autosave.changed(closing: _closing);
    if (refresh) {
      setState(() {
        _hasChanges = true;
        _saveFailed = false;
        _draftFailed = false;
      });
    }
  }

  String get _effectiveTitle {
    final title = _titleController.text.trim();
    if (title.isNotEmpty) return title;
    return _isNew ? (_prompt ?? journalFallbackTitle) : widget.entry!.title;
  }

  Future<void> _save() async {
    if (!_sameAccount ||
        !_hasChanges ||
        _contentController.text.trim().isEmpty) {
      return;
    }
    final revision = _revision;
    bool success;
    setState(() => _isSaving = true);

    final title = _effectiveTitle;
    final content = _contentController.text.trim();
    final mood = _mood?.name ?? widget.entry?.mood;

    final id = widget.entry?.id ?? _createdEntryId;
    if (id != null) {
      success = await widget.provider.updateEntry(
        id,
        title: title,
        content: content,
        mood: mood,
      );
    } else {
      final complete =
          _prompt == gratitudePrompt ||
              _prompt == positiveMomentQuestion ||
              _prompt == positiveDayPrompt
          ? context.read<AccueilActivities?>()?.completionFor(
              AccueilRitual.gratitude,
            )
          : null;
      if (_localRevision != revision || _draftFailed) {
        _autosave.cancelDraft();
        await _persistDraft();
      }
      if (!_sameAccount) return;
      if (_draftFailed) {
        setState(() {
          _saveFailed = true;
          _isSaving = false;
        });
        return;
      }
      final created = await widget.provider.createEntry(
        clientRequestId: _clientRequestId,
        title: title,
        content: content,
        mood: mood,
      );
      _createdEntryId = created?.id;
      success = created != null;
      if (created != null &&
          (created.content != content ||
              created.title != title ||
              created.mood != mood)) {
        _revision++;
      }
      if (created != null && _sameAccount && complete != null) {
        unawaited(complete());
      }
      if (created != null && mounted && _sameAccount) {
        context.read<MascotProvider>().react(MascotAnimations.cozy);
      }
    }

    if (!_sameAccount) return;
    _autosave.cancelDraft();
    try {
      if (success && revision == _revision) {
        await widget.provider.deleteDraft(_draftKey);
      } else {
        await _persistDraft();
      }
    } catch (_) {
      if (_sameAccount) {
        setState(() {
          _isSaving = false;
          _hasChanges = true;
          _saveFailed = true;
        });
      }
      return;
    }
    if (!_sameAccount) return;
    setState(() {
      _hasChanges = !success || revision != _revision;
      _saveFailed = !success;
      _isSaving = false;
    });
    if (success && _hasChanges && !_closing) {
      _autosave.schedule(followUp: true);
    }
  }

  Future<bool> _confirmClose() async {
    if (_closing) return false;
    _closing = true;
    _autosave.pause();
    try {
      if (_autosave.pending case final pending?) await pending;
      if (!_sameAccount) return false;
      return await _resolveChanges();
    } finally {
      _closing = false;
    }
  }

  Future<bool> _resolveChanges() async {
    if (!_hasChanges) return true;
    final incomplete = _contentController.text.trim().isEmpty;
    if (incomplete && _isNew && _titleController.text.trim().isEmpty) {
      return _discardDraft();
    }
    final keepLocal =
        incomplete || (_saveFailed && _localRevision == _revision);
    final result = await showAppDialog<String>(
      context: context,
      title: context.l10n.unsaved,
      child: Text(
        incomplete
            ? 'Cette note n’a pas encore de texte. Garder un brouillon sur cet appareil ?'
            : keepLocal
            ? 'La synchronisation a échoué. Garder un brouillon sur cet appareil ?'
            : 'Enregistrer tes modifications avant de fermer ?',
      ),
      actions: [
        AppDialogAction(
          label: context.l10n.cancel,
          onPressed: () => Navigator.pop(context, 'cancel'),
        ),
        AppDialogAction(
          label: context.l10n.discard,
          isDestructive: true,
          onPressed: () => Navigator.pop(context, 'discard'),
        ),
        AppDialogAction(
          label: keepLocal ? context.l10n.keepDraft : context.l10n.save,
          isDefault: true,
          onPressed: () => Navigator.pop(context, 'save'),
        ),
      ],
    );
    if (!_sameAccount) return false;
    if (result == 'save') {
      if (keepLocal) {
        _autosave.cancelDraft();
        await _persistDraft();
        if (!_sameAccount || _draftFailed || _localRevision != _revision) {
          if (_sameAccount) setState(() => _draftFailed = true);
          return false;
        }
        _hasChanges = false;
        return true;
      }
      await _autosave.saveNow();
      return !_hasChanges;
    }
    if (result == 'discard') return _discardDraft();
    _autosave.schedule();
    return false;
  }

  Future<bool> _discardDraft() async {
    _autosave.cancelDraft();
    try {
      await widget.provider.deleteDraft(_draftKey);
    } catch (_) {
      if (_sameAccount) setState(() => _saveFailed = true);
      return false;
    }
    _hasChanges = false;
    return true;
  }

  Future<void> _close() async {
    ElyriiHaptics.light();
    if (await _confirmClose() && _sameAccount) _leave();
  }

  Future<void> _done() async {
    ElyriiHaptics.light();
    if (_closing || !_sameAccount) return;
    if (_contentController.text.trim().isEmpty) {
      if (_titleController.text.trim().isNotEmpty || !_isNew) {
        setState(() => _needsContent = true);
        _bodyFocus.requestFocus();
        return;
      }
      if (!_hasChanges || await _discardDraft()) {
        if (_sameAccount) _leave();
      }
      return;
    }
    _closing = true;
    _autosave.pause();
    try {
      await _autosave.saveNow();
      if (_sameAccount && _hasChanges && !_saveFailed) {
        await _autosave.saveNow();
      }
    } finally {
      _closing = false;
    }
    if (!mounted || !_sameAccount || _saveFailed) return;
    if (_hasChanges) {
      _autosave.schedule(followUp: true);
      return;
    }
    if (_createdEntryId != null || widget.entry != null) {
      showJournalToast(
        context,
        _isNew
            ? 'Ta note est enregistrée.'
            : 'Tes changements sont enregistrés.',
      );
    }
    _leave();
  }

  Future<void> _pickMood() async {
    final mood = await showJournalMoodPicker(context);
    if (mood == null || !mounted) return;
    setState(() => _mood = mood);
    _onChanged();
  }

  Future<void> _pickPrompt() async {
    final prompt = await showJournalPromptPicker(context);
    if (!_sameAccount || prompt == null) return;
    final next = prompt.isEmpty ? null : prompt;
    if (next == _prompt) return;
    setState(() => _prompt = next);
    if (_contentController.text.trim().isNotEmpty ||
        _titleController.text.trim().isNotEmpty) {
      _onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final date = AppDates.format(
      (widget.entry?.createdAt ?? DateTime.now()).toLocal(),
      'EEEE d MMMM',
    );
    if (_inline) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_close());
        },
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: AppDimensions.spacing16,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${date[0].toUpperCase()}${date.substring(1)}',
                      style: AppTextStyles.editorDate(
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.minimizeNote,
                    onPressed: _close,
                    style: IconButton.styleFrom(
                      foregroundColor: context.textPrimary,
                      backgroundColor: AppColors.journalTool(dark),
                    ),
                    icon: const Icon(Symbols.expand_less_rounded),
                  ),
                ],
              ),
              if (_isNew) _promptChip(dark),
              _page(dark),
              _toolbar(dark),
              _status(dark),
              JournalButton(
                label: _doneLabel,
                background: AppColors.primaryText(dark),
                foreground: AppColors.onTint(dark),
                onPressed: _isSaving ? null : _done,
              ),
            ],
          ),
        ),
      );
    }
    final available =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final compact = available < 440 || media.textScaler.scale(16) > 24;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_close());
      },
      child: Padding(
        padding: EdgeInsets.only(
          top:
              media.padding.top +
              (compact ? 0 : AppDimensions.accueilBarHeight),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppDimensions.maxContentWidth,
            ),
            child: Material(
              color: AppColors.sheetSurface(dark),
              shape: RoundedRectangleBorder(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppDimensions.radius30),
                ),
                side: dark
                    ? BorderSide.none
                    : const BorderSide(color: AppColors.borderLight),
              ),
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: context.l10n.writeJournal,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppDimensions.spacing20,
                    AppDimensions.spacing8,
                    AppDimensions.spacing20,
                    media.viewInsets.bottom +
                        media.padding.bottom +
                        (compact
                            ? AppDimensions.spacing8
                            : AppDimensions.spacing24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppDimensions.spacing8,
                    children: [
                      if (!compact) const JournalGrabber(),
                      _head(dark, date),
                      Expanded(
                        key: const ValueKey('journal-writing-area'),
                        child: SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: AppDimensions.spacing12,
                            children: [
                              if (_isNew) _promptChip(dark),
                              _page(dark),
                              if (compact) ...[_toolbar(dark), _status(dark)],
                            ],
                          ),
                        ),
                      ),
                      if (!compact) ...[_toolbar(dark), _status(dark)],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
