// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:fluffychat/pages/intro/flows/restore_backup_flow.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_menu.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher_string.dart';

class IntroPage extends StatelessWidget {
  final bool isLoading, hasPresetHomeserver;
  final String? loggingInToHomeserver, welcomeText;
  final VoidCallback login;

  const IntroPage({
    required this.isLoading,
    required this.loggingInToHomeserver,
    super.key,
    required this.hasPresetHomeserver,
    required this.welcomeText,
    required this.login,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final addMultiAccount = Matrix.of(
      context,
    ).widget.clients.any((client) => client.isLogged());
    final loggingInToHomeserver = this.loggingInToHomeserver;
    final isGrok = GrokStyle.isActive;
    final title = addMultiAccount
        ? Text(L10n.of(context).addAccount)
        : Text(AppSettings.applicationName.value);
    final menuButton = PopupMenuButton(
      useRootNavigator: true,
      // The Grok style hangs the menu off a floating chip instead of the
      // app bar's icon button, so both styles keep the same menu.
      child: isGrok
          ? ChatAppBarChip.icon(
              tooltip: L10n.of(context).about,
              icon: Icon(
                Icons.more_vert,
                size: GrokStyle.closeIconSize,
                color: theme.headerIconColor,
              ),
            )
          : null,
      itemBuilder: (_) => [
        _menuItem(
          icon: Icons.import_export_outlined,
          label: L10n.of(context).hydrate,
          onTap: isLoading ? null : () => restoreBackupFlow(context),
          expanded: true,
        ),
        _menuItem(
          icon: Icons.privacy_tip_outlined,
          label: L10n.of(context).privacy,
          onTap: () => launchUrlString(AppSettings.privacyPolicy.value),
        ),
        _menuItem(
          icon: Icons.info_outlined,
          label: L10n.of(context).about,
          onTap: () => PlatformInfos.showDialog(context),
        ),
      ],
    );

    return LoginScaffold(
      // The classic style keeps the upstream app bar, whose default leading and
      // title spacing are part of how the stock welcome screen is laid out.
      appBar: isGrok
          ? null
          : AppBar(centerTitle: true, title: title, actions: [menuButton]),
      centerTitle: true,
      title: title,
      actions: [menuButton],
      body: isLoading
          ? Center(
              child: Column(
                mainAxisAlignment: .center,
                children: [
                  CircularProgressIndicator.adaptive(),
                  if (loggingInToHomeserver != null)
                    Text(L10n.of(context).logInTo(loggingInToHomeserver)),
                ],
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 480;
                final logoSize = compact ? 48.0 : (isGrok ? 96.0 : 128.0);
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          if (constraints.maxHeight >= 300)
                            Container(
                              alignment: Alignment.center,
                              padding: EdgeInsets.all(compact ? 8 : 32),
                              child: Hero(
                                tag: 'info-logo',
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    isGrok ? 28 : 128,
                                  ),
                                  child: Image.asset(
                                    './assets/logo/mini/logo_mini.png',
                                    width: logoSize,
                                    height: logoSize,
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            L10n.of(context).appSubtitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: compact ? 18 : 20,
                              fontWeight: isGrok ? FontWeight.w600 : null,
                            ),
                          ),
                          if (constraints.maxHeight >= 360 ||
                              welcomeText != null) ...[
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Text(
                                welcomeText ?? L10n.of(context).appDescription,
                                textAlign: TextAlign.center,
                                style: isGrok
                                    ? TextStyle(
                                        fontSize: 14,
                                        color: theme.grokSubtitleColor,
                                      )
                                    : null,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          const Spacer(),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isGrok ? GrokStyle.cardMargin : 32,
                            ),
                            child: Column(
                              mainAxisSize: .min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!hasPresetHomeserver)
                                  isGrok
                                      ? GrokButton(
                                          label: L10n.of(
                                            context,
                                          ).createNewAccount,
                                          secondary: true,
                                          onPressed: () => context.go(
                                            '${GoRouterState.of(context).uri.path}/sign_up',
                                          ),
                                        )
                                      : ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                theme.colorScheme.secondary,
                                            foregroundColor:
                                                theme.colorScheme.onSecondary,
                                          ),
                                          onPressed: () => context.go(
                                            '${GoRouterState.of(context).uri.path}/sign_up',
                                          ),
                                          child: Text(
                                            L10n.of(context).createNewAccount,
                                          ),
                                        ),
                                // The stock form always leaves 16 between the
                                // two buttons; the Grok pills only need a gap
                                // when both of them are drawn.
                                if (!isGrok || !hasPresetHomeserver)
                                  SizedBox(height: isGrok ? 12 : 16),
                                isGrok
                                    ? GrokButton(
                                        label: L10n.of(context).signIn,
                                        onPressed: login,
                                      )
                                    : ElevatedButton(
                                        onPressed: login,
                                        child: Text(L10n.of(context).signIn),
                                      ),

                                if (!hasPresetHomeserver) ...[
                                  if (isGrok) const SizedBox(height: 4),
                                  TextButton(
                                    onPressed: () async {
                                      final client = await Matrix.of(
                                        context,
                                      ).getLoginClient();
                                      if (!context.mounted) return;
                                      context.go(
                                        '${GoRouterState.of(context).uri.path}/login',
                                        extra: client,
                                      );
                                    },
                                    child: Text(
                                      L10n.of(context).loginWithMatrixId,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(height: compact ? 4 : (isGrok ? 24 : 36)),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  /// One entry of the overflow menu, drawn as a bare row in the Grok style.
  ///
  /// [expanded] gives the label the whole row and ellipsises it, the way the
  /// stock hydrate entry does; the other stock entries size to their text.
  PopupMenuItem<T> _menuItem<T>({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool expanded = false,
  }) {
    if (!GrokMenuStyle.isActive) {
      return PopupMenuItem<T>(
        onTap: onTap,
        child: Row(
          mainAxisSize: .min,
          spacing: 12,
          children: [
            Icon(icon),
            if (expanded)
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            else
              Text(label),
          ],
        ),
      );
    }
    return PopupMenuItem<T>(
      height: GrokMenuStyle.itemPitch,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: GrokMenuItem(icon: icon, label: label),
    );
  }
}
