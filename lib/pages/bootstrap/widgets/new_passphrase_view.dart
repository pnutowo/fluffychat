// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/bootstrap/view_model/bootstrap_view_model.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

class NewPassphraseView extends StatelessWidget {
  final BootstrapViewModel viewModel;

  const NewPassphraseView(this.viewModel, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;
    final canCreatePassphrase =
        viewModel.value.newPassphraseEqualsRepeatPassphrase &&
        viewModel.value.newPassphraseNumbers &&
        viewModel.value.newPassphraseSpecialCharacters &&
        viewModel.value.newPassphraseUpperAndLowerCase &&
        viewModel.value.newPassphraseLongEnough;
    final checks = <Widget>[
      _PassphraseCheckListTile(
        checked: viewModel.value.newPassphraseEqualsRepeatPassphrase,
        label: L10n.of(context).passphrasesMatch,
      ),
      _PassphraseCheckListTile(
        checked: viewModel.value.newPassphraseLongEnough,
        label: L10n.of(context).passphraseLengthRequirement,
      ),
      _PassphraseCheckListTile(
        checked: viewModel.value.newPassphraseUpperAndLowerCase,
        label: L10n.of(context).passphraseUpperAndLowerCaseRequirement,
      ),
      _PassphraseCheckListTile(
        checked: viewModel.value.newPassphraseSpecialCharacters,
        label: L10n.of(context).passphraseSpecialCharactersRequirement,
      ),
      _PassphraseCheckListTile(
        checked: viewModel.value.newPassphraseNumbers,
        label: L10n.of(context).passphraseNumberRequirement,
      ),
    ];

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: isGrok ? GrokStyle.cardMargin : 16.0,
        vertical: 16.0,
      ),
      children: [
        Text(
          L10n.of(context).newPassphraseDescription,
          textAlign: .center,
          style: isGrok
              ? TextStyle(fontSize: 14, color: theme.grokSubtitleColor)
              : null,
        ),
        const SizedBox(height: 16),
        GrokField(
          obscureText: viewModel.value.obscureText,
          readOnly: viewModel.value.isLoading,
          autocorrect: false,
          controller: viewModel.newPassphraseController,
          suffixIcon: IconButton(
            icon: Icon(
              viewModel.value.obscureText
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: viewModel.toggleObscureText,
          ),
          hintText: L10n.of(context).newPassphrase,
        ),
        const SizedBox(height: 16),
        GrokField(
          obscureText: viewModel.value.obscureText,
          readOnly: viewModel.value.isLoading,
          autocorrect: false,
          controller: viewModel.repeatPassphraseController,
          hintText: L10n.of(context).repeatPassphrase,
        ),
        SizedBox(height: isGrok ? 24 : 16),
        GrokButton(
          label: L10n.of(context).continueText,
          loading: viewModel.value.isLoading,
          onPressed: canCreatePassphrase && !viewModel.value.isLoading
              ? () => viewModel.setOrSkipPassphrase(
                  viewModel.newPassphraseController.text,
                  context,
                )
              : null,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: viewModel.value.isLoading
              ? null
              : () => viewModel.setOrSkipPassphrase(null, context),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: Text(L10n.of(context).skip),
        ),
        const SizedBox(height: 12),
        if (isGrok)
          // The requirements read as one checklist card, the way Grok groups
          // everything that belongs together.
          GrokCard(children: checks)
        else
          for (final check in checks) ...[check, const SizedBox(height: 16)],
      ],
    );
  }
}

class _PassphraseCheckListTile extends StatelessWidget {
  final String label;
  final bool checked;
  const _PassphraseCheckListTile({required this.label, required this.checked});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = checked
        ? theme.brightness == Brightness.light
              ? Colors.green.shade800
              : Colors.green.shade300
        : theme.colorScheme.error;
    if (GrokStyle.isActive) {
      return GrokRow(
        leading: Icon(
          checked ? Icons.check_circle_outlined : Icons.circle_outlined,
          size: GrokStyle.iconSize,
          color: color,
        ),
        title: label,
        titleMaxLines: 3,
        chevron: false,
        verticalPadding: 11,
      );
    }
    return Row(
      spacing: 8.0,
      children: [
        Icon(
          checked ? Icons.check_circle_outlined : Icons.circle_outlined,
          color: color,
          size: 20,
        ),
        Text(label, style: TextStyle(fontSize: 12)),
      ],
    );
  }
}
