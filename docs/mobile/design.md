# Mobile design system

The interface uses Material 3, bundled Poppins fonts, and shared Liquid Glass
components. `AppTheme` builds both themes from a shared set of component styles
and two color schemes. `ThemeProvider` persists the light, dark or system preference.

## Sources and components

| Source in `elyrii_app/lib` | Responsibility |
| --- | --- |
| `core/theme/app_colors.dart` | Palette and theme-aware text colors |
| `core/theme/app_text_styles.dart` | Poppins typography roles |
| `core/theme/app_dimensions.dart` | Spacing grid, radii, and sizes |
| `core/glass/elyrii_glass_surface.dart` and `glass_role.dart` | Shared material and glass roles |
| `core/widgets/glass/liquid_glass_button.dart` | Shared buttons |
| `core/widgets/pressable.dart` | Touch, keyboard, semantics, haptics and reduced motion for actions and dock items |
| `core/widgets/accessible_action.dart` | Focus rings and the minimum 48-point action target |
| `core/widgets/section_sky_header.dart` | Tab layout: painted header, compact bar and rounded content |
| `core/widgets/pushed_page.dart` | Pages opened above the tabs: Settings, Review, profile form, avatars |
| `core/widgets/elyrii_page_header.dart` | Header bar of the chat |
| `core/widgets/atmosphere.dart` | Painted scenes |
| `core/theme/app_motion.dart` | Shared durations and easing curves |
| `app/router/app_shell.dart` | Persistent navigation and dock |

Import buttons directly:

```dart
import 'package:elyrii_app/core/widgets/glass/liquid_glass_button.dart';
```

`LiquidGlassWidgets.initialize()` and `LiquidGlassWidgets.wrap` are configured
at startup. Screens use Elyrii primitives. `ElyriiGlassSurface` provides an
opaque surface in high contrast and a lightweight path for rows already
inside a sheet.

## Design tokens

Screens choose a token rather than a literal value. `lib/core/theme/` defines
sizes, weights, distances, and radii. `dart run tool/check_design_tokens.dart`,
run in CI, is a text scan: it rejects `fontSize`, `fontFamily`, `fontWeight`,
`circular(n)` radii, numeric margins/gaps (`EdgeInsets`, empty `SizedBox`,
`spacing`), and `AppColors.text*Light/Dark` outside the theme. It does not detect
icon/element sizes or named constants; those still require review.

Each typography role fixes its size and weight. Selection changes color rather
than weight; only a dialog's default action switches from `dialogAction` to
`labelLarge`. Défis, Journal, Méditer and Coach start with a painted scene that holds
the large `pageTitle`: it scales with text settings and wraps instead of shrinking.
On scroll, the same title appears centered in the bar as `navTitle`, as on
pushed pages and chat. Overlong bar titles end with an ellipsis.

These four tabs share `SectionTitleBand` for the compact title. It uses the navigation
glass surface and disables blur when high contrast is enabled. Journal reserves space
for the search button. The content sits on a rounded surface that overlaps the scene.

`SectionStatus` pairs short loading messages with a progress indicator or a
static icon under reduced motion. Empty states explain when content will
appear. Recoverable errors offer a visible retry action. Journal search uses
the same five mood faces as Home, with 48-point touch targets. The month
filter moves above the count on narrow screens or with enlarged text.

| Role | Size and weight | Use |
| --- | --- | --- |
| `wordmark` | 28, w500 | Elyrii name on the arrival screens |
| `pageTitle` | 28, w700 | Large tab title over the painted scene |
| `headlineMedium` | 28, w700 | Breathing phase during a session |
| `headlineSmall` | 24, w700 | Key figures, session countdown, day number in Journal |
| `titleLarge` | 20, w600 | Sheet, dialog and sign-in titles |
| `titleMedium` | 17, w700 | Section and primary card titles |
| `navTitle` | 17, w600 | Centered bar title |
| `titleSmall` | 15, w600 | Card and row titles |
| `bodyLarge` | 16, w400 | Reading, input, messages |
| `bodyMedium` | 14, w400 | Body text |
| `bodySmall` | 12, w500 | Secondary text |
| `labelLarge` | 15, w600 | Buttons and default dialog action |
| `dialogAction` | 15, w400 | Other dialog actions |
| `labelMedium` | 13, w600 | Chips and short labels |
| `overline` | 13, w700 | `Elyrii · IA` label above chat replies |
| `labelSmall` | 11, w500 | Captions, minimum size |
| `dockLabel` | 11, w500 | Dock tabs, zero letter spacing |

`app_text_styles.dart` also has a few roles made for one place, such as the journal
editor, the mood picker or the Home date.

