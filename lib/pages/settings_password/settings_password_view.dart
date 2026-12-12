// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings_password/settings_password.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SettingsPasswordView extends StatefulWidget {
  final SettingsPasswordController controller;
  const SettingsPasswordView(this.controller, {super.key});

  @override
  State<SettingsPasswordView> createState() => _SettingsPasswordViewState();
}

class _SettingsPasswordViewState extends State<SettingsPasswordView> {
  final _visible = [false, false, false];
  SettingsPasswordController get controller => widget.controller;

  Widget _visibilityButton(int index) => IconButton(
    tooltip:
        '${L10n.of(context).password}: ${_visible[index] ? L10n.of(context).showLess : L10n.of(context).showMore}',
    isSelected: _visible[index],
    onPressed: controller.loading
        ? null
        : () => setState(() => _visible[index] = !_visible[index]),
    icon: Icon(
      _visible[index]
          ? Icons.visibility_off_outlined
          : Icons.visibility_outlined,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return GrokPage(
      scrollBehindHeader: true,
      classicBareAppBar: true,
      title: L10n.of(context).changePassword,
      body: ListTileTheme(
        iconColor: theme.colorScheme.onSurface,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                const SizedBox(height: 16),
                TextField(
                  controller: controller.oldPasswordController,
                  obscureText: !_visible[0],
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofocus: true,
                  readOnly: controller.loading,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.lock_outlined),
                    suffixIcon: _visibilityButton(0),
                    hintText: '********',
                    labelText: L10n.of(context).pleaseEnterYourCurrentPassword,
                    errorText: controller.oldPasswordError,
                  ),
                ),
                const Divider(height: 64),
                TextField(
                  controller: controller.newPassword1Controller,
                  obscureText: !_visible[1],
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  readOnly: controller.loading,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.lock_reset_outlined),
                    suffixIcon: _visibilityButton(1),
                    hintText: '********',
                    labelText: L10n.of(context).newPassword,
                    errorText: controller.newPassword1Error,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller.newPassword2Controller,
                  obscureText: !_visible[2],
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (!controller.loading) controller.changePassword();
                  },
                  autocorrect: false,
                  readOnly: controller.loading,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.repeat_outlined),
                    suffixIcon: _visibilityButton(2),
                    hintText: '********',
                    labelText: L10n.of(context).repeatPassword,
                    errorText: controller.newPassword2Error,
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: controller.loading
                        ? null
                        : controller.changePassword,
                    child: controller.loading
                        ? const LinearProgressIndicator()
                        : Text(L10n.of(context).changePassword),
                  ),
                ),
                const SizedBox(height: 16),
                TextButton(
                  child: Text(L10n.of(context).passwordRecoverySettings),
                  onPressed: () => context.go('/rooms/settings/security/3pid'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
