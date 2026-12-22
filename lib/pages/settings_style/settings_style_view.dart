// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/state_message.dart';
import 'package:fluffychat/utils/account_config.dart';
import 'package:fluffychat/utils/color_value.dart';
import 'package:fluffychat/widgets/appearance_selection_tile.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/interface_style_selector.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/app_config.dart';
import 'settings_style.dart';

class SettingsStyleView extends StatelessWidget {
  final SettingsStyleController controller;

  const SettingsStyleView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isGrok = GrokStyle.isActive;

    const colorPickerSize = 32.0;
    final client = Matrix.of(context).client;

    Widget valuePill(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: theme.colorScheme.onSurface,
        ),
      ),
    );

    // Font size belongs to the theme: it scales the whole interface, not just
    // the chat, so the classic order keeps it at the end while the Grok style
    // groups it with the theme controls.
    final fontSizeControls = <Widget>[
      ListTile(
        title: Text(l10n.fontSize),
        trailing: isGrok
            ? valuePill('${AppSettings.fontSizeFactor.value.toStringAsFixed(1)}×')
            : Text('× ${AppSettings.fontSizeFactor.value}'),
      ),
      Padding(
        padding: isGrok
            ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
            : EdgeInsets.zero,
        child: Slider.adaptive(
          min: 0.5,
          max: 2.5,
          divisions: 20,
          value: AppSettings.fontSizeFactor.value,
          semanticFormatterCallback: (d) => d.toString(),
          onChanged: controller.changeFontSizeFactor,
        ),
      ),
    ];

    return GrokPage(
      title: L10n.of(context).changeTheme,
      scrollBehindHeader: true,
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        child: GrokColumn(
          // The upstream page stretched its rows, so the segmented theme
          // control kept filling the width in the classic style too.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GrokSection(
              title: l10n.interfaceStyle,
              subtitle: l10n.interfaceStyleDescription,
            ),
            InterfaceStyleSelector(
              onChanged: (style) =>
                  ThemeController.of(context).setMessageStyle(style),
            ),
            Divider(color: theme.dividerColor),
            if (isGrok) ...[
              GrokSection(title: l10n.appearanceTheme),
              _ThemeModeCards(controller: controller),
            ] else ...[
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: SegmentedButton<ThemeMode>(
                  selected: {controller.currentTheme},
                  onSelectionChanged: (selected) =>
                      controller.switchTheme(selected.single),
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(l10n.lightTheme),
                      icon: const Icon(Icons.light_mode_outlined),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(l10n.darkTheme),
                      icon: const Icon(Icons.dark_mode_outlined),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(l10n.systemTheme),
                      icon: const Icon(Icons.auto_mode_outlined),
                    ),
                  ],
                ),
              ),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.setColorTheme),
            ],
            DynamicColorBuilder(
              builder: (light, dark) {
                final systemColor =
                    Theme.of(context).brightness == Brightness.light
                    ? light?.primary
                    : dark?.primary;
                final colors = [null, AppConfig.chatColor, ...Colors.primaries];
                if (systemColor == null) {
                  colors.remove(null);
                }
                return GridView.builder(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 64,
                  ),
                  itemCount: colors.length,
                  itemBuilder: (context, i) {
                    final color = colors[i];
                    return Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Tooltip(
                        message: color == null
                            ? L10n.of(context).systemTheme
                            : '#${color.hexValue.toRadixString(16).toUpperCase()}',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(colorPickerSize),
                          onTap: () => controller.setChatColor(color),
                          child: Material(
                            color: color ?? systemColor,
                            elevation: 6,
                            borderRadius: BorderRadius.circular(
                              colorPickerSize,
                            ),
                            child: SizedBox(
                              width: colorPickerSize,
                              height: colorPickerSize,
                              child: controller.currentColor == color
                                  ? Center(
                                      child: Icon(
                                        Icons.check,
                                        size: 16,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onPrimary,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
            if (isGrok) ...fontSizeControls,
            Divider(color: theme.dividerColor),
            if (isGrok)
              GrokSection(title: l10n.chatAppearance)
            else
              GrokSection(title: l10n.messagesStyle),
            StreamBuilder(
              stream: client.onSync.stream.where(
                (syncUpdate) =>
                    syncUpdate.accountData?.any(
                      (accountData) =>
                          accountData.type ==
                          ApplicationAccountConfigExtension.accountDataKey,
                    ) ??
                    false,
              ),
              builder: (context, snapshot) {
                final accountConfig = client.applicationAccountConfig;

                return Column(
                  mainAxisSize: .min,
                  children: [
                    MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(
                          AppSettings.fontSizeFactor.value,
                        ),
                      ),
                      child: AnimatedContainer(
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        decoration: const BoxDecoration(),
                        clipBehavior: Clip.hardEdge,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (accountConfig.wallpaperUrl != null)
                              Opacity(
                                opacity: controller.wallpaperOpacity,
                                child: ImageFiltered(
                                  imageFilter: ImageFilter.blur(
                                    sigmaX: controller.wallpaperBlur,
                                    sigmaY: controller.wallpaperBlur,
                                  ),
                                  child: MxcImage(
                                    key: ValueKey(accountConfig.wallpaperUrl),
                                    uri: accountConfig.wallpaperUrl,
                                    fit: BoxFit.cover,
                                    isThumbnail: true,
                                    width: FluffyThemes.columnWidth * 2,
                                    height: 212,
                                  ),
                                ),
                              ),
                            Column(
                              mainAxisSize: .min,
                              children: [
                                const SizedBox(height: 16),
                                StateMessage(
                                  Event(
                                    eventId: EventId('style_dummy'),
                                    room: Room(
                                      id: RoomId('!style_dummy'),
                                      client: client,
                                    ),
                                    content: {'membership': 'join'},
                                    type: EventTypes.RoomMember,
                                    senderId: client.userID!,
                                    originServerTs: DateTime.now(),
                                    stateKey: client.userID,
                                  ),
                                ),
                                Padding(
                                  padding: EdgeInsets.only(
                                    left: 12 + 12 + Avatar.defaultSize,
                                    right: 12,
                                    top: accountConfig.wallpaperUrl == null
                                        ? 0
                                        : 12,
                                    bottom: 12,
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: theme.bubbleColor,
                                      borderRadius: BorderRadius.circular(
                                        FluffyThemes.messageRadius,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        'Lorem ipsum dolor sit amet, consetetur sadipscing elitr, sed diam nonumy eirmod tempor',
                                        style: TextStyle(
                                          color: theme.onBubbleColor,
                                          fontSize: AppConfig.messageFontSize,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: 12,
                                      left: 12,
                                      top: accountConfig.wallpaperUrl == null
                                          ? 0
                                          : 12,
                                      bottom: 12,
                                    ),
                                    child: Material(
                                      color: theme.incomingCardColor,
                                      borderRadius: BorderRadius.circular(
                                        FluffyThemes.messageRadius,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 8,
                                        ),
                                        child: Text(
                                          'Lorem ipsum dolor sit amet',
                                          style: TextStyle(
                                            color: theme.colorScheme.onSurface,
                                            fontSize: AppConfig.messageFontSize,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(color: theme.dividerColor),
                    if (isGrok)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      theme.colorScheme.surfaceContainerHighest,
                                  foregroundColor: theme.colorScheme.onSurface,
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: controller.setWallpaper,
                                icon: const Icon(
                                  Icons.wallpaper_outlined,
                                  size: 18,
                                ),
                                label: Text(L10n.of(context).setWallpaper),
                              ),
                            ),
                            if (accountConfig.wallpaperUrl != null) ...[
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: IconButton.filledTonal(
                                  style: IconButton.styleFrom(
                                    backgroundColor: theme.colorScheme.error
                                        .withValues(alpha: 0.14),
                                    foregroundColor: theme.colorScheme.error,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 20,
                                  ),
                                  onPressed: controller.deleteChatWallpaper,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
                      ListTile(
                        title: TextButton.icon(
                          style: TextButton.styleFrom(
                            backgroundColor:
                                theme.colorScheme.secondaryContainer,
                            foregroundColor:
                                theme.colorScheme.onSecondaryContainer,
                          ),
                          onPressed: controller.setWallpaper,
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(L10n.of(context).setWallpaper),
                        ),
                        trailing: accountConfig.wallpaperUrl == null
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.delete_outlined),
                                color: theme.colorScheme.error,
                                onPressed: controller.deleteChatWallpaper,
                              ),
                      ),
                    if (accountConfig.wallpaperUrl != null) ...[
                      ListTile(
                        title: Text(L10n.of(context).opacity),
                        trailing: isGrok
                            ? valuePill(
                                '${(controller.wallpaperOpacity * 100).round()}%',
                              )
                            : null,
                      ),
                      Padding(
                        padding: isGrok
                            ? const EdgeInsets.fromLTRB(8, 0, 8, 4)
                            : EdgeInsets.zero,
                        child: Slider.adaptive(
                          min: 0.1,
                          max: 1.0,
                          divisions: 9,
                          semanticFormatterCallback: (d) => d.toString(),
                          value: controller.wallpaperOpacity,
                          onChanged: controller.updateWallpaperOpacity,
                          onChangeEnd: controller.saveWallpaperOpacity,
                        ),
                      ),
                      ListTile(
                        title: Text(L10n.of(context).blur),
                        trailing: isGrok
                            ? valuePill(
                                '${controller.wallpaperBlur.toStringAsFixed(0)} px',
                              )
                            : null,
                      ),
                      Padding(
                        padding: isGrok
                            ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
                            : EdgeInsets.zero,
                        child: Slider.adaptive(
                          min: 0.0,
                          max: 10.0,
                          divisions: 10,
                          semanticFormatterCallback: (d) => d.toString(),
                          value: controller.wallpaperBlur,
                          onChanged: controller.updateWallpaperBlur,
                          onChangeEnd: controller.saveWallpaperBlur,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            if (!isGrok) ...fontSizeControls,
          ],
        ),
      ),
    );
  }
}

class _ThemeModeCards extends StatelessWidget {
  const _ThemeModeCards({required this.controller});
  final SettingsStyleController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final choices = <(ThemeMode, String, IconData)>[
      (ThemeMode.system, l10n.systemTheme, Icons.brightness_6),
      (ThemeMode.light, l10n.lightTheme, Icons.light_mode),
      (ThemeMode.dark, l10n.darkTheme, Icons.dark_mode),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < choices.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: AppearanceSelectionTile(
                label: choices[i].$2,
                selected: controller.currentTheme == choices[i].$1,
                onTap: () => controller.switchTheme(choices[i].$1),
                child: Icon(choices[i].$3, size: 27),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
