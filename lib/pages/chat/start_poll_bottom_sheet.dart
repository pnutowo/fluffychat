// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class StartPollBottomSheet extends StatefulWidget {
  final Room room;
  const StartPollBottomSheet({required this.room, super.key});

  @override
  State<StartPollBottomSheet> createState() => _StartPollBottomSheetState();
}

class _StartPollBottomSheetState extends State<StartPollBottomSheet> {
  final TextEditingController _bodyController = TextEditingController();
  bool _allowMultipleAnswers = false;
  final List<TextEditingController> _answers = [
    TextEditingController(),
    TextEditingController(),
  ];
  PollKind _pollKind = PollKind.disclosed;

  bool _canCreate = false;

  bool isLoading = false;

  String? _txid;

  Future<void> _createPoll() async {
    final proceed = await showTrustUserInRoomDialog(context, widget.room);
    if (!proceed || !mounted) return;
    try {
      var id = 0;
      _txid ??= widget.room.client.generateUniqueTransactionId();
      await widget.room.startPoll(
        question: _bodyController.text.trim(),
        answers: _answers
            .map(
              (answerController) => PollAnswer(
                id: (++id).toString(),
                mText: answerController.text.trim(),
              ),
            )
            .toList(),
        kind: _pollKind,
        maxSelections: _allowMultipleAnswers ? _answers.length : 1,
        txid: _txid,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e, s) {
      Logs().w('Unable to create poll', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
    }
  }

  void _updateCanCreate([_]) {
    final newCanCreate =
        _bodyController.text.trim().isNotEmpty &&
        !_answers.any((controller) => controller.text.trim().isEmpty);
    if (_canCreate != newCanCreate) {
      setState(() {
        _canCreate = newCanCreate;
      });
    }
  }

  @override
  void dispose() {
    _bodyController.dispose();
    for (final answerController in _answers) {
      answerController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const maxAnswers = 10;
    return GrokSheet(
      title: L10n.of(context).startPoll,
      onClose: () => Navigator.of(context).pop(),
      scrollBehindHeader: true,
      body: ListView(
        // The cards of the Grok style run to the page margins themselves, so the
        // extra inset is only needed by the stock Material form.
        padding: GrokStyle.isActive
            ? EdgeInsets.only(
                top: GrokStyle.floatingHeaderExtent + 8,
                bottom: 8 + MediaQuery.paddingOf(context).bottom,
              )
            : const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        children: [
          if (GrokStyle.isActive)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _bodyController,
                scrollPadding: EdgeInsets.only(
                  top: GrokStyle.floatingHeaderExtent + 20,
                  left: 20,
                  right: 20,
                  bottom: 20,
                ),
                minLines: 2,
                maxLines: 4,
                maxLength: 1024,
                onChanged: _updateCanCreate,
                decoration: InputDecoration(
                  hintText: L10n.of(context).pollQuestion,
                  counter: const SizedBox.shrink(),
                ),
              ),
            )
          else
            TextField(
              controller: _bodyController,
              minLines: 2,
              maxLines: 4,
              maxLength: 1024,
              onChanged: _updateCanCreate,
              decoration: InputDecoration(
                hintText: L10n.of(context).pollQuestion,
                counter: const SizedBox.shrink(),
              ),
            ),
          if (GrokStyle.isActive)
            const SizedBox(height: 8)
          else
            const Divider(height: 32),
          ..._answers.map(
            (answerController) => Padding(
              padding: GrokStyle.isActive
                  ? const EdgeInsetsDirectional.only(
                      start: 20,
                      end: 20,
                      bottom: 16.0,
                    )
                  : const EdgeInsets.only(bottom: 16.0),
              child: TextField(
                controller: answerController,
                // The classic field keeps the stock scroll padding it has always
                // used, which is the default EdgeInsets.all(20).
                scrollPadding: GrokStyle.isActive
                    ? EdgeInsets.only(
                        top: GrokStyle.floatingHeaderExtent + 20,
                        left: 20,
                        right: 20,
                        bottom: 20,
                      )
                    : const EdgeInsets.all(20),
                onChanged: _updateCanCreate,
                maxLength: 64,
                decoration: InputDecoration(
                  counter: const SizedBox.shrink(),
                  hintText: L10n.of(context).answerOption,
                  suffixIcon: _answers.length == 2
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.cancel_outlined),
                          onPressed: () => setState(() {
                            _answers.remove(answerController..dispose());
                          }),
                        ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: GrokStyle.isActive
                  ? const EdgeInsetsDirectional.only(start: 8)
                  : EdgeInsets.zero,
              child: TextButton.icon(
                icon: const Icon(Icons.add_outlined),
                onPressed: _answers.length < maxAnswers
                    ? () => setState(() {
                        _answers.add(TextEditingController());
                      })
                    : null,
                label: Text(L10n.of(context).addAnswerOption),
              ),
            ),
          ),
          if (GrokStyle.isActive) ...[
            const SizedBox(height: 8),
            GrokColumn(
              children: [
                GrokRow(
                  title: L10n.of(context).answersVisible,
                  titleMaxLines: 2,
                  chevron: false,
                  verticalPadding: GrokStyle.switchRowVerticalPadding,
                  trailing: Switch.adaptive(
                    value: _pollKind == PollKind.disclosed,
                    onChanged: (allow) => setState(() {
                      _pollKind = allow
                          ? PollKind.disclosed
                          : PollKind.undisclosed;
                    }),
                  ),
                ),
                GrokRow(
                  title: L10n.of(context).allowMultipleAnswers,
                  titleMaxLines: 2,
                  chevron: false,
                  verticalPadding: GrokStyle.switchRowVerticalPadding,
                  trailing: Switch.adaptive(
                    value: _allowMultipleAnswers,
                    onChanged: (allow) => setState(() {
                      _allowMultipleAnswers = allow;
                    }),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 20,
                end: 20,
                top: 16,
                bottom: 16,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: !isLoading && _canCreate ? _createPoll : null,
                  child: isLoading
                      ? const LinearProgressIndicator()
                      : Text(L10n.of(context).startPoll),
                ),
              ),
            ),
          ] else ...[
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Switch.adaptive(
                value: _pollKind == PollKind.disclosed,
                onChanged: (allow) => setState(() {
                  _pollKind = allow ? PollKind.disclosed : PollKind.undisclosed;
                }),
              ),
              title: Text(L10n.of(context).answersVisible),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Switch.adaptive(
                value: _allowMultipleAnswers,
                onChanged: (allow) => setState(() {
                  _allowMultipleAnswers = allow;
                }),
              ),
              title: Text(L10n.of(context).allowMultipleAnswers),
            ),
            ElevatedButton(
              onPressed: !isLoading && _canCreate ? _createPoll : null,
              child: isLoading
                  ? const LinearProgressIndicator()
                  : Text(L10n.of(context).startPoll),
            ),
          ],
        ],
      ),
    );
  }
}
