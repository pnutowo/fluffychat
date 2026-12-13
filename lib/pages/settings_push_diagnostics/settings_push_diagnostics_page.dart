// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/notifications/background_push.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:unifiedpush/unifiedpush.dart';
import 'package:unifiedpush_ui/unifiedpush_ui.dart';

enum _CheckStatus { pending, running, passed, warning, failed }

enum _CheckAction {
  requestPermission,
  chooseDistributor,
  reregisterPush,
  syncPusher,
  copyEndpoint,
}

class _DiagnosticItem {
  final String id;
  final String title;
  final _CheckStatus status;
  final String? detail;
  final String? badge;
  final _CheckAction? action;
  final String? actionLabel;

  const _DiagnosticItem({
    required this.id,
    required this.title,
    this.status = _CheckStatus.pending,
    this.detail,
    this.badge,
    this.action,
    this.actionLabel,
  });

  _DiagnosticItem copyWith({
    _CheckStatus? status,
    String? detail,
    String? badge,
    _CheckAction? action,
    String? actionLabel,
    bool clearAction = false,
    bool clearBadge = false,
  }) {
    return _DiagnosticItem(
      id: id,
      title: title,
      status: status ?? this.status,
      detail: detail ?? this.detail,
      badge: clearBadge ? null : (badge ?? this.badge),
      action: clearAction ? null : (action ?? this.action),
      actionLabel: clearAction ? null : (actionLabel ?? this.actionLabel),
    );
  }
}

class SettingsPushDiagnosticsPage extends StatefulWidget {
  const SettingsPushDiagnosticsPage({super.key});

  @override
  State<SettingsPushDiagnosticsPage> createState() =>
      _SettingsPushDiagnosticsPageState();
}

