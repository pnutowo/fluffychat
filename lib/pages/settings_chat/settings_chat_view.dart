// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_chat.dart';

class SettingsChatView extends StatelessWidget {
  final SettingsChatController controller;
  const SettingsChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isGrok = GrokStyle.isActive;

    return GrokPage(
      title: l10n.chat,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              GrokSection(title: l10n.chatSectionDisplay),
              SettingsSwitchListTile.adaptive(
                title: l10n.formattedMessages,
                subtitle: l10n.formattedMessagesDescription,
                setting: AppSettings.renderHtml,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.showThumbnailsInTimeline,
                setting: AppSettings.showThumbnailsInTimeline,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hideRedactedMessages,
                subtitle: l10n.hideRedactedMessagesBody,
                setting: AppSettings.hideRedactedEvents,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.hideInvalidOrUnknownMessageFormats,
                setting: AppSettings.hideUnknownEvents,
              ),
              if (PlatformInfos.isMobile)
                SettingsSwitchListTile.adaptive(
                  title: l10n.autoplayImages,
                  setting: AppSettings.autoplayImages,
                ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.chatSectionInput),
              SettingsSwitchListTile.adaptive(
                title: l10n.sendOnEnter,
                setting: AppSettings.sendOnEnter,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.swipeRightToLeftToReply,
                setting: AppSettings.swipeRightToLeftToReply,
              ),
              SettingsSwitchListTile.adaptive(
                title: l10n.doubleTapToReact,
                subtitle: l10n.doubleTapToReactDescription,
                setting: AppSettings.doubleTapToReact,
                onChanged: (_) => controller.updateState(),
              ),
              if (AppSettings.doubleTapToReact.value)
                isGrok
                    ? GrokRow(
                        icon: Icons.add_reaction_outlined,
                        title: l10n.doubleTapReaction,
                        trailing: Text(
                          AppSettings.doubleTapReaction.value,
                          style: const TextStyle(fontSize: 22),
                        ),
                        chevron: true,
                        onTap: () => _pickDoubleTapReaction(context, theme),
                      )
                    : ListTile(
                        title: Text(l10n.doubleTapReaction),
                        trailing: Text(
                          AppSettings.doubleTapReaction.value,
                          style: const TextStyle(fontSize: 24),
                        ),
                        onTap: () => _pickDoubleTapReaction(context, theme),
                      ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.chatSectionSpacesAndEmotes),
              SettingsSwitchListTile.adaptive(
                title: l10n.hideRoomsInSpaces,
                setting: AppSettings.hideRoomsInSpaces,
              ),
              if (isGrok)
                GrokRow(
                  icon: Icons.emoji_emotions_outlined,
                  title: l10n.customEmojisAndStickers,
                  subtitle: l10n.customEmojisAndStickersBody,
                  subtitleMaxLines: 2,
                  chevron: true,
                  onTap: () => context.go('/rooms/settings/chat/emotes'),
                )
              else
                ListTile(
                  title: Text(l10n.customEmojisAndStickers),
                  subtitle: Text(l10n.customEmojisAndStickersBody),
                  onTap: () => context.go('/rooms/settings/chat/emotes'),
                  trailing: const Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Icon(Icons.chevron_right_outlined),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDoubleTapReaction(
    BuildContext context,
    ThemeData theme,
  ) async {
    final emoji = await showAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => GrokSheet(
        title: L10n.of(context).doubleTapReaction,
        onClose: () => Navigator.of(context).pop(null),
        body: EmojiPicker(
          onEmojiSelected: (_, emoji) => Navigator.of(context).pop(emoji.emoji),
          config: Config(
            locale: Localizations.localeOf(context),
            emojiViewConfig: const EmojiViewConfig(
              backgroundColor: Colors.transparent,
            ),
            bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
            categoryViewConfig: CategoryViewConfig(
              initCategory: Category.SMILEYS,
              backspaceColor: theme.colorScheme.primary,
              iconColor: theme.colorScheme.primary.withAlpha(128),
              iconColorSelected: theme.colorScheme.primary,
              indicatorColor: theme.colorScheme.primary,
              backgroundColor: Colors.transparent,
            ),
            skinToneConfig: SkinToneConfig(
              dialogBackgroundColor: Color.lerp(
                theme.colorScheme.surface,
                theme.colorScheme.primaryContainer,
                0.75,
              )!,
              indicatorColor: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
    if (emoji != null) {
      await AppSettings.doubleTapReaction.setItem(emoji);
      controller.updateState();
    }
  }
}
