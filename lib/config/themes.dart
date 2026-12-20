// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract class FluffyThemes {
  static const double columnWidth = 380.0;

  static const double maxTimelineWidth = columnWidth * 2;

  /// Windows defaults to Latin-only Segoe UI without an explicit CJK fallback,
  /// causing blurry or mismatched Chinese glyphs. Prefer Microsoft YaHei UI
  /// with clean Windows fallbacks on Windows while leaving other platforms
  /// untouched.
  static String? get platformFontFamily =>
      PlatformInfos.isWindows ? 'Microsoft YaHei UI' : null;

  static List<String>? get platformFontFamilyFallback =>
      PlatformInfos.isWindows
      ? const [
          'Segoe UI',
          'Microsoft YaHei',
          'Segoe UI Emoji',
          'Segoe UI Symbol',
        ]
      : null;

  static String get codeFontFamily =>
      PlatformInfos.isWindows ? 'Cascadia Mono' : 'monospace';

  static List<String>? get codeFontFamilyFallback => PlatformInfos.isWindows
      ? const ['Consolas', 'Microsoft YaHei UI', 'Segoe UI Emoji']
      : null;

  /// Message cards keep a Grok-like maximum width so the card edge stays
  /// visible instead of stretching across the whole pane. Grok measures
  /// 343.4dp on a 411dp wide screen; desktop column mode scales up to use the
  /// wider timeline comfortably while classic lets cards span the timeline.
  static double get maxMessageWidth =>
      MessageStyle.current.isGrok ? 343.0 : columnWidth * 1.5;

  static double maxMessageWidthFor(
    BuildContext context, {
    bool ownMessage = false,
  }) {
    if (!MessageStyle.current.isGrok) return columnWidth * 1.5;
    if (!isColumnMode(context)) return 343.0;
    return ownMessage ? columnWidth * 1.45 : columnWidth * 1.8;
  }

  /// Shared bubble corner radius for messages, the composer and the style
  /// preview so all three stay in sync.
  static double get messageRadius =>
      MessageStyle.current.isGrok ? 24.0 : AppConfig.borderRadius;

  /// Height of the composer content row. Grok's pill measures 45dp tall
  /// including its 1dp border, the original composer 56dp.
  static double get composerHeight => MessageStyle.current.isGrok ? 43.0 : 56.0;

  /// Radius of the composer. Grok uses a full capsule, so the radius is half
  /// the height; the original composer was a wide rounded bar.
  static double get composerRadius =>
      MessageStyle.current.isGrok ? composerHeight / 2 : 32.0;

  /// Diameter of the round accent button inside the Grok composer. Grok's
  /// accent circle measures 30dp; the classic composer keeps the full row
  /// height so the button stays flush with the bar.
  static double get composerAccentSize =>
      MessageStyle.current.isGrok ? 30.0 : composerHeight;

  /// Circular background behind the add-button, matching Grok's raised
  /// circle instead of a bare outline icon.
  static double get composerLeadingButtonSize =>
      MessageStyle.current.isGrok ? 30.0 : 44.0;

  /// Inset between the accent circle and the pill edge. Grok leaves 8dp of
  /// breathing room; the classic composer keeps the button flush.
  static double get composerAccentInset =>
      MessageStyle.current.isGrok ? 8.0 : 0.0;

  /// Horizontal margin around the composer. Grok keeps ~18dp to both edges.
  /// Use with [composerMargin] so the column layout keeps its own padding.
  static EdgeInsets composerMargin(double fallback) =>
      MessageStyle.current.isGrok
      ? EdgeInsets.symmetric(horizontal: 18.0, vertical: fallback)
      : EdgeInsets.all(fallback);

  static const double navRailWidth = 80.0;

  /// Height of the floating chat header chips. Grok's back button, title pill
  /// and overflow button all measure 44dp.
  static const double headerChipHeight = 44.0;

  /// Gap between the floating header chips.
  static const double headerChipGap = 10.0;

  /// Outer margin of the floating header row.
  static const double headerChipMargin = 19.0;

  /// Room avatar size inside the title pill.
  static double get headerAvatarSize =>
      MessageStyle.current.isGrok ? 28.0 : 32.0;

  /// Elevation of the Grok popup card.
  ///
  /// Material derives both the blur and the downward offset from the
  /// elevation. The stock 8 spreads the shadow as far as Grok's does, so it is
  /// kept as-is; raising it would only darken the bottom band.
  static const double grokMenuElevation = 8.0;

  /// Shadow colour of Grok's floating cards (popup menus and the standalone
  /// menu card).
  ///
  /// Grok paints a light, almost symmetric ambient shadow: measured at the same
  /// flat margin its edges sit between 231 and 243 on a #FCFCFC surface,
  /// whereas Flutter's stock shadow drops our edges all the way to 222.
  /// Material derives the shadow geometry from the elevation alone, so the
  /// colour is the only lever; 30% black puts the left and right edges within a
  /// level of Grok's profile and the bottom within six.
  static const Color grokMenuShadowColor = Color(0x4D000000);

  /// Horizontal margin around the Grok settings cards. Grok keeps 17.1dp to
  /// both screen edges.
  static const double grokCardMargin = 16.0;

  /// Corner radius of a Grok settings card.
  static const double grokCardRadius = 16.0;

  /// Vertical gap between two settings cards without a section header between
  /// them.
  static const double grokCardGap = 20.0;

  /// Minimum height of a single line settings row. Grok's one line rows pitch
  /// at 52dp and its two line rows at 72dp, hairline included.
  static const double grokRowMinHeight = 52.0;

  /// Left and right padding inside a settings card.
  static const double grokRowPadding = 18.0;

  /// Gap between a row icon and its text.
  static const double grokRowGap = 12.0;

  /// Size of the outline icon leading a settings row.
  static const double grokIconSize = 22.0;

  /// How far the hairline between two rows is inset from the card's left edge.
  static const double grokDividerInset = 18.0;

  /// Thickness of that hairline.
  static const double grokDividerThickness = 1.0;

  /// Whether the Grok composer layout (separate mic button, inset accent
  /// circle, pill border) is active.
  static bool get isGrokComposer => MessageStyle.current.isGrok;

  /// Whether the chat header floats as separate chips over the timeline
  /// instead of using a full width app bar. Grok does this on phones only, so
  /// the column layout keeps the original bar.
  static bool isGrokHeader(BuildContext context) =>
      MessageStyle.current.isGrok && !isColumnMode(context);

  static bool isColumnModeByWidth(double width) =>
      width > columnWidth * 2 + navRailWidth;

  static bool isColumnMode(BuildContext context) =>
      isColumnModeByWidth(MediaQuery.sizeOf(context).width);

  static bool isThreeColumnMode(BuildContext context) =>
      MediaQuery.sizeOf(context).width > FluffyThemes.columnWidth * 3.5;

  static LinearGradient backgroundGradient(BuildContext context, int alpha) {
    final colorScheme = Theme.of(context).colorScheme;
    return LinearGradient(
      begin: Alignment.topCenter,
      colors: [
        colorScheme.primaryContainer.withAlpha(alpha),
        colorScheme.secondaryContainer.withAlpha(alpha),
        colorScheme.tertiaryContainer.withAlpha(alpha),
        colorScheme.primaryContainer.withAlpha(alpha),
      ],
    );
  }

  static const Duration animationDuration = Duration(milliseconds: 250);
  static const Curve animationCurve = Curves.easeInOut;

  static ThemeData buildTheme(
    BuildContext context,
    Brightness brightness, [
    Color? seed,
  ]) {
    final colorScheme = ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: seed ?? Color(AppSettings.colorSchemeSeedInt.value),
      dynamicSchemeVariant: DynamicSchemeVariant.rainbow,
    );
    final isColumnMode = FluffyThemes.isColumnMode(context);
    final isGrok = MessageStyle.current.isGrok;
    final isDark = brightness == Brightness.dark;
    final grokBorder = isDark
        ? const Color(0xFF3A3A3F)
        : const Color(0xFFDFDFE4);
    final grokSwitchActiveTrack = () {
      final hsl = HSLColor.fromColor(colorScheme.primary);
      return hsl
          .withSaturation(hsl.saturation.clamp(0.45, 0.78))
          .withLightness(isDark ? 0.44 : 0.42)
          .toColor();
    }();
    final dividerColor = isDark
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainer;
    return ThemeData(
      visualDensity: VisualDensity.standard,
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      fontFamily: platformFontFamily,
      fontFamilyFallback: platformFontFamilyFallback,
      dividerColor: dividerColor,
      // Keep Flutter's defaults when enabled. When disabled, replace only the
      // Android Material route transition; system-level back animations and
      // non-Material routes are not controlled by this setting.
      pageTransitionsTheme: AppSettings.predictiveBackAnimation.value
          ? const PageTransitionsTheme()
          : PageTransitionsTheme(
              builders: {
                ...const PageTransitionsTheme().builders,
                TargetPlatform.android:
                    const FadeForwardsPageTransitionsBuilder(),
              },
            ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: isGrok
            ? SegmentedButton.styleFrom(
                iconColor: colorScheme.onSurface,
                disabledIconColor: colorScheme.onSurface,
                side: BorderSide(color: grokBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              )
            : SegmentedButton.styleFrom(
                iconColor: colorScheme.onSurface,
                disabledIconColor: colorScheme.onSurface,
              ),
      ),
      switchTheme: isGrok
          ? SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) {
                  return isDark
                      ? const Color(0xFF636366)
                      : const Color(0xFFC7C7CC);
                }
                if (states.contains(WidgetState.selected)) {
                  return Colors.white;
                }
                return isDark ? const Color(0xFFD1D1D6) : Colors.white;
              }),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) {
                  return isDark
                      ? const Color(0xFF262629)
                      : const Color(0xFFE5E5EA);
                }
                if (states.contains(WidgetState.selected)) {
                  return grokSwitchActiveTrack;
                }
                return isDark
                    ? const Color(0xFF39393E)
                    : const Color(0xFFE2E2E7);
              }),
              trackOutlineColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
              trackOutlineWidth: const WidgetStatePropertyAll(0),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      sliderTheme: isGrok
          ? SliderThemeData(
              trackHeight: 4,
              activeTrackColor: grokSwitchActiveTrack,
              inactiveTrackColor: isDark
                  ? const Color(0xFF323236)
                  : const Color(0xFFE4E4E9),
              activeTickMarkColor: Colors.transparent,
              inactiveTickMarkColor: Colors.transparent,
              thumbColor: Colors.white,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 9,
                elevation: 2,
                pressedElevation: 4,
              ),
              overlayColor: grokSwitchActiveTrack.withAlpha(36),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            )
          : null,
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: colorScheme.onSurface.withAlpha(128),
        selectionHandleColor: colorScheme.secondary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isGrok ? 14 : AppConfig.borderRadius / 2,
          ),
        ),
        contentPadding: isGrok
            ? const EdgeInsets.symmetric(horizontal: 14, vertical: 13)
            : const EdgeInsets.all(12),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: colorScheme.surfaceContainer,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        ),
      ),
      appBarTheme: AppBarTheme(
        toolbarHeight: isColumnMode ? 72 : 56,
        surfaceTintColor: isColumnMode ? colorScheme.surface : null,
        backgroundColor: isColumnMode ? colorScheme.surface : null,
        actionsPadding: isColumnMode
            ? const EdgeInsets.symmetric(horizontal: 16.0)
            : null,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: brightness.reversed,
          statusBarBrightness: brightness,
          systemNavigationBarIconBrightness: brightness.reversed,
          systemNavigationBarColor: colorScheme.surface,
        ),
      ),
      filledButtonTheme: isGrok
          ? FilledButtonThemeData(
              style: FilledButton.styleFrom(
                elevation: 0,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            )
          : null,
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: isGrok
            ? OutlinedButton.styleFrom(
                foregroundColor: colorScheme.onSurface,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                side: BorderSide(width: 1, color: grokBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.1,
                ),
              )
            : OutlinedButton.styleFrom(
                side: BorderSide(width: 1, color: colorScheme.primary),
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: colorScheme.primary),
                  borderRadius: BorderRadius.circular(
                    AppConfig.borderRadius / 2,
                  ),
                ),
              ),
      ),
      textButtonTheme: isGrok
          ? TextButtonThemeData(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : null,
      progressIndicatorTheme: ProgressIndicatorThemeData(
        strokeCap: StrokeCap.round,
        color: colorScheme.primary,
        refreshBackgroundColor: colorScheme.primaryContainer,
      ),
      popupMenuTheme: isGrok
          ? PopupMenuThemeData(
              color: brightness == Brightness.light
                  ? const Color(0xFFFFFFFF)
                  : const Color(0xFF2C2C2E),
              elevation: grokMenuElevation,
              // Without this the stock elevation shadow is three times darker
              // than the one Grok paints under the same card.
              shadowColor: grokMenuShadowColor,
              position: PopupMenuPosition.under,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: brightness == Brightness.light
                      ? const Color(0xFFE7E7E7)
                      : const Color(0xFF464647),
                ),
              ),
            )
          // The classic style keeps Flutter's stock menu theme so it matches
          // upstream, where the custom popup menu theme was removed.
          : null,
      snackBarTheme: isColumnMode
          ? const SnackBarThemeData(
              showCloseIcon: true,
              behavior: SnackBarBehavior.floating,
              width: FluffyThemes.columnWidth * 1.5,
            )
          : const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      // Every confirmation of the app is an AlertDialog, so the Grok style
      // cuts them from the same card as the popup menus: a white surface, a
      // 20dp corner and a hairline, with the title and body of the settings
      // cards' typography.
      dialogTheme: isGrok
          ? DialogThemeData(
              backgroundColor: brightness == Brightness.light
                  ? const Color(0xFFFFFFFF)
                  : const Color(0xFF1C1C1E),
              elevation: grokMenuElevation,
              shadowColor: grokMenuShadowColor,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: brightness == Brightness.light
                      ? const Color(0xFFE7E7E7)
                      : const Color(0xFF464647),
                ),
              ),
              titleTextStyle: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
              contentTextStyle: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: colorScheme.onSurface,
              ),
              actionsPadding: const EdgeInsetsDirectional.fromSTEB(
                14,
                0,
                14,
                12,
              ),
            )
          : null,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: isGrok
            ? ElevatedButton.styleFrom(
                backgroundColor: colorScheme.secondaryContainer,
                foregroundColor: colorScheme.onSecondaryContainer,
                elevation: 0,
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              )
            : ElevatedButton.styleFrom(
                backgroundColor: colorScheme.secondaryContainer,
                foregroundColor: colorScheme.onSecondaryContainer,
                elevation: 0,
                padding: const EdgeInsets.all(16),
                textStyle: const TextStyle(fontSize: 16),
              ),
      ),
    );
  }
}

