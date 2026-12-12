// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/init_with_restore.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Never mount chat consumers with a partially initialized client.
class SessionStartupGate extends StatefulWidget {
  final List<Client> clients;
  final List<String> unavailableClientNames;
  final SharedPreferences store;
  final Widget Function(List<Client>) builder;

  const SessionStartupGate({
    required this.clients,
    required this.unavailableClientNames,
    required this.store,
    required this.builder,
    super.key,
  });

  @override
  State<SessionStartupGate> createState() => _SessionStartupGateState();
}

class _SessionStartupGateState extends State<SessionStartupGate> {
  bool _busy = false;
  List<Client>? _activeClients;
  late final List<String> _unavailableClientNames = List.of(
    widget.unavailableClientNames,
  );

  bool _failed(Client client) =>
      client is SessionPreservingClient && client.startupFailed;

  Future<void> _retry() async {
    setState(() => _busy = true);
    try {
      for (var i = 0; i < widget.clients.length; i++) {
        final old = widget.clients[i];
        if (!_failed(old)) continue;
        await old.dispose();
        old.httpClient.close();
        Client client;
        try {
          client = await ClientManager.createClient(
            old.clientName,
            widget.store,
          );
        } catch (error, stack) {
          Logs().w('Unable to reopen session database', error, stack);
          await widget.store.setBool(
            SessionDatabaseUnavailable.storageKey(old.clientName),
            true,
          );
          _unavailableClientNames.add(old.clientName);
          widget.clients.removeAt(i--);
          continue;
        }
        widget.clients[i] = client;
        try {
          await client.initWithRestore(
            retryRecovery: true,
            preferredHomeserver: await ClientManager.selectPreferredHomeserver(
              client,
              widget.store,
            ),
          );
        } catch (error, stack) {
          Logs().w('Session startup retry failed', error, stack);
        }
      }
      for (final name in List<String>.of(_unavailableClientNames)) {
        try {
          final client = await ClientManager.createClient(name, widget.store);
          await widget.store.remove(
            SessionDatabaseUnavailable.storageKey(name),
          );
          widget.clients.add(client);
          _unavailableClientNames.remove(name);
          try {
            await client.initWithRestore(
              retryRecovery: true,
              preferredHomeserver:
                  await ClientManager.selectPreferredHomeserver(
                    client,
                    widget.store,
                  ),
            );
          } catch (error, stack) {
            Logs().w('Session startup retry failed', error, stack);
          }
        } catch (error, stack) {
          Logs().w('Unable to reopen session database', error, stack);
        }
      }
    } catch (error, stack) {
      Logs().w('Unable to recreate client for startup retry', error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _continue() async {
    setState(() => _busy = true);
    try {
      final clients = widget.clients
          .where((client) => !_failed(client))
          .toList();
      if (clients.isEmpty) {
        // A new login must never overwrite a failed session's database.
        final name =
            'FluffyChat recovery ${DateTime.now().microsecondsSinceEpoch}';
        final client = await ClientManager.createClient(name, widget.store);
        await ClientManager.addClientNameToStore(name, widget.store);
        clients.add(client);
      }
      if (mounted) setState(() => _activeClients = clients);
    } catch (error, stack) {
      Logs().w('Unable to open another session', error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeClients;
    if (active != null) return widget.builder(active);
    if (_unavailableClientNames.isEmpty && !widget.clients.any(_failed)) {
      return widget.builder(widget.clients);
    }
    if (widget.clients.any((client) => client.isLogged())) {
      final ready = widget.clients
          .where((client) => client.isLogged())
          .toList();
      _activeClients = ready;
      if (_unavailableClientNames.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final l10n = L10n.of(context);
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                '${l10n.sessionStartupPreserved} ${l10n.pendingSessions}',
              ),
            ),
          );
        });
      }
      return widget.builder(ready);
    }
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.initAppError)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.sessionStartupPreserved),
              const SizedBox(height: 16),
              if (_busy) const CircularProgressIndicator(),
              FilledButton(
                onPressed: _busy ? null : _retry,
                child: Text(l10n.tryAgain),
              ),
              TextButton(
                onPressed: _busy ? null : _continue,
                child: Text(l10n.sessionStartupContinue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
