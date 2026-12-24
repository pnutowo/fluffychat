// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/adaptive_dialog_action.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/universal_html.dart' as html;
import 'package:url_launcher/url_launcher.dart';

class ErrorReporter {
  final BuildContext? context;
  final String? message;

  static bool _isDialogScheduledOrOpen = false;
  static final Map<String, DateTime> _recentSignatures = {};
  static const Duration _duplicateCooldown = Duration(minutes: 1);

  const ErrorReporter(this.context, [this.message]);

  @visibleForTesting
  static void resetForTest() {
    _isDialogScheduledOrOpen = false;
    _recentSignatures.clear();
  }

  static bool shouldIgnoreError(Object error) {
    if (error is IOException ||
        error is SocketException ||
        error is TlsException ||
        error is http.ClientException ||
        error is TimeoutException ||
        error is SyncConnectionException ||
        error is HomeserverEndpointPoolUnreachableException) {
      return true;
    }
    if (error is MatrixException &&
        {
          MatrixError.M_UNKNOWN_TOKEN,
          MatrixError.M_LIMIT_EXCEEDED,
        }.contains(error.error)) {
      return true;
    }
    final normalized = error.toString().toLowerCase();
    return normalized.contains('xmlhttprequest error') ||
        normalized.contains('failed to fetch') ||
        normalized.contains('networkerror') ||
        normalized.contains('load failed') ||
        normalized.contains('err_connection') ||
        normalized.contains('err_name_not_resolved') ||
        normalized.contains('err_internet_disconnected') ||
        normalized.contains('no reachable trusted endpoint');
  }

  static String _errorSignature(
    Object error,
    StackTrace? stackTrace,
    String? message,
  ) {
    final stackHead =
        stackTrace
            ?.toString()
            .split('\n')
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty)
            .take(3)
            .join('\n') ??
        '';
    return '${message ?? ''}|${error.runtimeType}|$error|$stackHead';
  }

  static void onFlutterError(Object error, [StackTrace? stackTrace]) {
    if (shouldIgnoreError(error)) {
      Logs().w('Ignored transient network error', error);
      return;
    }
    Logs().e('Flutter error', error, stackTrace);
    if (AppSettings.autoSendErrorReports.value != true) {
      debugPrint('Exception caught but auto send crash reports is disabled.');
      return;
    }
    final hash = _errorSignature(
      error,
      stackTrace,
      'Flutter error',
    ).hashCode.toString();
    if (AppSettings.knownErrorHashes.value.contains(hash)) return;
    AppSettings.knownErrorHashes.setItem([
      ...AppSettings.knownErrorHashes.value,
      hash,
    ]);
    const ErrorReporter(
      null,
      'Flutter error',
    ).onErrorCallback(error, stackTrace);
  }

  Future<void> onErrorCallback(Object error, [StackTrace? stackTrace]) async {
    if (shouldIgnoreError(error)) {
      return;
    }
    Logs().e(message ?? 'Error caught', error, stackTrace);
    final signature = _errorSignature(error, stackTrace, message);
    final now = DateTime.now();
    final lastShown = _recentSignatures[signature];
    if (lastShown != null && now.difference(lastShown) < _duplicateCooldown) {
      return;
    }
    if (_isDialogScheduledOrOpen) {
      return;
    }
    _recentSignatures[signature] = now;
    _isDialogScheduledOrOpen = true;
    _scheduleDialog(error, stackTrace);
  }

  void _scheduleDialog(Object error, StackTrace? stackTrace) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onErrorCallback(error, stackTrace),
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _onErrorCallback(Object error, [StackTrace? stackTrace]) async {
    final context =
        this.context ??
        FluffyChatApp.router.routerDelegate.navigatorKey.currentContext;
    final text = '$error\n${stackTrace ?? ''}';

    if (context == null || !context.mounted) {
      _isDialogScheduledOrOpen = false;
      debugPrint(
        'Exception caught but we have no mounted BuildContext to display a dialog to the user!\n$text',
      );
      return;
    }
    try {
      await showAdaptiveDialog<void>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: Text(L10n.of(context).reportErrorDescription),
          content: SizedBox(
            height: 256,
            width: 256,
            child: SingleChildScrollView(
              child: Text(
                text,
                style: const TextStyle(fontSize: 14, fontFamily: 'RobotoMono'),
              ),
            ),
          ),
          actions: [
            AdaptiveDialogAction(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(L10n.of(context).close),
            ),
            AdaptiveDialogAction(
              onPressed: () => copyTextToClipboard(text),
              child: Text(L10n.of(context).copy),
            ),
            AdaptiveDialogAction(
              onPressed: () async {
                final existingIssueUrl = stackTrace == null
                    ? null
                    : await _searchIssue(
                        (error.toString() + stackTrace.toString()).hashCode
                            .toString(),
                      );
                if (existingIssueUrl != null) {
                  launchUrl(existingIssueUrl);
                  return;
                }
                launchUrl(
                  AppConfig.newIssueUrl.resolveUri(
                    Uri(
                      queryParameters: {
                        'template': 'bug_report.yml',
                        'title':
                            '[Error ${stackTrace.hashCode}] ${message ?? error}',
                        'bug-description': error.toString(),
                        'stacktrace': stackTrace?.toString(),
                        'app-version': await PlatformInfos.getVersion(),
                        'platform-info': kIsWeb
                            ? html.window.navigator.userAgent
                            : switch (defaultTargetPlatform) {
                                TargetPlatform.android => 'Android',
                                TargetPlatform.fuchsia => 'Other',
                                TargetPlatform.iOS => 'iOS',
                                TargetPlatform.linux => 'Linux',
                                TargetPlatform.macOS => 'macOS (Self-compiled)',
                                TargetPlatform.windows =>
                                  'Windows (Self-compiled)',
                              },
                      },
                    ),
                  ),
                  mode: LaunchMode.externalApplication,
                );
              },
              child: Text(L10n.of(context).report),
            ),
          ],
        ),
      );
    } finally {
      _isDialogScheduledOrOpen = false;
    }
  }

  Future<Uri?> _searchIssue(String hash) async {
    final result = await http.get(
      Uri(
        scheme: 'https',
        host: 'api.github.com',
        path: '/search/issues',
        query: 'q=repo:pnutowo/fluffychat+is:issue+$hash',
      ),
    );
    try {
      final jsonResult =
          jsonDecode(utf8.decode(result.bodyBytes)) as Map<String, Object?>;
      final uriString = jsonResult
          .tryGetList<Map<String, Object?>>('items')
          ?.firstOrNull
          ?.tryGet<String>('html_url');
      if (uriString == null) return null;
      return Uri.tryParse(uriString);
    } catch (e, s) {
      Logs().w('Unable to search for existing issues on GitHub', e, s);
      return null;
    }
  }
}
