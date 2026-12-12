// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

class SettingsSwitchListTile extends StatefulWidget {
  final AppSettings<bool?> setting;
  final String title;
  final String? subtitle;
  final Function(bool)? onChanged;
  final void Function(bool)? onSaved;
  final bool? defaultValue;

  const SettingsSwitchListTile.adaptive({
    super.key,
    required this.setting,
    required this.title,
    this.subtitle,
    this.onChanged,
    this.onSaved,
    this.defaultValue,
  });

  @override
  SettingsSwitchListTileState createState() => SettingsSwitchListTileState();
}

class SettingsSwitchListTileState extends State<SettingsSwitchListTile> {
  Future<void> _handleChanged(bool newValue) async {
    widget.onChanged?.call(newValue);
    await widget.setting.setItem(newValue);
    if (!mounted) return;
    widget.onSaved?.call(newValue);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = widget.subtitle;
    final value =
        widget.setting.value ??
        widget.defaultValue ??
        widget.setting.defaultValue ??
        false;
    if (GrokStyle.isActive) {
      final theme = Theme.of(context);
      return SwitchListTile.adaptive(
        value: value,
        contentPadding: const EdgeInsetsDirectional.symmetric(
          horizontal: GrokStyle.rowPadding,
          vertical: 6,
        ),
        title: Text(
          widget.title,
          style: (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
            fontSize: 15.5,
            fontWeight: FontWeight.w500,
            height: 1.32,
            letterSpacing: -0.1,
            color: theme.colorScheme.onSurface,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: GrokStyle.subtitleGap),
                child: Text(
                  subtitle,
                  style: (theme.textTheme.bodySmall ?? const TextStyle())
                      .copyWith(
                        fontSize: 12.5,
                        height: 1.42,
                        color: theme.grokSubtitleColor,
                      ),
                ),
              ),
        onChanged: _handleChanged,
      );
    }
    return SwitchListTile.adaptive(
      value: value,
      title: Text(widget.title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onChanged: _handleChanged,
    );
  }
}
