// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/feature_switches.dart';
import 'package:fluffychat/utils/session_preserving_client.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PendingSessionsPage extends StatefulWidget {
  final SharedPreferences store;

  const PendingSessionsPage({required this.store, super.key});

  static List<String> pendingSessionNames(SharedPreferences store) =>
      (store.getStringList(ClientManager.clientNamespace) ?? [])
          .where(
            (name) =>
                store.getBool(SessionRecoveryRequired.storageKey(name)) ==
                    true ||
                store.getBool(SessionDatabaseUnavailable.storageKey(name)) ==
                    true,
          )
          .toList();

  @override
  State<PendingSessionsPage> createState() => _PendingSessionsPageState();
}

class _PendingSessionsPageState extends State<PendingSessionsPage> {
  bool _busy = false;

  Future<void> _scheduleRetry(String name) async {
    setState(() => _busy = true);
    try {
      // Recreate this client on the next startup, not beside a live client
      // using the same database. Never touch the stored session itself.
      final databaseSaved = await widget.store.remove(
        SessionDatabaseUnavailable.storageKey(name),
      );
      final recoverySaved = await widget.store.remove(
        SessionRecoveryRequired.storageKey(name),
      );
      if (databaseSaved && recoverySaved) {
        notifyFeatureSwitchesChanged();
      }
      if (!mounted) return;
      final l10n = L10n.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            databaseSaved && recoverySaved
                ? l10n.sessionRecoveryRetryScheduled
                : l10n.oopsSomethingWentWrong,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L10n.of(context).oopsSomethingWentWrong)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final names = PendingSessionsPage.pendingSessionNames(widget.store);
    return GrokPage(
      title: l10n.pendingSessions,
      scrollBehindHeader: true,
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        child: GrokColumn(
          children: [
            ListTile(title: Text(l10n.pendingSessionsHelp)),
            if (names.isEmpty) ListTile(title: Text(l10n.noPendingSessions)),
            for (final name in names)
              ListTile(
                title: Text(name),
                subtitle: Text(
                  widget.store.getBool(
                            SessionDatabaseUnavailable.storageKey(name),
                          ) ==
                          true
                      ? l10n.initAppError
                      : switch (widget.store.getString(
                          SessionRecoveryRequired.reasonKey(name),
                        )) {
                          'backup_missing' => l10n.sessionRecoveryBackupMissing,
                          'backup_missing_keys' =>
                            l10n.sessionRecoveryBackupMissingKeys,
                          'backup_identity_mismatch' =>
                            l10n.sessionRecoveryBackupMismatch,
                          _ => l10n.sessionRecoveryReasonUnknown,
                        },
                ),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _scheduleRetry(name),
                  child: Text(l10n.sessionRecoveryRetryNextStart),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
