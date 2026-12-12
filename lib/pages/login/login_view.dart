// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import 'login.dart';

class LoginView extends StatelessWidget {
  final LoginController controller;

  const LoginView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;

    final homeserver = controller.widget.client.homeserver
        ?.toString()
        .replaceFirst('https://', '');
    final title = homeserver == null
        ? L10n.of(context).loginWithMatrixId
        : L10n.of(context).logInTo(homeserver);

    // The Grok style aligns the form with the cards of the other pages, while
    // the classic style keeps the wider inset of the stock form.
    final fieldInset = isGrok ? GrokStyle.cardMargin : 24.0;

    return LoginScaffold(
      // The classic style keeps the upstream app bar: the back button only
      // exists while the form is idle, and its title sits flush against it.
      appBar: isGrok
          ? null
          : AppBar(
              leading: controller.loading
                  ? null
                  : const Center(child: BackButton()),
              automaticallyImplyLeading: !controller.loading,
              titleSpacing: !controller.loading ? 0 : null,
              title: Text(title),
            ),
      title: Text(title),
      leading: controller.loading
          ? null
          : GrokNavChip.back(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onTap: () => Navigator.of(context).maybePop(),
            ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 420;
          return AutofillGroup(
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: isGrok ? 0 : 8,
                vertical: isGrok && !compact ? 16 : 0,
              ),
              children: <Widget>[
                if (!compact) ...[
                  Center(
                    child: Hero(
                      tag: 'info-logo',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(isGrok ? 28 : 128),
                        child: Image.asset(
                          './assets/logo/mini/logo_mini.png',
                          width: isGrok ? 96 : 128,
                          height: isGrok ? 96 : 128,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: isGrok ? 28 : 16),
                ],
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: fieldInset),
                  child: isGrok
                      ? GrokField(
                          readOnly: controller.loading,
                          autocorrect: false,
                          autofocus: true,
                          onChanged: controller.checkWellKnownWithCoolDown,
                          controller: controller.usernameController,
                          textInputAction: TextInputAction.next,
                          autofillHints: controller.loading
                              ? null
                              : [AutofillHints.username],
                          prefixIcon: Icons.account_box_outlined,
                          errorText: controller.usernameError,
                          hintText: '@username:domain',
                          labelText: L10n.of(context).matrixId,
                        )
                      // The stock form paints its validation message orange
                      // and lets it wrap onto as many lines as it needs.
                      : TextField(
                          readOnly: controller.loading,
                          autocorrect: false,
                          autofocus: true,
                          onChanged: controller.checkWellKnownWithCoolDown,
                          controller: controller.usernameController,
                          textInputAction: TextInputAction.next,
                          autofillHints: controller.loading
                              ? null
                              : [AutofillHints.username],
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.account_box_outlined),
                            errorText: controller.usernameError,
                            errorStyle: const TextStyle(color: Colors.orange),
                            hintText: '@username:domain',
                            labelText: L10n.of(context).matrixId,
                          ),
                        ),
                ),
                SizedBox(height: isGrok ? 12 : 16),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: fieldInset),
                  child: isGrok
                      ? GrokField(
                          readOnly: controller.loading,
                          autocorrect: false,
                          autofillHints: controller.loading
                              ? null
                              : [AutofillHints.password],
                          controller: controller.passwordController,
                          textInputAction: TextInputAction.go,
                          obscureText: !controller.showPassword,
                          onSubmitted: (_) => controller.login(),
                          prefixIcon: Icons.lock_outlined,
                          errorText: controller.passwordError,
                          suffixIcon: IconButton(
                            onPressed: controller.toggleShowPassword,
                            icon: Icon(
                              controller.showPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: theme.composerIconColor,
                            ),
                          ),
                          hintText: '******',
                          labelText: L10n.of(context).password,
                        )
                      // The stock form paints its validation message orange
                      // and lets it wrap onto as many lines as it needs.
                      : TextField(
                          readOnly: controller.loading,
                          autocorrect: false,
                          autofillHints: controller.loading
                              ? null
                              : [AutofillHints.password],
                          controller: controller.passwordController,
                          textInputAction: TextInputAction.go,
                          obscureText: !controller.showPassword,
                          onSubmitted: (_) => controller.login(),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.lock_outlined),
                            errorText: controller.passwordError,
                            errorStyle: const TextStyle(color: Colors.orange),
                            suffixIcon: IconButton(
                              onPressed: controller.toggleShowPassword,
                              icon: Icon(
                                controller.showPassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: Colors.black,
                              ),
                            ),
                            hintText: '******',
                            labelText: L10n.of(context).password,
                          ),
                        ),
                ),
                SizedBox(height: isGrok ? 24 : 16),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: fieldInset),
                  child: isGrok
                      ? GrokButton(
                          label: L10n.of(context).login,
                          loading: controller.loading,
                          onPressed: controller.loading
                              ? null
                              : controller.login,
                        )
                      : ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                          ),
                          onPressed: controller.loading
                              ? null
                              : controller.login,
                          child: controller.loading
                              ? const LinearProgressIndicator()
                              : Text(L10n.of(context).login),
                        ),
                ),
                SizedBox(height: isGrok ? 4 : 16),
                if (homeserver != null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: fieldInset),
                    child: TextButton(
                      onPressed: controller.loading
                          ? () {}
                          : controller.passwordForgotten,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      child: Text(L10n.of(context).passwordForgotten),
                    ),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }
}
