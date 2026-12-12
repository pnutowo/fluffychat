// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/bootstrap/view_model/bootstrap_view_model.dart';
import 'package:fluffychat/utils/fluffy_share.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

class StoreRecoveryKeyView extends StatelessWidget {
  final BootstrapViewModel viewModel;
  const StoreRecoveryKeyView(this.viewModel, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;
    final checkboxes = [
      CheckboxListTile.adaptive(
        value: viewModel.value.recoveryKeyDownloaded,
        onChanged: (copied) =>
            viewModel.toggleRecoveryKeyDownloaded(copied, context),
        title: Text(L10n.of(context).saveAsFile),
      ),
      if (viewModel.supportsSecureStorage)
        CheckboxListTile.adaptive(
          value: viewModel.value.recoveryKeyStoredInSecureStorage,
          onChanged: viewModel.toggleRecoveryKeyStoredInSecureStorage,
          title: Text(_getSecureStorageLocalizedName(context)),
        ),
    ];
    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: isGrok ? GrokStyle.cardMargin : 16.0,
        vertical: 16.0,
      ),
      children: [
        Text(
          L10n.of(context).storeRecoveryKeyDescription,
          style: isGrok
              ? TextStyle(fontSize: 14, color: theme.grokSubtitleColor)
              : null,
        ),
        const SizedBox(height: 16),
        GrokField(
          // TODO: Dispose this
          controller: TextEditingController(text: viewModel.value.recoveryKey),
          readOnly: true,
          autocorrect: false,
          minLines: 2,
          maxLines: 4,
          suffixIcon: IconButton(
            icon: Icon(Icons.copy_outlined, color: theme.composerIconColor),
            onPressed: () => FluffyShare.share(
              viewModel.value.recoveryKey!,
              context,
              copyOnly: true,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (isGrok) GrokColumn(children: checkboxes) else ...checkboxes,
      ],
    );
  }

  String _getSecureStorageLocalizedName(BuildContext context) {
    if (PlatformInfos.isAndroid) {
      return L10n.of(context).storeInAndroidKeystore;
    }
    if (PlatformInfos.isIOS || PlatformInfos.isMacOS) {
      return L10n.of(context).storeInAppleKeyChain;
    }
    return L10n.of(context).storeSecurlyOnThisDevice;
  }
}
