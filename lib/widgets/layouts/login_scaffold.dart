// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:particles_network/particles_network.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// The chrome shared by every screen that runs before the app is unlocked: the
/// welcome page, the login form, the homeserver chooser and the crypto identity
/// setup.
///
/// The Grok style paints them on the light page of the settings cards, with the
/// floating header chips and no app bar, so the app reads as one surface family
/// from the first screen on. The classic style keeps the app bar and the
/// particle gradient wall.
class LoginScaffold extends StatelessWidget {
  final Widget body;

  /// The app bar of the classic style, passed verbatim so a page keeps the
  /// stock title spacing, tint, elevation and leading. It is not used by the
  /// Grok style, which draws its own floating header.
  final AppBar? appBar;

  /// Title of the header. Drawn in the fallback app bar in the classic style
  /// and left out of the Grok header, which only carries the nav chips.
  final Widget? title;

  /// The nav chip that leaves the screen, usually a [GrokNavChip].
  final Widget? leading;

  final List<Widget> actions;

  /// Whether the classic app bar centers its title.
  final bool centerTitle;

  final Widget? bottomNavigationBar;

  const LoginScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.title,
    this.leading,
    this.actions = const [],
    this.centerTitle = false,
    this.bottomNavigationBar,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobileMode = !FluffyThemes.isColumnModeByWidth(
          constraints.maxWidth,
        );
        final compact =
            constraints.maxHeight - MediaQuery.viewInsetsOf(context).bottom <
            540;
        if (GrokStyle.isActive) {
          final leading = this.leading;
          final actions = this.actions;
          return Scaffold(
            key: const Key('LoginScaffold'),
            backgroundColor: theme.grokBackgroundColor,
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (leading != null || actions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: FluffyThemes.headerChipMargin,
                        end: FluffyThemes.headerChipMargin,
                        top: GrokStyle.headerTopInset,
                        bottom: GrokStyle.subtitleGap * 6,
                      ),
                      child: Row(
                        children: [?leading, const Spacer(), ...actions],
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        // The bodies below are scroll views whose SafeArea
                        // would pad the top a second time under the chips.
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          child: body,
                        ),
                      ),
                    ),
                  ),
                  if (!isMobileMode && !compact)
                    const _PrivacyButtons(mainAxisAlignment: .center),
                ],
              ),
            ),
            bottomNavigationBar: bottomNavigationBar == null
                ? null
                : Align(
                    heightFactor: 1,
                    child: SizedBox(width: 480, child: bottomNavigationBar),
                  ),
          );
        }
        // The classic style keeps the upstream API: a page that builds its own
        // app bar gets it untouched, since its title spacing, tint and leading
        // are part of the way the stock screen is laid out. Pages that only
        // name a title still get the plain header built from it.
        final classicAppBar =
            appBar ??
            AppBar(
              title: title,
              leading: leading,
              actions: actions,
              centerTitle: centerTitle,
              automaticallyImplyLeading: false,
            );
        if (isMobileMode) {
          return Scaffold(
            key: const Key('LoginScaffold'),
            appBar: classicAppBar,
            body: SafeArea(child: body),
            bottomNavigationBar: bottomNavigationBar,
          );
        }
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                theme.colorScheme.surfaceContainerLow,
                theme.colorScheme.surfaceContainer,
                theme.colorScheme.surfaceContainerHighest,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              if (!MediaQuery.disableAnimationsOf(context))
                ParticleNetwork(
                  network: NetworkFeatures(color: theme.colorScheme.secondary),
                  particles: ParticleFeatures(
                    maxSpeed: 0.25,
                    color: theme.colorScheme.primary,
                  ),
                ),
              Column(
                children: [
                  const SizedBox(height: 16),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Material(
                          borderRadius: BorderRadius.circular(
                            AppConfig.borderRadius,
                          ),
                          clipBehavior: Clip.hardEdge,
                          elevation:
                              theme.appBarTheme.scrolledUnderElevation ?? 4,
                          shadowColor: theme.appBarTheme.shadowColor,
                          child: ConstrainedBox(
                            constraints: isMobileMode
                                ? const BoxConstraints()
                                : const BoxConstraints(
                                    maxWidth: 480,
                                    maxHeight: 640,
                                  ),
                            child: Scaffold(
                              key: const Key('LoginScaffold'),
                              appBar: classicAppBar,
                              body: SafeArea(child: body),
                              bottomNavigationBar: bottomNavigationBar,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!compact)
                    const _PrivacyButtons(mainAxisAlignment: .center),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PrivacyButtons extends StatelessWidget {
  final MainAxisAlignment mainAxisAlignment;
  const _PrivacyButtons({required this.mainAxisAlignment});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shadowTextStyle = TextStyle(
      color: GrokStyle.isActive
          ? theme.grokSubtitleColor
          : theme.colorScheme.secondary,
      fontSize: GrokStyle.isActive ? 13 : null,
    );
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Row(
          mainAxisAlignment: mainAxisAlignment,
          children: [
            TextButton(
              onPressed: () => launchUrlString(AppSettings.website.value),
              child: Text(L10n.of(context).website, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => launchUrlString(AppConfig.supportUrl),
              child: Text(L10n.of(context).help, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => launchUrlString(AppSettings.privacyPolicy.value),
              child: Text(L10n.of(context).privacy, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => PlatformInfos.showDialog(context),
              child: Text(L10n.of(context).about, style: shadowTextStyle),
            ),
          ],
        ),
      ),
    );
  }
}
