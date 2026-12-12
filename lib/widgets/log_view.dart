// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show getSaveLocation;
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/persistent_error_log.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:share_plus/share_plus.dart';

class LogViewer extends StatefulWidget {
  const LogViewer({super.key});

  @override
  LogViewerState createState() => LogViewerState();
}

class LogViewerState extends State<LogViewer> {
  Level logLevel = Level.debug;
  double fontSize = 14;
  late Future<bool> _recordingEnabled = PersistentErrorLog.enabled;
  bool _changingRecording = false;
  bool _exporting = false;

  Future<void> _setRecordingEnabled(bool enabled) async {
    setState(() => _changingRecording = true);
    try {
      await PersistentErrorLog.setEnabled(enabled);
      if (mounted) setState(() => _recordingEnabled = Future.value(enabled));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L10n.of(context).persistentErrorLogsUpdateFailed),
          showCloseIcon: true,
        ),
      );
    } finally {
      if (mounted) setState(() => _changingRecording = false);
    }
  }

  Future<void> _exportErrorLogs() async {
    final l10n = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    File? export;
    try {
      export = await PersistentErrorLog.createExport();
      if (!mounted) return;
      if (export == null) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.noSavedErrorLogs), showCloseIcon: true),
        );
        return;
      }
      if (PlatformInfos.isMobile) {
        final box = context.findRenderObject() as RenderBox?;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(export.path, mimeType: 'text/plain')],
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      } else {
        final location = await getSaveLocation(
          suggestedName: PersistentErrorLog.exportName,
        );
        if (location == null) return;
        await export.copy(location.path);
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.fileHasBeenSavedAt(location.path)),
            showCloseIcon: true,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.errorLogsExportFailed),
          showCloseIcon: true,
        ),
      );
    } finally {
      try {
        await export?.delete();
      } on FileSystemException {
        // A future export replaces the snapshot in the temporary directory.
      }
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    // The switch below is the only way to turn the recording off, so hiding it
    // also stops writing the file instead of leaving it on silently.
    if (!AppSettings.errorLogTools.value) {
      unawaited(PersistentErrorLog.setEnabled(false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final outputEvents = Logs().outputEvents
        .where((e) => e.level.index <= logLevel.index)
        .toList();
    final l10n = L10n.of(context);
    String label(Level level) => switch (level) {
      Level.wtf => l10n.logCritical,
      Level.error => l10n.logError,
      Level.warning => l10n.logWarning,
      Level.info => l10n.logInfo,
      Level.debug => l10n.logDebug,
      Level.verbose => l10n.logVerbose,
    };
    return GrokPage(
      title: l10n.logs,
      leading: GrokNavChip.back(onTap: () => context.go('/')),
      actions: [
        if (!kIsWeb && AppSettings.errorLogTools.value)
          IconButton(
            tooltip: L10n.of(context).exportErrorLogs,
            onPressed: _exporting ? null : _exportErrorLogs,
            icon: _exporting
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
          ),
        IconButton(
          icon: const Icon(Icons.zoom_in_outlined),
          onPressed: fontSize >= 32 ? null : () => setState(() => fontSize++),
        ),
        IconButton(
          icon: const Icon(Icons.zoom_out_outlined),
          onPressed: fontSize <= 10 ? null : () => setState(() => fontSize--),
        ),
        PopupMenuButton<Level>(
          useRootNavigator: true,
          initialValue: logLevel,
          tooltip: label(logLevel),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (MediaQuery.sizeOf(context).width >= 420)
                  Text(label(logLevel)),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
          itemBuilder: (context) => Level.values
              .map(
                (level) =>
                    PopupMenuItem(value: level, child: Text(label(level))),
              )
              .toList(),
          onSelected: (Level level) => setState(() => logLevel = level),
        ),
      ],
      body: Column(
        children: [
          if (!kIsWeb && AppSettings.errorLogTools.value)
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: FutureBuilder<bool>(
                future: _recordingEnabled,
                builder: (context, snapshot) {
                  final l10n = L10n.of(context);
                  return SwitchListTile.adaptive(
                    title: Text(l10n.persistentErrorLogs),
                    subtitle: Text(l10n.persistentErrorLogsDescription),
                    value: snapshot.data ?? false,
                    onChanged: _changingRecording || !snapshot.hasData
                        ? null
                        : _setRecordingEnabled,
                  );
                },
              ),
            ),
          Expanded(
            child: ColoredBox(
              color: Colors.black,
              child: SafeArea(
                top: false,
                child: outputEvents.isEmpty
                    ? Center(
                        child: Text(
                          l10n.nothingFound,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : SelectionArea(
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: outputEvents.length,
                          itemBuilder: (context, i) => SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Text(
                              outputEvents[i].toDisplayString(),
                              style: TextStyle(
                                color: outputEvents[i].color,
                                fontFamily: 'monospace',
                                fontSize: fontSize,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension on LogEvent {
  Color get color {
    switch (level) {
      case Level.wtf:
        return Colors.purple;
      case Level.error:
        return Colors.red;
      case Level.warning:
        return Colors.orange;
      case Level.info:
        return Colors.green;
      case Level.debug:
        return Colors.white;
      case Level.verbose:
        return Colors.grey;
    }
  }

  String toDisplayString() {
    var str = '# [${level.toString().split('.').last.toUpperCase()}] $title';
    if (exception != null) {
      str += ' - $exception';
    }
    if (stackTrace != null) {
      str += '\n$stackTrace';
    }
    return str;
  }
}
