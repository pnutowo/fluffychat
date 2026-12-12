// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/command_hints.dart';
import 'package:fluffychat/pages/chat/hermes_command_hints.dart';
import 'package:fluffychat/pages/chat/hermes_quick_bar.dart';
import 'package:fluffychat/utils/hermes_api.dart';
import 'package:fluffychat/utils/hermes_commands.dart';
import 'package:fluffychat/utils/hermes_gateway_profiles.dart';
import 'package:fluffychat/utils/native_commands.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_chat_commands_view.dart';

class SettingsChatCommands extends StatefulWidget {
  const SettingsChatCommands({super.key});

  @override
  SettingsChatCommandsController createState() =>
      SettingsChatCommandsController();
}

class SettingsChatCommandsController extends State<SettingsChatCommands> {
  void updateState() => setState(() {});

  NativeCommandConfiguration get nativeCommandConfiguration =>
      NativeCommandConfiguration.current;

  List<NativeCommandDefinition> get nativeCommands =>
      NativeCommandCatalog.forNames(Matrix.of(context).client.commands.keys);

  List<MapEntry<String, String>> get nativeCommandAliases {
    return nativeCommandConfiguration.aliases.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
  }

  String nativeCommandDescription(String command) =>
      commandHint(L10n.of(context), command);

  bool nativeCommandEnabled(String command) =>
      nativeCommandConfiguration.isEnabled(command);

  bool nativeCommandVisible(String command) =>
      nativeCommandConfiguration.isVisible(command);

  Future<void> setNativeCommandEnabled(String command, bool enabled) async {
    final name = HermesCommand.normalizeName(command);
    if (name == null || name == 'send') return;

    final configuration = nativeCommandConfiguration;
    if (enabled) {
      configuration.disabled.remove(name);
    } else {
      configuration.disabled.add(name);
    }
    await configuration.save();
    if (mounted) updateState();
  }

  Future<void> setNativeCommandVisible(String command, bool visible) async {
    final name = HermesCommand.normalizeName(command);
    if (name == null || name == 'send') return;

    final configuration = nativeCommandConfiguration;
    if (visible) {
      configuration.hidden.remove(name);
    } else {
      configuration.hidden.add(name);
    }
    await configuration.save();
    if (mounted) updateState();
  }

  Future<void> editNativeCommandAliasAction([
    MapEntry<String, String>? existing,
  ]) async {
    final l10n = L10n.of(context);
    final clientCommands = Matrix.of(
      context,
    ).client.commands.keys.map((command) => command.toLowerCase()).toSet();
    final configuration = nativeCommandConfiguration;

    final inputAlias = await showTextInputDialog(
      autocorrect: false,
      useRootNavigator: false,
      context: context,
      title: existing == null
          ? l10n.addNativeCommandAlias
          : l10n.editNativeCommandAlias,
      labelText: l10n.nativeCommandAliasName,
      hintText: l10n.nativeCommandAliasNameHint,
      initialText: existing?.key,
      validator: (input) {
        final alias = HermesCommand.normalizeName(input);
        if (alias == null) return l10n.nativeCommandAliasInvalidName;
        if (NativeCommandCatalog.isNativeName(alias) ||
            clientCommands.contains(alias)) {
          return l10n.nativeCommandAliasReserved;
        }
        if (HermesCommand.decode(
          AppSettings.hermesCommands.value,
        ).any((command) => command.name == alias)) {
          return l10n.nativeCommandAliasConflictsWithHermes;
        }
        if (configuration.aliases.containsKey(alias) &&
            alias != existing?.key) {
          return l10n.nativeCommandAliasAlreadyExists;
        }
        return null;
      },
    );
    if (inputAlias == null) return;
    final alias = HermesCommand.normalizeName(inputAlias);
    if (alias == null) return;
    if (!mounted) return;

    final inputTarget = await showTextInputDialog(
      autocorrect: false,
      useRootNavigator: false,
      context: context,
      title: l10n.editNativeCommandAlias,
      labelText: l10n.nativeCommandAliasTarget,
      hintText: l10n.nativeCommandAliasTargetHint,
      initialText: existing?.value,
      validator: (input) {
        final target = HermesCommand.normalizeName(input);
        if (target == null || !clientCommands.contains(target)) {
          return l10n.nativeCommandAliasInvalidTarget;
        }
        return null;
      },
    );
    if (inputTarget == null) return;
    final target = HermesCommand.normalizeName(inputTarget);
    if (target == null) return;

    if (existing != null) configuration.aliases.remove(existing.key);
    configuration.aliases[alias] = target;
    await configuration.save();
    if (mounted) updateState();
  }

  Future<void> removeNativeCommandAliasAction(String alias) async {
    final l10n = L10n.of(context);
    final result = await showOkCancelAlertDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.deleteNativeCommandAlias,
      message: l10n.nativeCommandAliasDeleteConfirmation(alias),
      okLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (result != OkCancelResult.ok) return;

    final configuration = nativeCommandConfiguration;
    configuration.aliases.remove(alias);
    await configuration.save();
    if (mounted) updateState();
  }

