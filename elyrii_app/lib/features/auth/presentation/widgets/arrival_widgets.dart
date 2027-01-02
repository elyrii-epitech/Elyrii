import 'package:flutter/material.dart';

import '../../../../core/config/mascot_3d_config.dart';
import '../../../../core/config/mascot_animations.dart';
import '../../../../core/localization/localization.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/accessible_action.dart';
import '../../../../core/widgets/accueil_scene.dart';
import '../../../../core/widgets/app_sheet_route.dart';
import '../../../../core/widgets/atmosphere.dart';
import '../../../../core/widgets/document_link.dart';
import '../../../../core/widgets/glass_bar_button.dart';
import '../../../../core/widgets/mascot_contact_shadow.dart';
import '../../../../core/widgets/mascot_with_accessories.dart';
import '../../../../core/widgets/night_painter.dart';
import '../../../dashboard/data/accueil_activities.dart';
import '../../../mascot/data/models/mascot_model.dart';

Future<void> showArrivalInfo(
  BuildContext context,
  String title,
  String copy, {
  Uri? document,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  AppSheetRoute<void>(
    reduced: MediaQuery.disableAnimationsOf(context),
    builder: (sheetContext) => AppSheetPanel(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copy,
            style: AppTextStyles.bodyMedium(color: context.textSecondary),
          ),
          if (document != null) DocumentLink(document),
          const SizedBox(height: AppDimensions.spacing24),
          ArrivalButton(
            label: sheetContext.l10n.understood,
            onPressed: () => Navigator.pop(sheetContext),
          ),
        ],
      ),
    ),
  ),
);

void showArrivalSteps(BuildContext context) => showArrivalInfo(
  context,
  context.l10n.setup,
  'Complète ton profil, choisis ton objectif, ton humeur et l’apparence d’Elyrii. Toutes les questions sont facultatives.',
);

class ArrivalScene extends StatelessWidget {
  static final _defaultMascot = MascotModel.defaultMascot();
  final MascotDecor decor;
  final MascotModel? mascot;
  final bool launch;
  final double hop;
  final int reaction;
  const ArrivalScene({
    super.key,
    this.decor = MascotDecor.arches,
    this.mascot,
    this.launch = false,
    this.hop = 0,
    this.reaction = 0,
  });
  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.textScalerOf(context).scale(17) > 20 ||
        MediaQuery.sizeOf(context).width < AppDimensions.dockMinWidth;
    if (launch) {
      return LayoutBuilder(
        builder: (context, box) {
          final height = box.maxHeight.clamp(0.0, box.maxWidth * 1.36);
          final dark = Theme.of(context).brightness == Brightness.dark;
          final sky = AppColors.sectionSky(dark);
          final ground = AppColors.sectionBody(dark);
          final size = (height * .7).clamp(
            0.0,
            AppDimensions.arrivalLaunchHero,
          );
          final feet = height * (1 - _meadowLine);
          final head = feet + size * .7;
          return ColoredBox(
            color: sky,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const Atmosphere(
                        Landscape.meadow,
                        alignment: _meadowAlignment,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0, .19, .86, 1],
                            colors: [
                              sky,
                              sky.withValues(alpha: 0),
                              ground.withValues(alpha: 0),
                              ground,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (size > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: feet - size * _footInset,
                    child: Center(child: _character(context, size)),
                  ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top,
                  left: AppDimensions.spacing24,
                  right: AppDimensions.spacing24,
                  bottom: head + AppDimensions.spacing12,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'elyrii',
                        style: AppTextStyles.wordmark(
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    final size =
        AppDimensions.arrivalHeroSize - (compact ? AppDimensions.spacing48 : 0);
    final meadow = decor == MascotDecor.arches;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (meadow)
          const Atmosphere(Landscape.meadow, alignment: _meadowAlignment)
        else
          AccueilScene(decor: decor),
        Positioned(
          top: meadow
              ? AppDimensions.arrivalSceneHeight * _meadowLine -
                    size * (1 - _footInset)
              : AppDimensions.arrivalSheetTop - size,
          left: 0,
          right: 0,
          child: Center(child: _character(context, size)),
        ),
      ],
    );
  }

  static const _meadowLine = .83;
  static const _meadowAlignment = Alignment(0, 2 * _meadowLine - 1);
  static const _footInset = .115;

  Widget _character(BuildContext context, double size) {
    final shadowWidth = size * .48;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: size * _footInset - shadowWidth * .09,
            child: MascotContactShadow(
              width: shadowWidth,
              elevation: -hop / AppDimensions.accueilHopDistance,
              isDark: Theme.of(context).brightness == Brightness.dark,
            ),
          ),
          Transform.translate(
            offset: Offset(0, hop),
            child: MascotWithAccessories(
              config: const Mascot3DConfig(),
              width: size,
              height: size,
              mascot: mascot ?? _defaultMascot,
              animation: reaction == 0
                  ? MascotAnimations.idle
                  : MascotAnimations.greet,
              animationTrigger: reaction,
            ),
          ),
        ],
      ),
    );
  }
}