extension on Brightness {
  Brightness get reversed =>
      this == Brightness.dark ? Brightness.light : Brightness.dark;
}

extension BubbleColorTheme on ThemeData {
  /// Own messages and the send button follow the selected theme color.
  /// Incoming messages use a card lifted off [chatRootColor].
  Color get bubbleColor => brightness == Brightness.light
      ? colorScheme.primary
      : colorScheme.primaryContainer;

  Color get onBubbleColor => brightness == Brightness.light
      ? colorScheme.onPrimary
      : colorScheme.onPrimaryContainer;

  Color get secondaryBubbleColor => MessageStyle.current.isGrok
      ? bubbleColor
      : HSLColor.fromColor(
          brightness == Brightness.light
              ? colorScheme.tertiary
              : colorScheme.tertiaryContainer,
        ).withSaturation(0.5).toColor();

  /// The chat surface. Incoming messages are cards lifted off this color.
  Color get chatRootColor => MessageStyle.current.isGrok
      ? brightness == Brightness.light
            ? const Color(0xFFFCFCFC)
            : const Color(0xFF141414)
      : colorScheme.surface;

  Color get timelinePanelColor => chatRootColor;

  /// Incoming messages use a card that contrasts with [chatRootColor].
  Color get incomingCardColor => MessageStyle.current.isGrok
      ? brightness == Brightness.light
            ? const Color(0xFFF2F2F1)
            : const Color(0xFF212020)
      : colorScheme.surfaceContainerHigh;