## Dock

The dock has five tabs (Accueil, Défis, Journal, Méditer, Coach) and a separate round
button for the chat. Both are 64 points high. The button shows a 44-point picture of
Elyrii's head (`assets/brand/mascot_head.png`). The dock stays centered within the
600-point content column, with 16-point side margins and a 20-point bottom margin.
The first four tab icons are filled only when selected.

The navigation role of `ElyriiGlassSurface` applies blur 22, saturation 1.7, and a
0.5 border, without refraction. The dock adds its own tint and a shadow, and the page
fades out behind it. High contrast replaces the glass with an opaque surface, without
shadow.

Targets are at least 48 points. On a screen narrower than 360 points, or with text above
120%, the dock takes another form so that labels never shrink: a grid of 3 × 2
destinations when there is room (at least 360 × 640 points and text up to 200%),
otherwise a row that scrolls sideways. Press feedback retains a 0.96 scale, with no motion
when animations are disabled. The dock has no selection bounce or autonomous animation.

`assets/brand/mascot_nav.png` is the small Elyrii mark. Chat messages, the mood answer on
Home, account setup, password recovery and default avatars use it through `ElyriiMark`.

## Painted scenes

`Atmosphere` shows a picture from `assets/scenes/`, darkened in the dark theme:

| Scene | Where |
| --- | --- |
| `meadow` | First screen, sign-in, and Home with Arches |
| `trail` | Coach, and Home with Collines |
| `cove` | Chat, and Home with Vagues |
| `garden` | Défis, registration, and Home with Clairière |
| `window` | Journal |
| `lake` | Méditer and the running session |
| `canopy` | Profile, and pushed pages by default |
| `dawn` | Review |
| `stones` | Settings and password recovery |

## Colors, spacing and radii

Text colors come from `context.textPrimary`, `textSecondary`, and `textTertiary`,
which follow the current theme.

Spacing follows a 4-point grid, from `spacing2` to `spacing48`.
`pageHorizontalPadding` (20) frames each page. The end of a tab uses
`AppShell.bottomClearanceOf(context)`, which leaves room for the dock. `PushedPage` adds
the bottom inset and `spacing48` by itself. `controlSize` (48) sizes glass buttons and
balancing spacers; `buttonHeight` (48) sizes filled buttons.

Radii go from `radius4` to `radius38`, with `radius38` for the top corners of sheets,
`radius30` for the content over a scene, and `radiusPill` for capsules.

## Accessibility and adaptation

Preserve persistent labels, loading/selection states, and touch areas in shared
controls. Use theme colors and allow text growth; adapt columns and enable
scrolling instead of shrinking fonts to fit.

Animations respect system preferences. Keyboard, contrast, enlarged text, and
screen reader scenarios are described in the [accessibility protocol](accessibility.md).
Widget tests do not replace native component validation.

## Mascot

`Mascot3DViewer` and `MascotModelSurface` use `flutter_3d_controller` with a PNG
fallback. The body and accessories share one GLB scene. Visibility, lifecycle,
and motion preferences control the renderer; suspension and release prevent
continuous offscreen rendering.

[Accessories](mascot-accessories.md) and [motion](velours-motion.md) have their
own sources and rebuilding tools. Bundled fonts and portraits remain in
`elyrii_app/assets`.

## Icons and launch

The open-eyed bear rests on a lilac wave on solid white (`#FFFFFF`). Both
native themes use `assets/splash_icon.png`. Keep the artwork within the
central 768 px circle of the 1152 px canvas for Android 12 and later.

The iOS and legacy Android icons use the opaque `assets/brand/launcher.png`.
The adaptive Android icon places `launcher_bear.png` over white with a 20%
foreground inset. Let the OS apply its own launcher mask.

Flutter reuses `launcher_bear.png` in `lib/features/launch/`. The native
screen stays in place until the first Flutter frame has the artwork.
The landscape appears over 1,300 ms while the session loads. The bear reaches
the top of its first lift as the scene settles. Once both the scene and the
route are ready, an 850 ms wave reveals the page. A slow session restore
keeps the bear floating without replaying the opening sequence. Taps
cannot dismiss the overlay or activate controls beneath it. Reduced motion
and accessible navigation show a still image only until the route is ready.

Regenerate from `elyrii_app` with the following commands.

```bash
dart run flutter_native_splash:create
dart run flutter_launcher_icons
```

Configuration lives in `flutter_native_splash.yaml` and the
`flutter_launcher_icons` section of `pubspec.yaml`. Check generated Android/iOS
resources and both themes after regeneration.

For long lists, build items on demand and limit animations.
