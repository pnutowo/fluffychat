// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ConfigViewer extends StatefulWidget {
  const ConfigViewer({super.key});

  @override
  State<ConfigViewer> createState() => _ConfigViewerState();
}

class _ConfigViewerState extends State<ConfigViewer> {
  String _searchQuery = '';

  Future<void> _changeSetting(
    AppSettings appSetting,
    SharedPreferences store,
    String initialValue,
  ) async {
    if (appSetting is AppSettings<bool>) {
      await appSetting.setItem(!(initialValue == 'true'));
      setState(() {});
      return;
    }

    final value = await showTextInputDialog(
      context: context,
      title: appSetting.name,
      hintText: appSetting.defaultValue.toString(),
      initialText: initialValue,
    );
    if (value == null) return;

    if (appSetting is AppSettings<String>) {
      await appSetting.setItem(value);
    }
    if (appSetting is AppSettings<int>) {
      await appSetting.setItem(int.parse(value));
    }
    if (appSetting is AppSettings<double>) {
      await appSetting.setItem(double.parse(value));
    }

    setState(() {});
  }

  Future<void> _reset() async {
    await AppSettings.reset();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    final filteredSettings = AppSettings.values
        .where((setting) {
          if (normalizedQuery.isEmpty) return true;
          return setting.name.toLowerCase().contains(normalizedQuery);
        })
        .toList(growable: false);

    final l10n = L10n.of(context);
    return GrokPage(
      title: MediaQuery.sizeOf(context).width < 440
          ? l10n.advancedConfigShort
          : l10n.advancedConfigurations,
      leading: GrokNavChip.back(onTap: () => context.go('/')),
      actions: [TextButton(onPressed: _reset, child: Text(l10n.reset))],
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GrokSearchField(
                  hintText: l10n.configSearchHint,
                  onChanged: (value) => setState(() => _searchQuery = value),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: filteredSettings.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.error.withValues(
                              alpha: 0.09,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            spacing: 10,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: theme.colorScheme.error,
                              ),
                              Expanded(
                                child: Text(
                                  l10n.manualConfigWarning,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      final store = Matrix.of(context).store;
                      final appSetting = filteredSettings[index - 1];
                      var value = '';
                      if (appSetting is AppSettings<String>) {
                        value = appSetting.value;
                      }
                      if (appSetting is AppSettings<int>) {
                        value = appSetting.value.toString();
                      }
                      if (appSetting is AppSettings<bool>) {
                        return SwitchListTile.adaptive(
                          title: Text(appSetting.name),
                          value: appSetting.value,
                          onChanged: (value) => _changeSetting(
                            appSetting,
                            store,
                            (!value).toString(),
                          ),
                        );
                      }
                      if (appSetting is AppSettings<double>) {
                        value = appSetting.value.toString();
                      }
                      return ListTile(
                        title: Text(appSetting.name),
                        subtitle: Text(value),
                        onTap: () => _changeSetting(appSetting, store, value),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
