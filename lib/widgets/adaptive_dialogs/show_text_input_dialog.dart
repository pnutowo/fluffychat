// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/adaptive_dialog_action.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/dialog_text_field.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';

Future<String?> showTextInputDialog({
  required BuildContext context,
  required String title,
  String? message,
  String? okLabel,
  String? cancelLabel,
  bool useRootNavigator = true,
  String? hintText,
  String? labelText,
  String? initialText,
  String? prefixText,
  String? suffixText,
  bool obscureText = false,
  bool isDestructive = false,
  int? minLines,
  int? maxLines,
  String? Function(String input)? validator,
  TextInputType? keyboardType,
  int? maxLength,
  bool autocorrect = true,
}) {
  return showAdaptiveDialog<String>(
    context: context,
    useRootNavigator: useRootNavigator,
    builder: (context) => _InputDialogResources(
      initialText: initialText,
      builder: (context, controller, error) {
        return AlertDialog.adaptive(
          scrollable: true,
          title: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 256),
            child: Text(title),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 256),
            child: Column(
              mainAxisSize: .min,
              children: [
                if (message != null)
                  SelectableLinkify(
                    text: message,
                    textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    linkStyle: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      decorationColor: Theme.of(context).colorScheme.primary,
                    ),
                    options: const LinkifyOptions(humanize: false),
                    onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
                  ),
                const SizedBox(height: 16),
                ValueListenableBuilder<String?>(
                  valueListenable: error,
                  builder: (context, error, _) {
                    return DialogTextField(
                      hintText: hintText,
                      errorText: error,
                      labelText: labelText,
                      controller: controller,
                      initialText: initialText,
                      prefixText: prefixText,
                      suffixText: suffixText,
                      minLines: minLines,
                      maxLines: maxLines,
                      maxLength: maxLength,
                      keyboardType: keyboardType,
                      obscureText: obscureText,
                      autocorrect: autocorrect,
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            AdaptiveDialogAction(
              onPressed: () => Navigator.of(context).pop(null),
              child: Text(cancelLabel ?? L10n.of(context).cancel),
            ),
            AdaptiveDialogAction(
              onPressed: () {
                final input = controller.text;
                final errorText = validator?.call(input);
                if (errorText != null) {
                  error.value = errorText;
                  return;
                }
                Navigator.of(context).pop<String>(input);
              },
              autofocus: true,
              child: Text(
                okLabel ?? L10n.of(context).ok,
                style: isDestructive
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _InputDialogResources extends StatefulWidget {
  final String? initialText;
  final Widget Function(
    BuildContext,
    TextEditingController,
    ValueNotifier<String?>,
  )
  builder;
  const _InputDialogResources({this.initialText, required this.builder});
  @override
  State<_InputDialogResources> createState() => _InputDialogResourcesState();
}

class _InputDialogResourcesState extends State<_InputDialogResources> {
  late final controller = TextEditingController(text: widget.initialText);
  final error = ValueNotifier<String?>(null);
  @override
  void dispose() {
    controller.dispose();
    error.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, controller, error);
}