class _SettingsPushDiagnosticsPageState
    extends State<SettingsPushDiagnosticsPage> {
  static const _idPermission = 'permission';
  static const _idDistributor = 'distributor';
  static const _idEndpoint = 'endpoint';
  static const _idGateway = 'gateway';
  static const _idPusher = 'pusher';
  static const _idLoopback = 'loopback';

  List<_DiagnosticItem> _items = const [];
  bool _running = false;
  bool _busyAction = false;
  int _runGeneration = 0;

  List<String> _installedDistributors = const [];
  String? _selectedDistributor;
  String _currentEndpoint = '';
  String _resolvedGatewayUrl = BackgroundPush.defaultUnifiedPushGatewayUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runDiagnostics();
    });
  }

  List<_DiagnosticItem> _initialItems(L10n l10n) => [
    _DiagnosticItem(
      id: _idPermission,
      title: l10n.unifiedPushCheckPermissionTitle,
    ),
    _DiagnosticItem(
      id: _idDistributor,
      title: l10n.unifiedPushCheckDistributorTitle,
    ),
    _DiagnosticItem(
      id: _idEndpoint,
      title: l10n.unifiedPushCheckEndpointTitle,
    ),
    _DiagnosticItem(
      id: _idGateway,
      title: l10n.unifiedPushCheckGatewayTitle,
    ),
    _DiagnosticItem(
      id: _idPusher,
      title: l10n.unifiedPushCheckPusherTitle,
    ),
    _DiagnosticItem(
      id: _idLoopback,
      title: l10n.unifiedPushCheckLoopbackTitle,
    ),
  ];

  void _updateItem(
    int generation,
    String id,
    _DiagnosticItem Function(_DiagnosticItem current) transform,
  ) {
    if (!mounted || generation != _runGeneration) return;
    setState(() {
      _items = _items
          .map((item) => item.id == id ? transform(item) : item)
          .toList(growable: false);
    });
  }

  Future<void> _runDiagnostics() async {
    final l10n = L10n.of(context);
    final matrix = Matrix.of(context);
    final client = matrix.client;
    final pushService = matrix.backgroundPush;
    final generation = ++_runGeneration;

    setState(() {
      _running = true;
      _items = _initialItems(l10n);
    });

    try {
      // 1. System notification permission
      _updateItem(
        generation,
        _idPermission,
        (it) => it.copyWith(status: _CheckStatus.running),
      );
      var permissionGranted = true;
      if (PlatformInfos.isAndroid) {
        final enabled = await pushService?.areAndroidNotificationsEnabled();
        permissionGranted = enabled ?? true;
      }
      _updateItem(
        generation,
        _idPermission,
        (it) => it.copyWith(
          status: permissionGranted
              ? _CheckStatus.passed
              : _CheckStatus.failed,
          detail: permissionGranted
              ? l10n.unifiedPushCheckPermissionGranted
              : l10n.unifiedPushCheckPermissionDenied,
          action: permissionGranted ? null : _CheckAction.requestPermission,
          actionLabel: permissionGranted
              ? null
              : l10n.unifiedPushCheckPermissionRequest,
          clearAction: permissionGranted,
        ),
      );

      // 2. UnifiedPush distributor
      _updateItem(
        generation,
        _idDistributor,
        (it) => it.copyWith(status: _CheckStatus.running),
      );
      var distributors = const <String>[];
      String? selected;
      if (PlatformInfos.isAndroid) {
        try {
          distributors = await UnifiedPush.getDistributors();
          selected = await UnifiedPush.getDistributor();
        } catch (e) {
          Logs().w('[PushDiagnostics] Failed querying distributors', e);
        }
      }
      if (!mounted || generation != _runGeneration) return;
      _installedDistributors = distributors;
      _selectedDistributor = selected;
      if (distributors.isEmpty) {
        _updateItem(
          generation,
          _idDistributor,
          (it) => it.copyWith(
            status: _CheckStatus.failed,
            detail: l10n.unifiedPushCheckDistributorNoneInstalled,
          ),
        );
      } else if (selected == null || selected.trim().isEmpty) {
        _updateItem(
          generation,
          _idDistributor,
          (it) => it.copyWith(
            status: _CheckStatus.failed,
            detail: l10n.unifiedPushCheckDistributorNotSelected(
              distributors.length,
            ),
            action: _CheckAction.chooseDistributor,
            actionLabel: l10n.unifiedPushTroubleshootChooseDistributor,
          ),
        );
      } else {
        _updateItem(
          generation,
          _idDistributor,
          (it) => it.copyWith(
            status: _CheckStatus.passed,
            detail: l10n.unifiedPushCheckDistributorActive(
              selected!,
              distributors.length,
            ),
            action: distributors.length >= 2
                ? _CheckAction.chooseDistributor
                : null,
            actionLabel: distributors.length >= 2
                ? l10n.unifiedPushTroubleshootChooseDistributor
                : null,
            clearAction: distributors.length < 2,
          ),
        );
      }

      // 3. Registered endpoint
      _updateItem(
        generation,
        _idEndpoint,
        (it) => it.copyWith(status: _CheckStatus.running),
      );
      final endpoint = AppSettings.unifiedPushEndpoint.value.trim();
      _currentEndpoint = endpoint;
      final parsedEndpoint = Uri.tryParse(endpoint);
      final hasValidEndpoint =
          parsedEndpoint != null &&
          (parsedEndpoint.scheme == 'http' ||
              parsedEndpoint.scheme == 'https') &&
          parsedEndpoint.host.isNotEmpty;

      if (!hasValidEndpoint) {
        _updateItem(
          generation,
          _idEndpoint,
          (it) => it.copyWith(
            status: _CheckStatus.failed,
            detail: l10n.unifiedPushCheckEndpointMissing,
            action: distributors.isNotEmpty
                ? _CheckAction.reregisterPush
                : null,
            actionLabel: distributors.isNotEmpty
                ? l10n.unifiedPushTroubleshootReregister
                : null,
          ),
        );
        for (final skipId in [_idGateway, _idPusher, _idLoopback]) {
          _updateItem(
            generation,
            skipId,
            (it) => it.copyWith(
              status: _CheckStatus.warning,
              detail: l10n.unifiedPushCheckSkipped,
            ),
          );
        }
        return;
      }

      _updateItem(
        generation,
        _idEndpoint,
        (it) => it.copyWith(
          status: _CheckStatus.passed,
          detail: endpoint,
          action: _CheckAction.copyEndpoint,
          actionLabel: l10n.copy,
        ),
      );

      // 4. Matrix push gateway reachability
      _updateItem(
        generation,
        _idGateway,
        (it) => it.copyWith(status: _CheckStatus.running),
      );
      final gatewayProbe = await BackgroundPush.probeMatrixGateway(endpoint);
      if (!mounted || generation != _runGeneration) return;
      _resolvedGatewayUrl = gatewayProbe.gatewayUrl;
      if (gatewayProbe.reachable) {
        _updateItem(
          generation,
          _idGateway,
          (it) => it.copyWith(
            status: _CheckStatus.passed,
            badge: '${gatewayProbe.latencyMs} ms',
            detail: gatewayProbe.isSelfHosted
                ? l10n.unifiedPushCheckGatewaySelfHosted(
                    gatewayProbe.gatewayUrl,
                  )
                : l10n.unifiedPushCheckGatewayOfficial(gatewayProbe.gatewayUrl),
          ),
        );
      } else {
        _updateItem(
          generation,
          _idGateway,
          (it) => it.copyWith(
            status: _CheckStatus.warning,
            detail: l10n.unifiedPushCheckGatewayUnreachable(
              gatewayProbe.gatewayUrl,
              gatewayProbe.error ?? 'Unknown error',
            ),
          ),
        );
      }

      // 5. Matrix homeserver pusher sync + global mute check
      _updateItem(
        generation,
        _idPusher,
        (it) => it.copyWith(status: _CheckStatus.running),
      );
      try {
        final pushers = await client.getPushers() ?? const <Pusher>[];
        if (!mounted || generation != _runGeneration) return;
        final expectedAppId = BackgroundPush.expectedDeviceAppId(
          client.deviceID,
        );
        Pusher? devicePusher;
        Pusher? exactPusher;
        for (final pusher in pushers) {
          if (pusher.kind == 'http' && pusher.appId == expectedAppId) {
            devicePusher ??= pusher;
            if (pusher.pushkey == endpoint) {
              exactPusher = pusher;
              break;
            }
          }
        }
        exactPusher ??= pushers.where((p) => p.pushkey == endpoint).firstOrNull;

        if (exactPusher != null) {
          final isMuted = client.allPushNotificationsMuted;
          _updateItem(
            generation,
            _idPusher,
            (it) => it.copyWith(
              status: isMuted ? _CheckStatus.warning : _CheckStatus.passed,
              detail: isMuted
                  ? l10n.unifiedPushCheckPusherMuted
                  : l10n.unifiedPushCheckPusherSynced(
                      exactPusher!.data.url?.toString() ?? _resolvedGatewayUrl,
                    ),
              clearAction: true,
            ),
          );
        } else if (devicePusher != null) {
          _updateItem(
            generation,
            _idPusher,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckPusherMismatch,
              action: _CheckAction.syncPusher,
              actionLabel: l10n.unifiedPushCheckPusherSyncNow,
            ),
          );
        } else {
          _updateItem(
            generation,
            _idPusher,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckPusherMissing,
              action: _CheckAction.syncPusher,
              actionLabel: l10n.unifiedPushCheckPusherSyncNow,
            ),
          );
        }
      } catch (e) {
        _updateItem(
          generation,
          _idPusher,
          (it) => it.copyWith(
            status: _CheckStatus.failed,
            detail: e.toString(),
            action: _CheckAction.syncPusher,
            actionLabel: l10n.unifiedPushCheckPusherSyncNow,
          ),
        );
      }

      // 6. End-to-end UnifiedPush loopback test
      _updateItem(
        generation,
        _idLoopback,
        (it) => it.copyWith(
          status: _CheckStatus.running,
          detail: l10n.unifiedPushCheckLoopbackSending,
          clearAction: true,
          clearBadge: true,
        ),
      );
      if (pushService == null) {
        _updateItem(
          generation,
          _idLoopback,
          (it) => it.copyWith(
            status: _CheckStatus.failed,
            detail: l10n.unifiedPushCheckSkipped,
          ),
        );
        return;
      }

      final loopback = await pushService.runUnifiedPushLoopbackTest(
        endpoint: endpoint,
        onServerAccepted: (statusCode) {
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.running,
              detail: l10n.unifiedPushCheckLoopbackWaiting(statusCode),
            ),
          );
        },
      );
      if (!mounted || generation != _runGeneration) return;

      switch (loopback.status) {
        case UnifiedPushLoopbackStatus.delivered:
          final ms = loopback.roundTripMs ?? 0;
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.passed,
              badge: '$ms ms',
              detail: l10n.unifiedPushCheckLoopbackDelivered(ms),
              clearAction: true,
            ),
          );
          try {
            await pushService.showDiagnosticTestNotification(
              title: l10n.unifiedPushTestNotificationTitle,
              body: l10n.unifiedPushTestNotificationBody(ms),
              channelName: l10n.incomingMessages,
            );
          } catch (e) {
            Logs().w('[PushDiagnostics] Failed showing test notification', e);
          }
        case UnifiedPushLoopbackStatus.httpError:
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckLoopbackHttpError(
                loopback.httpStatusCode ?? 0,
              ),
              action: _CheckAction.reregisterPush,
              actionLabel: l10n.unifiedPushTroubleshootReregister,
            ),
          );
        case UnifiedPushLoopbackStatus.receiveTimeout:
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckLoopbackTimeout(
                loopback.httpStatusCode ?? 200,
              ),
              action: _CheckAction.reregisterPush,
              actionLabel: l10n.unifiedPushTroubleshootReregister,
            ),
          );
        case UnifiedPushLoopbackStatus.invalidEndpoint:
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckEndpointMissing,
              action: _CheckAction.reregisterPush,
              actionLabel: l10n.unifiedPushTroubleshootReregister,
            ),
          );
        case UnifiedPushLoopbackStatus.networkError:
          _updateItem(
            generation,
            _idLoopback,
            (it) => it.copyWith(
              status: _CheckStatus.failed,
              detail: l10n.unifiedPushCheckLoopbackNetworkError(
                loopback.error ?? 'Unknown error',
              ),
            ),
          );
      }
    } finally {
      if (mounted && generation == _runGeneration) {
        setState(() => _running = false);
      }
    }
  }

  Future<void> _handleAction(_CheckAction action) async {
    if (_busyAction) return;
    switch (action) {
      case _CheckAction.copyEndpoint:
        if (_currentEndpoint.isEmpty) return;
        await copyTextToClipboard(_currentEndpoint);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(L10n.of(context).copiedToClipboard),
            ),
          );
      case _CheckAction.requestPermission:
        setState(() => _busyAction = true);
        try {
          await Matrix.of(
            context,
          ).backgroundPush?.requestAndroidNotificationsPermission();
        } finally {
          if (mounted) setState(() => _busyAction = false);
        }
        if (mounted) await _runDiagnostics();
      case _CheckAction.chooseDistributor:
        await _chooseDistributor();
      case _CheckAction.reregisterPush:
        await _reregisterPush();
      case _CheckAction.syncPusher:
        await _syncPusher();
    }
  }

  Future<void> _chooseDistributor() async {
    if (!PlatformInfos.isAndroid || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      final pushService = Matrix.of(context).backgroundPush;
      final endpointFuture = pushService?.onUnifiedPushEndpointUpdated.first
          .timeout(const Duration(seconds: 5))
          .catchError((_) => '');
      await UnifiedPushUi(
        context: context,
        instances: ['default'],
        unifiedPushFunctions: UPFunctions(),
        showNoDistribDialog: false,
        onNoDistribDialogDismissed: () {},
      ).registerAppWithDialog();
      await endpointFuture;
    } catch (e) {
      Logs().w('[PushDiagnostics] Choose distributor failed', e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
    if (mounted) await _runDiagnostics();
  }

  Future<void> _reregisterPush() async {
    if (!PlatformInfos.isAndroid || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      final pushService = Matrix.of(context).backgroundPush;
      final endpointFuture = pushService?.onUnifiedPushEndpointUpdated.first
          .timeout(const Duration(seconds: 5))
          .catchError((_) => '');
      final selected = await UnifiedPush.getDistributor();
      if (selected != null && selected.isNotEmpty) {
        await UnifiedPush.register(instance: 'default');
      } else if (mounted) {
        await UnifiedPushUi(
          context: context,
          instances: ['default'],
          unifiedPushFunctions: UPFunctions(),
          showNoDistribDialog: false,
          onNoDistribDialogDismissed: () {},
        ).registerAppWithDialog();
      }
      await endpointFuture;
    } catch (e) {
      Logs().w('[PushDiagnostics] Re-register failed', e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
    if (mounted) await _runDiagnostics();
  }

  Future<void> _syncPusher() async {
    if (_busyAction) return;
    final matrix = Matrix.of(context);
    final pushService = matrix.backgroundPush;
    if (pushService == null || _currentEndpoint.isEmpty) return;
    setState(() => _busyAction = true);
    try {
      await pushService.setupPusher(
        client: matrix.client,
        gatewayUrl: _resolvedGatewayUrl,
        token: _currentEndpoint,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
    if (mounted) await _runDiagnostics();
  }

  Future<void> _sendLocalTestNotification() async {
    final l10n = L10n.of(context);
    final pushService = Matrix.of(context).backgroundPush;
    if (pushService == null) return;
    await pushService.showDiagnosticTestNotification(
      title: l10n.unifiedPushLocalTestNotificationTitle,
      body: l10n.unifiedPushLocalTestNotificationBody,
      channelName: l10n.incomingMessages,
    );
  }

  String _maskEndpointForReport(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return raw;
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}/***';
  }

  Future<void> _copyReport() async {
    final buf = StringBuffer()..writeln('FluffyChat UnifiedPush Diagnostics');
    if (_selectedDistributor != null && _selectedDistributor!.isNotEmpty) {
      buf.writeln('Distributor: $_selectedDistributor');
    }
    if (_currentEndpoint.isNotEmpty) {
      buf.writeln('Endpoint: ${_maskEndpointForReport(_currentEndpoint)}');
    }
    for (final item in _items) {
      final tag = switch (item.status) {
        _CheckStatus.passed => 'PASS',
        _CheckStatus.warning => 'WARN',
        _CheckStatus.failed => 'FAIL',
        _CheckStatus.running => 'RUNNING',
        _CheckStatus.pending => 'PENDING',
      };
      final detail = item.id == _idEndpoint && _currentEndpoint.isNotEmpty
          ? _maskEndpointForReport(_currentEndpoint)
          : (item.detail ?? '');
      final suffix = item.badge != null ? ' (${item.badge})' : '';
      buf.writeln('[$tag] ${item.title}$suffix: $detail');
    }
    await copyTextToClipboard(buf.toString().trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(L10n.of(context).copiedToClipboard),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isGrok = GrokStyle.isActive;

    final hasFailures = _items.any((i) => i.status == _CheckStatus.failed);
    final hasWarnings = _items.any((i) => i.status == _CheckStatus.warning);
    final allDone =
        !_running &&
        _items.isNotEmpty &&
        _items.every(
          (i) =>
              i.status == _CheckStatus.passed ||
              i.status == _CheckStatus.warning ||
              i.status == _CheckStatus.failed,
        );

    final (
      Color heroColor,
      IconData heroIcon,
      String heroTitle,
      String heroSubtitle,
    ) = _running || !allDone
        ? (
            theme.colorScheme.primary,
            Icons.notifications_active_outlined,
            l10n.unifiedPushTroubleshootRunning,
            l10n.unifiedPushTroubleshootDescription,
          )
        : hasFailures
        ? (
            theme.colorScheme.error,
            Icons.error_outline_rounded,
            l10n.unifiedPushTroubleshootHasFailures,
            l10n.unifiedPushTroubleshootHasFailuresBody,
          )
        : hasWarnings
        ? (
            Colors.amber.shade700,
            Icons.warning_amber_rounded,
            l10n.unifiedPushTroubleshootHasWarnings,
            l10n.unifiedPushTroubleshootHasWarningsBody,
          )
        : (
            const Color(0xFF16A34A),
            Icons.check_circle_outline_rounded,
            l10n.unifiedPushTroubleshootAllPassed,
            l10n.unifiedPushTroubleshootAllPassedBody,
          );

    final heroCard = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: heroColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: _running
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation<Color>(heroColor),
                        ),
                      )
                    : Icon(heroIcon, color: heroColor, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heroTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      heroSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _running || _busyAction ? null : _runDiagnostics,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(l10n.unifiedPushTroubleshootRunAgain),
              ),
              if (PlatformInfos.isAndroid)
                OutlinedButton.icon(
                  onPressed: _running || _busyAction ? null : _reregisterPush,
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: Text(l10n.unifiedPushTroubleshootReregister),
                ),
              if (PlatformInfos.isAndroid && _installedDistributors.length >= 2)
                OutlinedButton.icon(
                  onPressed: _running || _busyAction
                      ? null
                      : _chooseDistributor,
                  icon: const Icon(Icons.hub_outlined, size: 18),
                  label: Text(l10n.unifiedPushTroubleshootChooseDistributor),
                ),
              if (PlatformInfos.isAndroid)
                TextButton.icon(
                  onPressed: _sendLocalTestNotification,
                  icon: const Icon(
                    Icons.notifications_none_rounded,
                    size: 18,
                  ),
                  label: Text(l10n.unifiedPushTroubleshootSendLocalTest),
                ),
            ],
          ),
        ],
      ),
    );

    final checklistRows = [
      for (final item in _items) _buildDiagnosticRow(context, item),
    ];

    return GrokPage(
      title: l10n.unifiedPushTroubleshootTitle,
      scrollBehindHeader: true,
      actions: [
        GrokHeaderAction(
          tooltip: l10n.unifiedPushTroubleshootCopyReport,
          onTap: _items.isEmpty ? null : _copyReport,
          icon: Icons.copy_outlined,
        ),
      ],
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        child: isGrok
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GrokCard(children: [heroCard]),
                  GrokSection(title: l10n.unifiedPushTroubleshootChecklist),
                  GrokCard(children: checklistRows),
                  const SizedBox(height: GrokStyle.listBottomInset),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heroCard,
                  Divider(color: theme.dividerColor),
                  GrokSection(title: l10n.unifiedPushTroubleshootChecklist),
                  ...checklistRows,
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }

  Widget _buildDiagnosticRow(BuildContext context, _DiagnosticItem item) {
    final theme = Theme.of(context);
    final leading = switch (item.status) {
      _CheckStatus.pending => Icon(
        Icons.radio_button_unchecked_rounded,
        size: 20,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
      ),
      _CheckStatus.running => const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
      ),
      _CheckStatus.passed => const Icon(
        Icons.check_circle_rounded,
        size: 20,
        color: Color(0xFF16A34A),
      ),
      _CheckStatus.warning => Icon(
        Icons.warning_rounded,
        size: 20,
        color: Colors.amber.shade700,
      ),
      _CheckStatus.failed => Icon(
        Icons.cancel_rounded,
        size: 20,
        color: theme.colorScheme.error,
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: leading),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (item.badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.badge!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
                if (item.detail != null && item.detail!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  SelectableText(
                    item.detail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFamily: item.id == _idEndpoint ? 'RobotoMono' : null,
                      height: 1.38,
                    ),
                  ),
                ],
                if (item.action != null && item.actionLabel != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                    ),
                    onPressed: _running || _busyAction
                        ? null
                        : () => _handleAction(item.action!),
                    child: Text(item.actionLabel!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