  List<HermesCommand> get hermesCommands =>
      HermesCommand.decode(AppSettings.hermesCommands.value);

  String get hermesBotIds => AppSettings.hermesBotIds.value.trim();

  List<HermesQuickAction> get hermesQuickActions =>
      HermesQuickAction.decode(AppSettings.hermesQuickActions.value);

  String get hermesApiBaseUrl => HermesGatewayEndpointPool.effectiveBaseUrl;

  String hermesApiSummary(L10n l10n) {
    final profiles = HermesGatewayProfileStore.loadProfiles();
    if (profiles.isEmpty) {
      return '${l10n.hermesApiNotConfigured} · ${l10n.hermesApiSettingsSubtitle}';
    }
    if (profiles.length > 1) {
      final def =
          profiles.where((p) => p.isDefault).firstOrNull ?? profiles.first;
      return '${l10n.hermesProfileCount(profiles.length)} · ${def.displayName}';
    }
    final only = profiles.first;
    final modeLabel = switch (only.endpointMode) {
      HermesGatewayEndpointPool.modeLocal => l10n.hermesApiModeLocal,
      HermesGatewayEndpointPool.modeRemote => l10n.hermesApiModeRemote,
      _ => l10n.hermesApiModeAuto,
    };
    return '$modeLabel · ${only.effectiveBaseUrl}';
  }

  Future<void> configureHermesApiAction() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const HermesGatewayProfilesPage()),
    );
    if (mounted) updateState();
  }

  Future<void> clearHermesModelCacheAction() async {
    hermesGatewayModelCatalogs.clear();
    hermesGatewayModelCatalog.value = null;
    hermesCpaModels.value = const [];
    await AppSettings.hermesRoomModelHistory.setItem('{}');
    hermesConfigRevision.value++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L10n.of(context).hermesClearModelCacheDone)),
    );
  }

  Future<void> manageHermesQuickActionsAction() async {
    await showHermesQuickActionsSheet(context);
    if (mounted) updateState();
  }

  Future<void> editHermesBotIdsAction() async {
    final l10n = L10n.of(context);
    final input = await showTextInputDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.hermesBotIds,
      hintText: l10n.hermesBotIdsHint,
      initialText: AppSettings.hermesBotIds.value,
      maxLines: 2,
    );
    if (input == null) return;
    await AppSettings.hermesBotIds.setItem(input.trim());
    if (mounted) updateState();
  }

  String hermesCommandDescription(HermesCommand command) =>
      hermesCommandHint(L10n.of(context), command);

  Future<void> editHermesCommandAction([HermesCommand? existing]) async {
    final l10n = L10n.of(context);
    final inputName = await showTextInputDialog(
      autocorrect: false,
      useRootNavigator: false,
      context: context,
      title: existing == null ? l10n.addHermesCommand : l10n.editHermesCommand,
      labelText: l10n.hermesCommandName,
      hintText: l10n.hermesCommandNameHint,
      initialText: existing?.name,
      validator: (input) {
        final name = HermesCommand.normalizeName(input);
        if (name == null) return l10n.hermesCommandInvalidName;
        if (Matrix.of(context).client.commands.keys.contains(name)) {
          return l10n.hermesCommandConflictsWithBuiltIn;
        }
        if (NativeCommandConfiguration.current.aliases.containsKey(name)) {
          return l10n.hermesCommandConflictsWithNativeAlias;
        }
        final alreadyExists = hermesCommands.any(
          (command) => command.name == name && command.name != existing?.name,
        );
        return alreadyExists ? l10n.hermesCommandAlreadyExists : null;
      },
    );
    if (inputName == null) return;
    final name = HermesCommand.normalizeName(inputName);
    if (name == null) return;
    if (!mounted) return;

    final description = await showTextInputDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.hermesCommandDescription,
      hintText: l10n.hermesCommandDescriptionHint,
      initialText: existing?.description,
      maxLines: 3,
    );
    if (description == null) return;
    if (!mounted) return;

    final commands = hermesCommands;
    final updated = HermesCommand(name: name, description: description.trim());
    final index = existing == null
        ? -1
        : commands.indexWhere((command) => command.name == existing.name);
    if (index == -1) {
      commands.add(updated);
    } else {
      commands[index] = updated;
    }
    await AppSettings.hermesCommands.setItem(HermesCommand.encode(commands));
    updateState();
  }

  Future<void> removeHermesCommandAction(HermesCommand command) async {
    final l10n = L10n.of(context);
    final result = await showOkCancelAlertDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.deleteHermesCommand,
      message: l10n.hermesCommandDeleteConfirmation(command.name),
      okLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (result != OkCancelResult.ok) return;

    final commands = hermesCommands
      ..removeWhere((item) => item.name == command.name);
    await AppSettings.hermesCommands.setItem(HermesCommand.encode(commands));
    updateState();
  }

  @override
  Widget build(BuildContext context) => SettingsChatCommandsView(this);
}
