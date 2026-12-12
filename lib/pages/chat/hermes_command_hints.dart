// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/hermes_commands.dart';

String hermesCommandExample(HermesCommand command) => switch (command.name) {
  'model' => '/model [provider/model]',
  'compress' => '/compress [focus]',
  'bg' => '/bg <task>',
  'steer' => '/steer <instruction>',
  'btw' => '/btw <note>',
  _ => '/${command.name}',
};

String hermesCommandHint(L10n l10n, HermesCommand command) {
  if (command.description.trim().isNotEmpty) {
    return command.description.trim();
  }
  return switch (command.name) {
    'status' => l10n.hermesCommandStatusDescription,
    'new' => l10n.hermesCommandNewDescription,
    'reset' => l10n.hermesCommandResetDescription,
    'restart' => l10n.hermesCommandRestartDescription,
    'help' => l10n.hermesCommandHelpDescription,
    'model' => l10n.hermesCommandModelDescription,
    'stop' => l10n.hermesCommandStopDescription,
    'compress' => l10n.hermesCommandCompressDescription,
    'retry' => l10n.hermesCommandRetryDescription,
    'undo' => l10n.hermesCommandUndoDescription,
    'skills' => l10n.hermesCommandSkillsDescription,
    'tasks' => l10n.hermesCommandTasksDescription,
    'bg' => l10n.hermesCommandBgDescription,
    'steer' => l10n.hermesCommandSteerDescription,
    'btw' => l10n.hermesCommandBtwDescription,
    'usage' => l10n.hermesCommandUsageDescription,
    'cron' => l10n.hermesCommandCronDescription,
    'yolo' => l10n.hermesCommandYoloDescription,
    'context' => l10n.hermesCommandContextDescription,
    _ => l10n.hermesCommandGenericDescription,
  };
}