  Color get composerColor => MessageStyle.current.isGrok
      ? brightness == Brightness.light
            ? const Color(0xFFFFFFFF)
            : const Color(0xFF2C2C2E)
      : colorScheme.surfaceContainer;

  Color get composerAccentColor => bubbleColor;

  Color get onComposerAccentColor => onBubbleColor;

  /// Foreground color of the icons inside the composer pill. Grok keeps these
  /// neutral instead of tinting them with the brand color.
  Color get composerIconColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFF5A5A5F)
            : const Color(0xFFC7C7D0))
      : colorScheme.onPrimaryContainer;

  /// Placeholder color inside the composer pill. Grok uses a muted tone so the
  /// hint reads as a hint, not as typed text.
  Color get composerHintColor => brightness == Brightness.light
      ? const Color(0xFFC4C4C6)
      : const Color(0xFF66666A);

  /// Fill behind the leading add-button and the mic button inside the pill.
  /// Grok lifts these off the pill by ~8% towards the foreground color.
  Color get composerButtonColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? Colors.black.withAlpha(17)
            : Colors.white.withAlpha(20))
      : Colors.transparent;

  /// Hairline stroke around the composer pill. Grok draws a 1dp border that is
  /// barely visible on the pill but separates it from the chat surface.
  Color get composerBorderColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFE7E7E7)
            : const Color(0xFF464647))
      : Colors.transparent;

  /// Fill of the floating chat header chips. Grok cuts them from the same
  /// material as the composer pill, so both read as one surface vocabulary.
  Color get headerChipColor => composerColor;

  /// Hairline around the floating header chips.
  Color get headerChipBorderColor => composerBorderColor;

  /// Icons and title text inside the floating header chips. Grok keeps these
  /// at full contrast instead of the muted composer icon tone.
  Color get headerIconColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light ? Colors.black : Colors.white)
      : colorScheme.onSurface;

  /// Page background behind the grouped settings cards. Grok paints the sheet
  /// `#F7F7F7`, a shade darker than the `#FCFCFC` chat surface, so the white
  /// cards stay legible on top of it.
  Color get grokBackgroundColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFF7F7F7)
            : const Color(0xFF0E0E0E))
      : colorScheme.surface;

  /// Fill of a grouped settings card.
  Color get grokCardColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFFFFFFF)
            : const Color(0xFF1C1C1E))
      : colorScheme.surface;

  /// Hairline between two rows of a settings card. Grok uses `#F3F3F3`, which
  /// separates the rows without drawing the eye.
  Color get grokDividerColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFF3F3F3)
            : const Color(0xFF2E2E30))
      : dividerColor;

  /// Hairline between two rows of one of the grey action cards. Measured from
  /// the Grok Bot message action sheet: the card is a shade darker than a
  /// settings card, so its hairline needs more contrast too.
  Color get grokGroupDividerColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFE1E1E0)
            : const Color(0xFF2E2E30))
      : dividerColor;

  /// Secondary line of a settings row, such as the user id or the domain.
  Color get grokSubtitleColor => brightness == Brightness.light
      ? const Color(0xFF8A8A8E)
      : const Color(0xFF9A9AA0);

  /// Chevron at the trailing edge of a navigable settings row.
  Color get grokTrailingColor => brightness == Brightness.light
      ? const Color(0xFFC4C4C6)
      : const Color(0xFF6C6C70);

  /// Fill of a solid Grok control that sits on a page rather than in a card,
  /// such as the new chat button and the selected list filter.
  ///
  /// Grok paints the same control black on the light page and a raised charcoal
  /// on the dark one, so this is not `inverseSurface`, which would turn into a
  /// glaring white block in the dark theme.
  Color get grokSolidColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFF1C1C1E)
            : const Color(0xFF2C2C2E))
      : colorScheme.primary;

  /// Content of a [grokSolidColor] control.
  Color get onGrokSolidColor => MessageStyle.current.isGrok
      ? const Color(0xFFFFFFFF)
      : colorScheme.onPrimary;

  /// Fill of a selected filter pill.
  ///
  /// A pill sits directly on the page next to unselected pills cut from
  /// [composerColor], which is the same charcoal as [grokSolidColor] in the
  /// dark theme, so the selection needs one more step of elevation to stay
  /// readable.
  Color get grokSelectedPillColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFF1C1C1E)
            : const Color(0xFF48484A))
      : colorScheme.secondaryContainer;

  /// Content of a [grokSelectedPillColor] pill.
  Color get onGrokSelectedPillColor => MessageStyle.current.isGrok
      ? const Color(0xFFFFFFFF)
      : colorScheme.onSecondaryContainer;

  /// Neutral highlight for the active/selected row in desktop multi-column
  /// lists (chat list, settings navigation) in the Grok style.
  Color get grokSelectedRowColor => MessageStyle.current.isGrok
      ? (brightness == Brightness.light
            ? const Color(0xFFEFEFF1)
            : const Color(0xFF262629))
      : colorScheme.secondaryContainer;
}
