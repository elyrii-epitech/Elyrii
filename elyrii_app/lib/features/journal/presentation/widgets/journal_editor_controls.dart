part of 'journal_editor_sheet.dart';

InputDecoration _bare(String hint, TextStyle hintStyle) => InputDecoration(
  hintText: hint,
  hintStyle: hintStyle,
  isCollapsed: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: EdgeInsets.zero,
);

extension _JournalEditorControls on _JournalEditorSheetState {
  Widget _head(bool dark, String date) => Row(
    spacing: AppDimensions.spacing4,
    children: [
      IconButton(
        tooltip: 'Fermer l’éditeur',
        onPressed: _close,
        constraints: const BoxConstraints.tightFor(
          width: AppDimensions.controlSize,
          height: AppDimensions.controlSize,
        ),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: dark ? AppColors.cardDark : AppColors.cardLight,
        ),
        icon: Icon(
          Symbols.close_rounded,
          size: AppDimensions.iconSm,
          color: context.textPrimary,
        ),
      ),
      Expanded(
        child: Text(
          '${date[0].toUpperCase()}${date.substring(1)}',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.editorDate(color: context.textPrimary),
        ),
      ),
      if (MediaQuery.textScalerOf(context).scale(16) > 24 ||
          MediaQuery.sizeOf(context).width < 340)
        IconButton(
          tooltip: _doneLabel,
          onPressed: _isSaving ? null : _done,
          icon: const Icon(Icons.check_rounded),
        )
      else
        TextButton(
          onPressed: _isSaving ? null : _done,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacing4,
            ),
            foregroundColor: AppColors.primaryText(dark),
            textStyle: AppTextStyles.buttonSmall(),
          ),
          child: Text(_doneLabel),
        ),
    ],
  );

  Widget _promptChip(bool dark) {
    final prompt = _prompt;
    return Material(
      color: _inline
          ? AppColors.journalTool(dark)
          : AppColors.journalPrompt(dark),
      borderRadius: BorderRadius.circular(AppDimensions.radius14),
      child: InkWell(
        onTap: _pickPrompt,
        borderRadius: BorderRadius.circular(AppDimensions.radius14),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.spacing12,
            vertical: AppDimensions.spacing8,
          ),
          child: Row(
            spacing: AppDimensions.spacing8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Symbols.lightbulb_rounded,
                size: AppDimensions.iconSm,
                color: _inline
                    ? context.textPrimary
                    : AppColors.journalAccent(dark),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppDimensions.spacing2,
                  children: [
                    Text(
                      prompt ?? journalFreePrompt,
                      style: AppTextStyles.promptChip(
                        color: _inline
                            ? context.textPrimary
                            : AppColors.journalAccent(dark),
                      ),
                    ),
                    if (prompt != null)
                      Text(
                        'Facultatif · toucher pour changer ou retirer',
                        style: AppTextStyles.bodySmall(
                          color: _inline
                              ? context.textPrimary
                              : context.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                Icons.expand_more_rounded,
                size: AppDimensions.iconSm,
                color: context.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(bool dark) {
    final hint = _mutedInk();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Titre optionnel',
          child: TextField(
            controller: _titleController,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _bodyFocus.requestFocus(),
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            style: AppTextStyles.titleLarge(color: context.textPrimary),
            cursorColor: _inline
                ? context.textPrimary
                : AppColors.primaryText(dark),
            decoration: _bare(
              'Titre (optionnel)',
              AppTextStyles.bodyLarge(color: hint),
            ),
          ),
        ),
        const SizedBox(height: AppDimensions.spacing20),
        ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppDimensions.journalBodyMinHeight,
          ),
          child: Semantics(
            label: 'Ta note',
            child: TextField(
              controller: _contentController,
              focusNode: _bodyFocus,
              autofocus: true,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: AppTextStyles.writingBody(color: context.textPrimary),
              cursorColor: _inline
                  ? context.textPrimary
                  : AppColors.primaryText(dark),
              decoration: _bare(
                'Écris ici…',
                AppTextStyles.writingBody(color: hint),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _toolbar(bool dark) {
    final mood = _mood;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _inline
            ? AppColors.journalTool(dark)
            : dark
            ? AppColors.glassBackgroundDark
            : AppColors.glassBackgroundLight,
        borderRadius: BorderRadius.circular(AppDimensions.radius24),
        border: Border.all(
          color: dark ? AppColors.glassBorderDark : AppColors.borderLight,
          width: .5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing8,
          vertical: AppDimensions.spacing4,
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppDimensions.spacing12,
          runSpacing: AppDimensions.spacing8,
          children: [
            ActionChip(
              onPressed: _pickMood,
              tooltip: 'Choisir une humeur',
              avatar: mood == null
                  ? Icon(
                      Symbols.sentiment_calm_rounded,
                      size: AppDimensions.iconSm,
                      color: AppColors.primaryText(dark),
                    )
                  : JournalMoodDot(mood),
              label: Text(mood?.label ?? 'Humeur'),
              labelStyle: AppTextStyles.labelMedium(color: context.textPrimary),
              backgroundColor: dark ? AppColors.cardDark : AppColors.cardLight,
              side: BorderSide.none,
              shape: const StadiumBorder(),
            ),
            ValueListenableBuilder(
              valueListenable: _contentController,
              builder: (context, value, _) {
                final words = journalWordCount(value.text);
                return Text(
                  '$words ${words == 1 ? 'mot' : 'mots'}',
                  style: AppTextStyles.labelSmall(color: _mutedInk()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _statusText() {
    if (_needsContent && !_draftFailed) {
      return 'Ajoute quelques mots pour enregistrer ta note.';
    }
    if (widget.provider.storageWarning case final warning?) return warning;
    if (_isSaving) return 'Enregistrement…';
    if (_hasChanges && _draftFailed) {
      return 'Brouillon non sauvegardé. Réessaie.';
    }
    if (_hasChanges && _saveFailed && _localRevision == _revision) {
      return 'Brouillon sur cet appareil. Réessaie pour le synchroniser.';
    }
    if (_hasChanges && _saveFailed) {
      return 'Enregistrement impossible. Réessaie.';
    }
    if (_hasChanges && _localRevision == _revision) {
      return 'Brouillon sur cet appareil';
    }
    if (_hasChanges) return 'Modifications non enregistrées';
    return _saved ? 'Enregistré automatiquement' : '';
  }

  Widget _status(bool dark) {
    final warning = widget.provider.storageWarning;
    final saved = _saved;
    final text = _statusText();
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: AppDimensions.spacing4,
        children: [
          if (saved && warning == null && !_isSaving)
            Icon(
              Symbols.check_circle_rounded,
              size: AppDimensions.spacing16,
              color: _mutedInk(),
            ),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: AppTextStyles.labelSmall(
                color: _inline
                    ? _mutedInk()
                    : _saveFailed || _draftFailed
                    ? AppColors.errorText(dark)
                    : context.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
