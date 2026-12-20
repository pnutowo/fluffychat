// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/message_style.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_chip.dart';
import 'package:fluffychat/utils/feature_switches.dart';
import 'package:fluffychat/utils/fluffy_share.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../widgets/mxc_image_viewer.dart';
import 'pending_sessions_page.dart';
import 'settings.dart';

class SettingsView extends StatelessWidget {
  final SettingsController controller;

  const SettingsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      featureSwitchesRevision,
      ThemeController.of(context).revision,
    ]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final theme = Theme.of(context);
    final activeRoute = GoRouter.of(
      context,
    ).routeInformationProvider.value.uri.path;
    final grok = GrokStyle.isActive;

    final cards = _cards(context, activeRoute: activeRoute);

    if (!grok) {
      return Scaffold(
        appBar: AppBar(
          title: Text(L10n.of(context).settings),
          leading: Center(
            child: BackButton(onPressed: () => context.go('/rooms')),
          ),
        ),
        body: ListTileTheme(
          iconColor: theme.colorScheme.onSurface,
          child: ListView(
            key: const Key('SettingsListViewContent'),
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                // Upstream only separated the last two groups, so the classic
                // list does not gain a divider under the account rows.
                if (i >= 2) Divider(color: theme.dividerColor),
                ...cards[i],
              ],
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: theme.grokBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: ListView(
                  key: const Key('SettingsListViewContent'),
                  padding: const EdgeInsetsDirectional.only(
                    top: GrokStyle.floatingHeaderExtent,
                    bottom: GrokStyle.listBottomInset,
                  ),
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(height: GrokStyle.cardGap),
                      GrokCard(children: cards[i]),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: GrokFloatingHeaderScrim(color: theme.grokBackgroundColor),
            ),
            PositionedDirectional(
              start: FluffyThemes.headerChipMargin,
              end: FluffyThemes.headerChipMargin,
              top: GrokStyle.headerTopInset,
              child: Row(
                children: [
                  ChatAppBarChip.icon(
                    tooltip: L10n.of(context).close,
                    onTap: () => context.go('/rooms'),
                    icon: Icon(
                      Icons.close,
                      size: GrokStyle.closeIconSize,
                      color: theme.headerIconColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: IgnorePointer(
                      child: Text(
                        L10n.of(context).settings,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (theme.textTheme.titleMedium ?? const TextStyle())
                            .copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: theme.headerIconColor,
                            ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The rows of the settings list, grouped into the cards the Grok style
  /// draws them in. The classic style flattens the same groups and puts a
  /// divider between them.
  List<List<Widget>> _cards(
    BuildContext context, {
    required String activeRoute,
  }) {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    return [
      [
        _buildProfile(context),
        _buildChatBackupRow(context),
        if (AppSettings.pendingSessionsRow.value)
          () {
            final pendingCount = PendingSessionsPage.pendingSessionNames(
              AppSettings.store,
            ).length;
            return _buildRow(
              context,
              icon: Icons.restore_outlined,
              title: l10n.pendingSessions,
              subtitle: pendingCount > 0
                  ? '$pendingCount'
                  : (GrokStyle.isActive ? l10n.noPendingSessions : null),
              chevron: true,
              selected: activeRoute.startsWith('/rooms/settings/pending'),
              onTap: () => context.go('/rooms/settings/pending'),
            );
          }(),
        _buildManageAccountRow(context),
        if (AppSettings.cpaQuotaDashboard.value)
          _buildRow(
            context,
            key: const Key('cpa_quota_dashboard'),
            icon: Icons.account_balance_wallet_outlined,
            title: l10n.cpaQuotaDashboard,
            subtitle:
                controller.configuredCpaManagementBaseUrl ??
                l10n.cpaQuotaDashboardNotConfigured,
            chevron: true,
            selected: activeRoute.startsWith('/rooms/settings/cpa'),
            onTap: () => context.go('/rooms/settings/cpa'),
          ),
      ],
      [
        _buildRow(
          context,
          icon: Icons.format_paint_outlined,
          title: l10n.changeTheme,
          subtitle: GrokStyle.isActive
              ? '${MessageStyle.current.isGrok ? l10n.grokMessageStyle : l10n.classicMessageStyle} · ${switch (ThemeController.of(context).themeMode) {
                  ThemeMode.light => l10n.lightTheme,
                  ThemeMode.dark => l10n.darkTheme,
                  ThemeMode.system => l10n.systemTheme,
                }}'
              : null,
          selected: activeRoute.startsWith('/rooms/settings/style'),
          onTap: () => context.go('/rooms/settings/style'),
        ),
        _buildRow(
          context,
          icon: Icons.notifications_outlined,
          title: l10n.notifications,
          selected: activeRoute.startsWith('/rooms/settings/notifications'),
          onTap: () => context.go('/rooms/settings/notifications'),
        ),
        _buildRow(
          context,
          icon: Icons.devices_outlined,
          title: l10n.devices,
          selected: activeRoute.startsWith('/rooms/settings/devices'),
          onTap: () => context.go('/rooms/settings/devices'),
        ),
        _buildRow(
          context,
          icon: Icons.forum_outlined,
          title: l10n.chat,
          selected: activeRoute.startsWith('/rooms/settings/chat'),
          onTap: () => context.go('/rooms/settings/chat'),
        ),
        _buildRow(
          context,
          icon: Icons.shield_outlined,
          title: l10n.security,
          selected: activeRoute.startsWith('/rooms/settings/security'),
          onTap: () => context.go('/rooms/settings/security'),
        ),
        _buildRow(
          context,
          icon: Icons.science_outlined,
          title: l10n.featuresSettings,
          selected: activeRoute.startsWith('/rooms/settings/features'),
          onTap: () => context.go('/rooms/settings/features'),
        ),
      ],
      [
        _buildRow(
          context,
          icon: Icons.dns_outlined,
          title: l10n.aboutHomeserver(client.userID?.domain ?? 'homeserver'),
          selected: activeRoute.startsWith('/rooms/settings/homeserver'),
          onTap: () => context.go('/rooms/settings/homeserver'),
        ),
        _buildRow(
          context,
          key: const Key('quick_start_guide'),
          icon: Icons.explore_outlined,
          title: l10n.quickStartGuideTitle,
          subtitle: GrokStyle.isActive ? l10n.quickStartGuideSubtitle : null,
          selected: activeRoute.startsWith('/rooms/settings/guide'),
          onTap: () => context.go('/rooms/settings/guide'),
        ),
        _buildRow(
          context,
          icon: Icons.privacy_tip_outlined,
          title: l10n.privacy,
          chevron: false,
          trailing: GrokStyle.isActive
              ? Icon(
                  Icons.open_in_new_rounded,
                  size: 18,
                  color: Theme.of(context).grokSubtitleColor,
                )
              : null,
          onTap: () => launchUrlString(AppSettings.privacyPolicy.value),
        ),
        _buildRow(
          context,
          icon: Icons.info_outline_rounded,
          title: l10n.about,
          chevron: false,
          onTap: () => PlatformInfos.showDialog(context),
        ),
      ],
      [
        _buildRow(
          context,
          icon: Icons.logout_outlined,
          title: l10n.logout,
          chevron: false,
          destructive: true,
          onTap: controller.logoutAction,
        ),
      ],
    ];
  }

  /// One row, rendered as a stock [ListTile] in the classic style and as a
  /// [GrokRow] inside a card in the Grok style.
  Widget _buildRow(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    bool? chevron,
    bool destructive = false,
    bool selected = false,
    VoidCallback? onTap,
  }) {
    if (GrokStyle.isActive) {
      return GrokRow(
        key: key,
        icon: icon,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        onTap: onTap,
        selected: selected,
        destructive: destructive,
        chevron: chevron,
      );
    }
    return ListTile(
      key: key,
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: chevron == true
          ? const Icon(Icons.chevron_right_outlined)
          : trailing,
      tileColor: selected
          ? Theme.of(context).colorScheme.surfaceContainerHigh
          : null,
      onTap: onTap,
    );
  }

  Widget _buildChatBackupRow(BuildContext context) {
    if (GrokStyle.isActive) {
      return GrokRow(
        icon: Icons.backup_outlined,
        title: L10n.of(context).chatBackup,
        verticalPadding: GrokStyle.switchRowVerticalPadding,
        onTap: controller.firstRunBootstrapAction,
        trailing: Switch.adaptive(
          value: controller.cryptoIdentityConnected == true,
          onChanged: (_) => controller.firstRunBootstrapAction(),
        ),
      );
    }
    return SwitchListTile.adaptive(
      controlAffinity: ListTileControlAffinity.trailing,
      value: controller.cryptoIdentityConnected == true,
      secondary: const Icon(Icons.backup_outlined),
      title: Text(L10n.of(context).chatBackup),
      onChanged: controller.firstRunBootstrapAction,
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
    );
  }

  Widget _buildManageAccountRow(BuildContext context) {
    final accountManageUrl = controller.accountManageUrl;
    if (accountManageUrl == null) {
      return GrokStyle.isActive ? const GrokHidden() : const SizedBox.shrink();
    }
    return _buildRow(
      context,
      icon: Icons.account_circle_outlined,
      title: L10n.of(context).manageAccount,
      trailing: const Icon(Icons.open_in_new_outlined),
      onTap: () =>
          launchUrl(accountManageUrl, mode: LaunchMode.inAppBrowserView),
    );
  }

  Widget _buildProfile(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<Profile>(
      future: controller.profileFuture,
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final avatar = profile?.avatarUrl;
        final mxid = Matrix.of(context).client.userID ?? L10n.of(context).user;
        final displayname = profile?.displayName ?? mxid.localpart ?? mxid;
        final avatarActions = [
          if (PlatformInfos.isMobile) AvatarAction.camera,
          AvatarAction.file,
          if (avatar != null) AvatarAction.remove,
        ];
        if (GrokStyle.isActive) {
          return _buildProfileRow(
            context,
            avatar: avatar,
            mxid: mxid,
            displayname: displayname,
            profile: profile,
            avatarActions: avatarActions,
          );
        }
        final avatarButtonStyle = IconButton.styleFrom(
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          shadowColor: theme.colorScheme.shadow,
          elevation: 2,
        );
        return Column(
          crossAxisAlignment: .center,
          mainAxisSize: .min,
          children: [
            Stack(
              children: [
                _buildAvatar(
                  context,
                  avatar: avatar,
                  displayname: displayname,
                  size: Avatar.defaultSize * 2.5,
                ),
                if (profile != null)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: _buildAvatarButton(
                      context,
                      avatarActions: avatarActions,
                      style: avatarButtonStyle,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: controller.setDisplaynameAction,
              icon: const Icon(Icons.edit_outlined, size: 16),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onSurface,
                iconColor: theme.colorScheme.onSurface,
              ),
              label: Text(
                displayname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18),
              ),
            ),
            TextButton(
              onPressed: () => FluffyShare.share(mxid, context),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.secondary,
                iconColor: theme.colorScheme.secondary,
              ),
              child: Text(mxid, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  /// A compact profile row that fits the Grok card: avatar, display name,
  /// user id and the avatar picker, without the tall centred block the classic
  /// style uses.
  Widget _buildProfileRow(
    BuildContext context, {
    required Uri? avatar,
    required String mxid,
    required String displayname,
    required Profile? profile,
    required List<AvatarAction> avatarActions,
  }) {
    final theme = Theme.of(context);
    final style = IconButton.styleFrom(
      foregroundColor: theme.composerIconColor,
      minimumSize: const Size.square(32),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return InkWell(
      onTap: controller.setDisplaynameAction,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: GrokStyle.rowPadding,
          vertical: GrokStyle.profileRowVerticalPadding,
        ),
        child: Row(
          children: [
            _buildAvatar(
              context,
              avatar: avatar,
              displayname: displayname,
              size: 44,
            ),
            const SizedBox(width: GrokStyle.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (theme.textTheme.bodyLarge ?? const TextStyle())
                        .copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.15,
                          height: 1.28,
                          color: theme.colorScheme.onSurface,
                        ),
                  ),
                  const SizedBox(height: GrokStyle.subtitleGap),
                  GestureDetector(
                    onTap: () => FluffyShare.share(mxid, context),
                    child: Text(
                      mxid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (theme.textTheme.bodySmall ?? const TextStyle())
                          .copyWith(
                            fontSize: 12.5,
                            height: 1.35,
                            color: theme.grokSubtitleColor,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: GrokStyle.gap),
            if (profile != null)
              _buildAvatarButton(
                context,
                avatarActions: avatarActions,
                style: style,
                compact: true,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar(
    BuildContext context, {
    required Uri? avatar,
    required String displayname,
    required double size,
  }) {
    return Avatar(
      mxContent: avatar,
      name: displayname,
      size: size,
      animated: true,
      onTap: avatar != null
          ? () => showDialog(
              context: context,
              builder: (_) => MxcImageViewer(avatar),
            )
          : null,
    );
  }

  Widget _buildAvatarButton(
    BuildContext context, {
    required List<AvatarAction> avatarActions,
    required ButtonStyle style,
    bool compact = false,
  }) {
    final icon = compact
        ? const Icon(Icons.camera_alt_outlined, size: 20)
        : const Icon(Icons.camera_alt_outlined);
    if (avatarActions.length == 1) {
      return IconButton(
        style: style,
        tooltip: L10n.of(context).changeYourAvatar,
        onPressed: () => controller.setAvatarAction(avatarActions.single),
        icon: icon,
      );
    }
    return PopupMenuButton<AvatarAction>(
      style: style,
      tooltip: L10n.of(context).changeYourAvatar,
      onSelected: controller.setAvatarAction,
      icon: icon,
      itemBuilder: (context) => [
        for (final action in avatarActions)
          PopupMenuItem(
            value: action,
            child: Row(
              mainAxisSize: .min,
              spacing: 12,
              children: [
                Icon(switch (action) {
                  AvatarAction.camera => Icons.camera_alt_outlined,
                  AvatarAction.file => Icons.photo_outlined,
                  AvatarAction.remove => Icons.delete_outlined,
                }),
                Text(switch (action) {
                  AvatarAction.camera => L10n.of(context).openCamera,
                  AvatarAction.file => L10n.of(context).openGallery,
                  AvatarAction.remove => L10n.of(context).removeYourAvatar,
                }),
              ],
            ),
          ),
      ],
    );
  }
}