class ArrivalFrame extends StatefulWidget {
  final String title;
  final Widget child;
  final VoidCallback onBack;
  final VoidCallback? onInfo;
  final String? bubble;
  final MascotModel? mascot;
  final MascotDecor decor;
  final bool scene;
  final double scrollThreshold;
  const ArrivalFrame({
    super.key,
    required this.title,
    required this.child,
    required this.onBack,
    this.onInfo,
    this.bubble,
    this.mascot,
    this.decor = MascotDecor.arches,
    this.scene = true,
    this.scrollThreshold = AppDimensions.arrivalAuthThreshold,
  });
  @override
  State<ArrivalFrame> createState() => _ArrivalFrameState();
}

class _ArrivalFrameState extends State<ArrivalFrame>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _hop = AnimationController(
    vsync: this,
    duration: AppMotion.mascotHop,
  );
  late final _sceneMotion = Listenable.merge([_scroll, _hop]);
  int _reaction = 0;

  void _react() {
    setState(() => _reaction++);
    if (!MediaQuery.disableAnimationsOf(context)) _hop.forward(from: 0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final media = MediaQuery.of(context);
    final largeTitle = media.textScaler.scale(17) > 24;
    // Keep the scroll extent and the input subtree stable when the keyboard
    // opens. Moving the bar into the hero lets the focused field scroll clear.
    final scrollHeader =
        media.viewInsets.bottom > 0 || media.size.height < 400 || largeTitle;
    final header = SafeArea(
      bottom: false,
      child: AnimatedBuilder(
        animation: _scroll,
        builder: (context, _) {
          final band =
              _scroll.hasClients &&
              _scroll.offset >
                  (widget.scene
                      ? widget.scrollThreshold
                      : AppDimensions.spacing24);
          return AnimatedContainer(
            duration: reduced ? Duration.zero : AppMotion.bandFade,
            curve: AppMotion.accueilEase,
            color: band || media.highContrast
                ? AppColors.glassSurface(context)
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacing12,
              vertical: AppDimensions.spacing8,
            ),
            child: Row(
              children: [
                GlassBarButton(
                  tooltip: context.l10n.back,
                  onPressed: widget.onBack,
                  icon: Icons.chevron_left_rounded,
                ),
                if (largeTitle)
                  const Spacer()
                else
                  Expanded(
                    child: TextButton(
                      style: widget.scene
                          ? null
                          : TextButton.styleFrom(
                              backgroundColor: AppColors.sectionBody(dark)
                                  .withValues(alpha: .85),
                            ),
                      onPressed: widget.onInfo,
                      child: Text(
                        widget.title,
                        style: AppTextStyles.navTitle(
                          color: context.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                if (widget.onInfo != null)
                  GlassBarButton(
                    tooltip: context.l10n.aboutStep,
                    onPressed: widget.onInfo!,
                    icon: Icons.info_outline_rounded,
                  ),
              ],
            ),
          );
        },
      ),
    );
    final heroAction = widget.scene
        ? AccessibleAction(
            label: context.l10n.react,
            onPressed: _react,
            child: const SizedBox.expand(),
          )
        : null;
    return Scaffold(
      backgroundColor: AppColors.sectionBody(dark),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.maxContentWidth,
          ),
          child: SizedBox.expand(
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: NightPainter(dark)),
                  ),
                ),
                if (!widget.scene)
                  const SizedBox(
                    height:
                        AppDimensions.arrivalResetTop +
                        AppDimensions.sectionBodyOverlap,
                    child: Atmosphere(Landscape.stones),
                  ),
                if (widget.scene)
                  AnimatedBuilder(
                    animation: _sceneMotion,
                    builder: (context, _) {
                      final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                      final hop = AppMotion.accueilPop.transform(_hop.value);
                      return Transform.translate(
                        offset: Offset(0, reduced ? -offset : -offset * .45),
                        child: Opacity(
                          opacity:
                              (1 - offset / AppDimensions.arrivalHeroFadeRange)
                                  .clamp(0, 1),
                          child: SizedBox(
                            height:
                                AppDimensions.arrivalSceneHeight +
                                (widget.bubble == null
                                    ? 0
                                    : AppDimensions.spacing48),
                            child: ArrivalScene(
                              decor: widget.decor,
                              mascot: widget.mascot,
                              reaction: _reaction,
                              hop: reduced || !_hop.isAnimating
                                  ? 0
                                  : -AppDimensions.accueilHopDistance *
                                        (hop < .5 ? hop * 2 : 2 - hop * 2),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                SingleChildScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: widget.scene
                            ? AppDimensions.arrivalSheetTop
                            : AppDimensions.arrivalResetTop,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ?heroAction,
                            if (scrollHeader)
                              Align(
                                alignment: Alignment.topCenter,
                                child: header,
                              ),
                          ],
                        ),
                      ),
                      if (widget.bubble != null)
                        Center(
                          child: Container(
                            margin: const EdgeInsets.only(
                              bottom: AppDimensions.spacing12,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppDimensions.spacing16,
                              vertical: AppDimensions.spacing12,
                            ),
                            decoration: BoxDecoration(
                              color: dark
                                  ? AppColors.sheetDark
                                  : AppColors.cardLight,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radius18,
                              ),
                            ),
                            child: Text(
                              widget.bubble!,
                              style: AppTextStyles.bodyMedium(
                                color: context.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      Container(
                        constraints: const BoxConstraints(
                          minHeight: AppDimensions.arrivalMinBody,
                        ),
                        padding: const EdgeInsets.fromLTRB(
                          AppDimensions.spacing20,
                          AppDimensions.spacing24,
                          AppDimensions.spacing20,
                          AppDimensions.spacing48,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.sectionBody(dark),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(AppDimensions.radius30),
                          ),
                        ),
                        child: SafeArea(
                          top: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (largeTitle) ...[
                                Semantics(
                                  header: true,
                                  child: Text(
                                    widget.title,
                                    style: AppTextStyles.navTitle(
                                      color: context.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppDimensions.spacing16),
                              ],
                              widget.child,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!scrollHeader) header,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool validateArrivalForm(FormState form) {
  final invalid = form.validateGranularly();
  if (invalid.isEmpty) return true;
  final first = invalid.first;
  first.context
      .findAncestorStateOfType<_ArrivalFieldState>()
      ?._focus
      .requestFocus();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (first.mounted) Scrollable.ensureVisible(first.context, alignment: .25);
  });
  return false;
}

class ArrivalField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool password;
  final bool enabled;
  final String? helperText;
  final String? Function(String?)? validator;
  final List<String>? autofillHints;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  const ArrivalField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.password = false,
    this.enabled = true,
    this.helperText,
    this.validator,
    this.autofillHints,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.onChanged,
  });
  @override
  State<ArrivalField> createState() => _ArrivalFieldState();
}

class _ArrivalFieldState extends State<ArrivalField> {
  bool _visible = false;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppDimensions.radius14),
      borderSide: BorderSide.none,
    );
    final scale = MediaQuery.textScalerOf(context);
    final externalLabel = scale.scale(16) > 22;
    final labelClearance = scale.scale(16) * 2.6;
    final field = TextFormField(
      scrollPadding: EdgeInsets.fromLTRB(
        AppDimensions.spacing20,
        externalLabel ? labelClearance : AppDimensions.spacing20,
        AppDimensions.spacing20,
        AppDimensions.spacing20,
      ),
      focusNode: _focus,
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: widget.password && !_visible,
      autocorrect: !widget.password,
      enableSuggestions: !widget.password,
      keyboardType: widget.keyboardType,
      autofillHints: widget.autofillHints,
      validator: widget.validator,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onSubmitted,
      textInputAction: widget.textInputAction,
      style: AppTextStyles.bodyLarge(color: context.textPrimary),
      decoration: InputDecoration(
        labelText: externalLabel ? null : widget.label,
        helperText: widget.helperText,
        helperMaxLines: externalLabel ? 8 : 3,
        errorMaxLines: externalLabel ? 8 : 3,
        filled: true,
        fillColor: dark ? AppColors.cardDark : AppColors.cardLight,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(
            color: dark ? AppColors.primaryDark : AppColors.primary,
            width: AppDimensions.borderWidthMedium,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing12,
          vertical: AppDimensions.spacing16,
        ),
        prefixIcon: Icon(
          widget.icon,
          size: AppDimensions.iconSm,
          color: context.textTertiary,
        ),
        suffixIcon: widget.password
            ? IconButton(
                tooltip: _visible
                    ? context.l10n.hidePassword
                    : context.l10n.showPassword,
                onPressed: () => setState(() => _visible = !_visible),
                icon: Icon(
                  _visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: AppDimensions.iconSm,
                ),
              )
            : null,
      ),
    );
    if (!externalLabel) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            widget.label,
            style: AppTextStyles.bodyMedium(color: context.textPrimary),
          ),
        ),
        const SizedBox(height: AppDimensions.spacing4),
        Semantics(label: widget.label, child: field),
      ],
    );
  }
}

class ArrivalButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool secondary;
  final bool busy;
  final IconData? icon;
  const ArrivalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.secondary = false,
    this.busy = false,
    this.icon,
  });
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(
          double.infinity,
          AppDimensions.journalBigButton,
        ),
        backgroundColor: secondary
            ? (dark ? AppColors.cardDark : AppColors.cardLight)
            : (dark ? AppColors.primaryDark : AppColors.primary),
        foregroundColor: secondary
            ? context.textPrimary
            : AppColors.onTint(dark),
        textStyle: AppTextStyles.labelLarge(),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing20,
          vertical: AppDimensions.spacing12,
        ),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: AppDimensions.iconSm,
              child: CircularProgressIndicator(
                strokeWidth: AppDimensions.borderWidthMedium,
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(child: Text(label, textAlign: TextAlign.center)),
                if (icon != null) ...[
                  const SizedBox(width: AppDimensions.spacing8),
                  Icon(icon, size: AppDimensions.iconSm),
                ],
              ],
            ),
    );
  }
}

class ArrivalFeedback extends StatelessWidget {
  final String? message;
  const ArrivalFeedback(this.message, {super.key});
  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppDimensions.spacing12,
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              message!,
              style: AppTextStyles.bodyMedium(color: context.textSecondary),
            ),
          ),
        );
}
