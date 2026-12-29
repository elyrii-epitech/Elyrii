part of 'dashboard_page.dart';

enum _DressingTab { colors, accessories, decor }

class _Dressing extends StatefulWidget {
  final ValueChanged<_LookPreview?> onPreview;
  final ValueChanged<bool> onBusy;
  const _Dressing({required this.onPreview, required this.onBusy});
  @override
  State<_Dressing> createState() => _DressingState();
}

class _DressingState extends State<_Dressing> {
  late MascotModel _draft;
  late MascotDecor _decor;
  late int _session;
  bool _initialized = false;
  bool _saving = false;
  String? _error;
  int _pop = 0;
  _DressingTab _tab = _DressingTab.colors;
  String _slot = 'Tête';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final mascot = context.read<MascotProvider>();
    _draft = mascot.mascot;
    _session = mascot.sessionRevision;
    _decor = context.read<AccueilActivities>().snapshot.decor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPreview(_LookPreview(_draft, _decor, _pop));
    });
  }

  void _edit(MascotModel model, {bool pop = true}) {
    setState(() {
      _draft = model;
      if (pop) _pop++;
      _error = null;
    });
    widget.onPreview(_LookPreview(_draft, _decor, _pop));
  }

  Future<void> _save() async {
    if (_saving) return;
    final mascot = context.read<MascotProvider>();
    final store = context.read<AccueilActivities>();
    final garden = context.read<GamificationProvider>();
    if (!garden.hasLoadedData ||
        garden.isLoading ||
        garden.error != null ||
        store.snapshot.isLoading) {
      return;
    }
    final count = garden.completedChallenges.length;
    if (!MascotDecorRules.isUnlocked(_decor, count)) return;
    setState(() => _saving = true);
    widget.onBusy(true);
    final saved = await mascot.saveCustomization(
      _draft,
      completedChallenges: count,
      expectedSessionRevision: _session,
      finalize: () async {
        if (mascot.sessionRevision != _session) return false;
        return store.setDecor(_decor, completedChallenges: count);
      },
    );
    if (!mounted) return;
    if (saved) {
      widget.onBusy(false);
      _saving = false;
      ElyriiHaptics.success();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    widget.onBusy(false);
    setState(() {
      _saving = false;
      _error =
          store.snapshot.error ??
          mascot.error ??
          'L’apparence n’a pas pu être enregistrée. Réessaie.';
    });
  }

  bool _isAccessoryLocked(MascotAccessory accessory, int count) =>
      !accessory.isUnlocked(count) &&
      !_draft.equippedCosmetics.contains(accessory.id);

  void _chooseAccessory(MascotAccessory accessory, int count) {
    if (_isAccessoryLocked(accessory, count)) {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_accessoryName(context, accessory)),
          content: Text(
            'Encore ${accessory.remainingChallenges(count)} défis pour le débloquer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('D’accord'),
            ),
          ],
        ),
      );
      return;
    }
    final equipped = _draft.equippedCosmetics.contains(accessory.id);
    final selection = _draft.equippedCosmetics
        .where(
          (id) => MascotAccessories.byId(id)?.category != accessory.category,
        )
        .toList();
    if (!equipped) selection.add(accessory.id);
    ElyriiHaptics.selection();
    _edit(
      _draft.copyWith(
        equippedCosmetics: MascotAccessories.sanitizeSelection(selection),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final garden = context.watch<GamificationProvider>();
    final store = context.watch<AccueilActivities>();
    final count = garden.completedChallenges.length;
    final known =
        garden.hasLoadedData &&
        !garden.isLoading &&
        garden.error == null &&
        !store.snapshot.isLoading;
    return PopScope(
      canPop: !_saving,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacing12,
            ),
            child: _SheetHeader(
              context.l10n.mascotAppearance,
              closeEnabled: !_saving,
              trailing: TextButton(
                key: const ValueKey('save_mascot_look'),
                onPressed: _saving || !known ? null : _save,
                child: Text(_saving ? '…' : context.l10n.save),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.spacing16,
              AppDimensions.spacing12,
              AppDimensions.spacing16,
              AppDimensions.spacing4,
            ),
            child: ProfileSegments<_DressingTab>(
              options: {
                _DressingTab.colors: context.l10n.colors,
                _DressingTab.accessories: context.l10n.accessories,
                _DressingTab.decor: context.l10n.decor,
              },
              selected: _tab,
              onChanged: (tab) {
                if (!_saving) setState(() => _tab = tab);
              },
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppDimensions.spacing16,
                AppDimensions.spacing16,
                AppDimensions.spacing16,
                MediaQuery.paddingOf(context).bottom + AppDimensions.spacing16,
              ),
              child: AbsorbPointer(
                absorbing: _saving,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) _InlineError(message: _error!),
                    if (!known) ...[
                      if (garden.isLoading || store.snapshot.isLoading)
                        const Center(child: CircularProgressIndicator()),
                      if (garden.error != null)
                        _InlineError(
                          message: garden.error!,
                          retry: () => garden.loadAll(force: true),
                        ),
                    ],
                    switch (_tab) {
                      _DressingTab.colors => _colors(context),
                      _DressingTab.accessories => _accessories(
                        context,
                        count,
                        known,
                      ),
                      _DressingTab.decor => _decors(context, count, known),
                    },
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _colors(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = MediaQuery.textScalerOf(context).scale(11) > 16.5
                ? 2
                : 4;
            final width =
                (constraints.maxWidth -
                    AppDimensions.spacing8 * (columns - 1)) /
                columns;
            return Wrap(
              spacing: AppDimensions.spacing8,
              runSpacing: AppDimensions.spacing12,
              children: [
                for (final theme in MascotThemes.all)
                  SizedBox(
                    width: width,
                    child: Semantics(
                      selected: theme.id == _draft.themeId,
                      child: AccessibleAction(
                        label: theme.localizedName(context),
                        onPressed: () => _edit(
                          _draft.copyWith(
                            themeId: theme.id,
                            appearance: MascotAppearance(
                              finish: _draft.appearance.finish,
                            ),
                          ),
                        ),
                        child: Column(
                          children: [
                            AnimatedContainer(
                              duration: _motion(context, AppMotion.presetRing),
                              curve: AppMotion.accueilEase,
                              width: 58,
                              height: 58,
                              padding: const EdgeInsets.all(
                                AppDimensions.spacing4,
                              ),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.id == _draft.themeId
                                      ? AppColors.primaryText(dark)
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: CustomPaint(
                                painter: _PalettePainter(theme.paletteColors),
                              ),
                            ),
                            const SizedBox(height: AppDimensions.spacing8),
                            Text(
                              theme.localizedName(context),
                              textAlign: TextAlign.center,
                              style: AppTextStyles.moodLabelSelected(
                                color: context.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppDimensions.spacing16),
        Text(
          'Finition',
          style: AppTextStyles.titleSmall(color: context.textPrimary),
        ),
        const SizedBox(height: AppDimensions.spacing8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final finish in MascotFinish.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.spacing2),
                  child: AccessibleAction(
                    label: switch (finish) {
                      MascotFinish.velours => context.l10n.velvet,
                      MascotFinish.satin => context.l10n.satin,
                      MascotFinish.porcelain => context.l10n.porcelain,
                    },
                    onPressed: () => _edit(
                      _draft.copyWith(
                        appearance: _draft.appearance.withFinish(finish),
                      ),
                      pop: false,
                    ),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(AppDimensions.spacing8),
                      decoration: BoxDecoration(
                        color: dark
                            ? AppColors.surfaceDark
                            : AppColors.cardLight,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radius16,
                        ),
                        border: Border.all(
                          color: _draft.appearance.finish == finish
                              ? AppColors.primaryText(dark)
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        switch (finish) {
                          MascotFinish.velours => context.l10n.velvet,
                          MascotFinish.satin => context.l10n.satin,
                          MascotFinish.porcelain => context.l10n.porcelain,
                        },
                        style: AppTextStyles.labelMedium(
                          color: context.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppDimensions.spacing12),
        _SmallButton(
          label: context.l10n.restoreAppearance,
          plain: true,
          onTap: () => _edit(MascotModel.defaultMascot()),
        ),
      ],
    );
  }

  Widget _accessories(BuildContext context, int count, bool known) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slots = [
      ('Tête', context.l10n.head, Symbols.face_rounded),
      ('Visage', context.l10n.face, Symbols.sentiment_satisfied_rounded),
      ('Cou', context.l10n.neck, Symbols.styler_rounded),
      ('Dos', context.l10n.backSlot, Symbols.backpack_rounded),
    ];
    final available = MascotAccessories.progression.where(
      (item) => item.category == _slot,
    );
    final unlocked = MascotAccessories.all
        .where((item) => item.isUnlocked(count))
        .length;
    final next = MascotAccessories.progression
        .where((item) => !item.isUnlocked(count))
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (slot, name, icon) in slots)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.spacing4),
                  child: AccessibleAction(
                    label: name,
                    onPressed: () => setState(() => _slot = slot),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppDimensions.spacing8,
                      ),
                      decoration: BoxDecoration(
                        color: dark
                            ? AppColors.surfaceDark
                            : AppColors.cardLight,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radius18,
                        ),
                        border: Border.all(
                          color: _slot == slot
                              ? AppColors.primaryText(dark)
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(icon, color: context.textSecondary),
                          const SizedBox(height: AppDimensions.spacing4),
                          Text(
                            name,
                            style: AppTextStyles.moodLabelSelected(
                              color: context.textPrimary,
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
        const SizedBox(height: AppDimensions.spacing16),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = MediaQuery.textScalerOf(context).scale(11) > 16.5
                ? 2
                : 4;
            final width =
                (constraints.maxWidth -
                    AppDimensions.spacing8 * (columns - 1)) /
                columns;
            return Wrap(
              spacing: AppDimensions.spacing8,
              runSpacing: AppDimensions.spacing12,
              children: [
                for (final item in available)
                  SizedBox(
                    width: width,
                    child: Semantics(
                      selected: _draft.equippedCosmetics.contains(item.id),
                      child: AccessibleAction(
                        label: known && _isAccessoryLocked(item, count)
                            ? context.l10n.lockedAccessory(
                                _accessoryName(context, item),
                                item.requiredChallenges,
                              )
                            : _accessoryName(context, item),
                        onPressed: known
                            ? () => _chooseAccessory(item, count)
                            : null,
                        child: Column(
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: dark
                                      ? AppColors.surfaceDark
                                      : AppColors.cardLight,
                                  borderRadius: BorderRadius.circular(
                                    AppDimensions.radius20,
                                  ),
                                  border: Border.all(
                                    color:
                                        _draft.equippedCosmetics.contains(
                                          item.id,
                                        )
                                        ? AppColors.primaryText(dark)
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Opacity(
                                      opacity:
                                          known &&
                                              !_isAccessoryLocked(item, count)
                                          ? 1
                                          : .35,
                                      child: Transform.scale(
                                        scale: 1.25,
                                        alignment: Alignment.topCenter,
                                        child: Image.asset(
                                          'assets/accessory_portraits/${item.id}.png',
                                          fit: BoxFit.cover,
                                          alignment: const Alignment(0, -0.88),
                                        ),
                                      ),
                                    ),
                                    if (known &&
                                        _isAccessoryLocked(item, count))
                                      const Center(
                                        child: Icon(
                                          Symbols.lock_rounded,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                      ),
                                    if (_draft.equippedCosmetics.contains(
                                      item.id,
                                    ))
                                      Positioned(
                                        top: AppDimensions.spacing4,
                                        right: AppDimensions.spacing4,
                                        child: Icon(
                                          Symbols.check_circle_rounded,
                                          color: AppColors.primaryText(dark),
                                          size: 20,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: AppDimensions.spacing4),
                            Text(
                              !known
                                  ? '…'
                                  : !_isAccessoryLocked(item, count)
                                  ? _accessoryName(context, item)
                                  : '${item.requiredChallenges} défis',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.moodLabelSelected(
                                color: known && !_isAccessoryLocked(item, count)
                                    ? context.textPrimary
                                    : context.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (known) ...[
          const SizedBox(height: AppDimensions.spacing16),
          _Surface(
            child: Row(
              children: [
                _SectionIcon(
                  icon: Symbols.lock_open_rounded,
                  color: AppColors.violet(dark),
                ),
                const SizedBox(width: AppDimensions.spacing12),
                Expanded(
                  child: Text(
                    '$unlocked sur ${MascotAccessories.all.length} débloqués${next == null ? '' : ' · ${next.name} dans ${next.remainingChallenges(count)} défis'}',
                    style: AppTextStyles.bodySmall(
                      color: context.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _decors(BuildContext context, int count, bool known) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - AppDimensions.spacing12) / 2;
        return Wrap(
          spacing: AppDimensions.spacing12,
          runSpacing: AppDimensions.spacing12,
          children: [
            for (final decor in MascotDecor.values)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: _decor == decor,
                  child: AccessibleAction(
                    label: known && !MascotDecorRules.isUnlocked(decor, count)
                        ? context.l10n.lockedDecor(
                            decor.localizedName(context),
                            MascotDecorRules.requiredChallenges(decor),
                          )
                        : decor.localizedName(context),
                    onPressed: !known
                        ? null
                        : () {
                            if (!MascotDecorRules.isUnlocked(decor, count)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Clairière · 10 défis terminés requis',
                                  ),
                                ),
                              );
                              return;
                            }
                            setState(() => _decor = decor);
                            widget.onPreview(
                              _LookPreview(_draft, _decor, _pop),
                            );
                          },
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: dark
                            ? AppColors.surfaceDark
                            : AppColors.cardLight,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radius20,
                        ),
                        border: Border.all(
                          color: _decor == decor
                              ? AppColors.primaryText(dark)
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 92,
                            child: Opacity(
                              opacity:
                                  known &&
                                      MascotDecorRules.isUnlocked(decor, count)
                                  ? 1
                                  : .45,
                              child: AccueilScene(
                                decor: decor,
                                thumbnail: true,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(
                              AppDimensions.spacing8,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: AppDimensions.spacing8,
                              children: [
                                Text(
                                  decor.localizedName(context),
                                  style: AppTextStyles.labelMedium(
                                    color: context.textPrimary,
                                  ),
                                ),
                                if (known &&
                                    !MascotDecorRules.isUnlocked(decor, count))
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Symbols.lock_rounded,
                                        size: 13,
                                        color: context.textTertiary,
                                      ),
                                      Text(
                                        '10 fleurs',
                                        style: AppTextStyles.ritualDetail(
                                          color: context.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PalettePainter extends CustomPainter {
  final List<Color> colors;
  const _PalettePainter(this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    for (var i = 0; i < 3; i++) {
      final sweep = i == 0 ? math.pi : math.pi / 2;
      canvas.drawArc(rect, start, sweep, true, Paint()..color = colors[i]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_PalettePainter old) => old.colors != colors;
}

String _accessoryName(BuildContext context, MascotAccessory item) =>
    switch (item.id) {
      'beret' => context.l10n.accessoryBeret,
      'beanie' => context.l10n.accessoryBeanie,
      'flower_crown' => context.l10n.accessoryFlowerCrown,
      'star_crown' => context.l10n.accessoryStarCrown,
      'moon_pin' => context.l10n.accessoryMoonPin,
      'graduate_cap' => context.l10n.accessoryGraduateCap,
      'laurel_crown' => context.l10n.accessoryLaurelCrown,
      'round_glasses' => context.l10n.accessoryRoundGlasses,
      'headphones' => context.l10n.accessoryHeadphones,
      'sleep_mask' => context.l10n.accessorySleepMask,
      'cheek_sparkle' => context.l10n.accessoryCheekSparkle,
      'cozy_scarf' => context.l10n.accessoryCozyScarf,
      'bow_tie' => context.l10n.accessoryBowTie,
      'leaf_pendant' => context.l10n.accessoryLeafPendant,
      'mini_backpack' => context.l10n.accessoryMiniBackpack,
      _ => item.name,
    };
