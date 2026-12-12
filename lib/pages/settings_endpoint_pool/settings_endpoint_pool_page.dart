// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

enum _EndpointAction { tlsTrust, moveUp, moveDown, remove }

class SettingsEndpointPoolPage extends StatefulWidget {
  const SettingsEndpointPoolPage({super.key});

  @override
  State<SettingsEndpointPoolPage> createState() =>
      _SettingsEndpointPoolPageState();
}

class _SettingsEndpointPoolPageState extends State<SettingsEndpointPoolPage> {
  HomeserverEndpointPool? endpointPool;
  final endpointProbes = <String, HomeserverEndpointProbe>{};
  bool loadingEndpointPool = true;
  bool testingEndpoints = false;
  String? switchingEndpoint;

  Client get client => Matrix.of(context).client;

  @override
  void initState() {
    super.initState();
    _loadEndpointPool();
  }

  Future<void> _loadEndpointPool() async {
    final pool = HomeserverEndpointPoolStore.read(
      AppSettings.store,
      client.clientName,
      fallbackEndpoint: client.homeserver,
    );
    if (!mounted) return;
    setState(() {
      endpointPool = pool;
      loadingEndpointPool = false;
    });
  }

  Future<void> _saveEndpointPool(HomeserverEndpointPool pool) async {
    await HomeserverEndpointPoolStore.write(
      AppSettings.store,
      client.clientName,
      pool,
    );
    if (!mounted) return;
    setState(() => endpointPool = pool);
  }

  HomeserverEndpointProbe? endpointProbe(Uri endpoint) =>
      endpointProbes[endpoint.toString()];

  String endpointLabel(Uri endpoint) =>
      endpoint.toString().replaceFirst(RegExp(r'/$'), '');

  Future<void> addEndpoint() async {
    final l10n = L10n.of(context);
    final input = await showTextInputDialog(
      context: context,
      useRootNavigator: false,
      title: l10n.homeserverEndpointAdd,
      message: l10n.homeserverEndpointTrustWarning,
      labelText: l10n.homeserverEndpointUrl,
      hintText: l10n.homeserverEndpointUrlHint,
      keyboardType: TextInputType.url,
      autocorrect: false,
      maxLines: 1,
      validator: (value) => HomeserverEndpointPool.parseEndpoint(value) == null
          ? l10n.homeserverEndpointInvalid
          : null,
    );
    if (input == null) return;
    final endpoint = HomeserverEndpointPool.parseEndpoint(input);
    if (endpoint == null) return;
    final pool = endpointPool;
    if (pool == null || pool.contains(endpoint)) return;
    await _saveEndpointPool(pool.withEndpointAdded(endpoint));
    await testEndpoint(endpoint);
  }

  Future<void> removeEndpoint(Uri endpoint) async {
    final currentEndpoint = HomeserverEndpointPool.normalizeEndpoint(
      client.homeserver ?? endpoint,
    );
    if (currentEndpoint?.toString() == endpoint.toString()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L10n.of(context).homeserverEndpointCannotRemoveCurrent),
        ),
      );
      return;
    }
    final pool = endpointPool;
    if (pool == null) return;
    endpointProbes.remove(endpoint.toString());
    await _saveEndpointPool(pool.withEndpointRemoved(endpoint));
  }

  Future<void> moveEndpoint(Uri endpoint, int offset) async {
    final pool = endpointPool;
    if (pool == null) return;
    final oldIndex = pool.endpoints.indexWhere(
      (item) => item.toString() == endpoint.toString(),
    );
    final newIndex = oldIndex + offset;
    if (oldIndex < 0 || newIndex < 0 || newIndex >= pool.endpoints.length) {
      return;
    }
    await _saveEndpointPool(pool.withEndpointMoved(oldIndex, newIndex));
  }

  Future<void> setAutoFailover(bool value) async {
    final pool = endpointPool;
    if (pool == null) return;
    await _saveEndpointPool(pool.withAutoFailover(value));
  }

  Future<void> testEndpoint(Uri endpoint) async {
    final probe = await HomeserverEndpointPoolStore.probe(
      endpoint,
      client.httpClient,
    );
    if (!mounted) return;
    setState(() => endpointProbes[endpoint.toString()] = probe);
  }

  Future<void> testAllEndpoints() async {
    final pool = endpointPool;
    if (pool == null || testingEndpoints) return;
    setState(() => testingEndpoints = true);
    try {
      for (var index = 0; index < pool.endpoints.length; index += 3) {
        await Future.wait(pool.endpoints.skip(index).take(3).map(testEndpoint));
      }
    } finally {
      if (mounted) setState(() => testingEndpoints = false);
    }
  }

  Future<void> switchEndpoint(Uri endpoint) async {
    if (switchingEndpoint != null) return;
    final l10n = L10n.of(context);
    final confirmation = await showOkCancelAlertDialog(
      context: context,
      useRootNavigator: false,
      title: l10n.homeserverEndpointSwitch,
      message: l10n.homeserverEndpointSwitchConfirmation,
      okLabel: l10n.ok,
    );
    if (confirmation != OkCancelResult.ok) return;
    if (!mounted || switchingEndpoint != null) return;
    setState(() => switchingEndpoint = endpoint.toString());
    HomeserverEndpointSwitchResult result;
    try {
      result = await HomeserverEndpointPoolStore.switchTo(
        client: client,
        store: AppSettings.store,
        endpoint: endpoint,
      );
    } on Object catch (e, s) {
      Logs().w('Unable to switch Matrix endpoint from settings', e, s);
      result = HomeserverEndpointSwitchResult.failed;
    }
    if (!mounted) return;
    setState(() {
      switchingEndpoint = null;
      if (result == HomeserverEndpointSwitchResult.wrongAccount) {
        endpointProbes[endpoint.toString()] = HomeserverEndpointProbe(
          endpoint: endpoint,
          state: HomeserverEndpointState.wrongAccount,
        );
      }
    });
    await _loadEndpointPool();
    if (!mounted) return;
    final message = switch (result) {
      HomeserverEndpointSwitchResult.switched ||
      HomeserverEndpointSwitchResult.alreadyActive =>
        l10n.homeserverEndpointSwitched,
      HomeserverEndpointSwitchResult.wrongAccount =>
        l10n.homeserverEndpointWrongAccount,
      HomeserverEndpointSwitchResult.invalidEndpoint =>
        l10n.homeserverEndpointInvalid,
      HomeserverEndpointSwitchResult.dnsFailure =>
        l10n.endpointSwitchDnsFailure,
      HomeserverEndpointSwitchResult.timedOut => l10n.endpointSwitchTimeout,
      HomeserverEndpointSwitchResult.tlsFailure =>
        l10n.endpointSwitchTlsFailure,
      HomeserverEndpointSwitchResult.credentialsExpired =>
        l10n.endpointSwitchCredentialsExpired,
      HomeserverEndpointSwitchResult.serverRejected =>
        l10n.endpointSwitchServerRejected,
      HomeserverEndpointSwitchResult.invalidResponse =>
        l10n.endpointSwitchInvalidResponse,
      HomeserverEndpointSwitchResult.sessionChanged =>
        l10n.endpointSwitchSessionChanged,
      HomeserverEndpointSwitchResult.storageFailure =>
        l10n.endpointSwitchStorageFailure,
      HomeserverEndpointSwitchResult.unavailable ||
      HomeserverEndpointSwitchResult.failed =>
        l10n.homeserverEndpointSwitchFailed,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action:
            result == HomeserverEndpointSwitchResult.tlsFailure &&
                !kIsWeb &&
                endpoint.scheme == 'https'
            ? SnackBarAction(
                label: l10n.homeserverEndpointTlsSettings,
                onPressed: () => configureEndpointTls(endpoint),
              )
            : null,
      ),
    );
  }

  Future<void> configureEndpointTls(Uri endpoint) async {
    final pool = endpointPool;
    if (pool == null || kIsWeb || endpoint.scheme != 'https') return;
    final currentRule = pool.tlsRuleFor(endpoint);
    final selectedRule = await showModalBottomSheet<HomeserverEndpointTlsRule>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _EndpointTlsTrustSheet(
        endpoint: endpoint,
        currentRule: currentRule,
      ),
    );
    if (selectedRule == null || !mounted) return;
    final latestPool = endpointPool;
    if (latestPool == null) return;
    await _saveEndpointPool(latestPool.withTlsRule(endpoint, selectedRule));
    await testEndpoint(endpoint);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    final pool = endpointPool;
    final currentEndpoint = client.homeserver == null
        ? null
        : HomeserverEndpointPool.normalizeEndpoint(client.homeserver!);

    final grok = GrokStyle.isActive;
    return GrokPage(
      title: l10n.homeserverEndpointPool,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              if (grok)
                GrokSection(
                  title: l10n.homeserverEndpointPool,
                  subtitle: l10n.homeserverEndpointPoolDescription,
                )
              else
                ListTile(
                  leading: const Icon(Icons.route_outlined),
                  title: Text(
                    l10n.homeserverEndpointPool,
                    style: TextStyle(
                      color: theme.colorScheme.secondary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(l10n.homeserverEndpointPoolDescription),
                ),
              if (loadingEndpointPool)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              else if (pool != null) ...[
                SwitchListTile.adaptive(
                  title: Text(l10n.homeserverEndpointAutoFailover),
                  subtitle: Text(
                    l10n.homeserverEndpointAutoFailoverDescription,
                  ),
                  value: pool.autoFailover,
                  onChanged: switchingEndpoint == null ? setAutoFailover : null,
                ),
                Padding(
                  padding: grok
                      ? const EdgeInsets.fromLTRB(16, 12, 16, 14)
                      : const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              testingEndpoints || switchingEndpoint != null
                              ? null
                              : testAllEndpoints,
                          icon: testingEndpoints
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.network_ping_outlined),
                          label: Text(l10n.homeserverEndpointTestAll),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: switchingEndpoint == null
                              ? addEndpoint
                              : null,
                          icon: const Icon(Icons.add_link_outlined),
                          label: Text(l10n.homeserverEndpointAdd),
                        ),
                      ),
                    ],
                  ),
                ),
                if (grok)
                  Divider(color: theme.dividerColor)
                else
                  const SizedBox(height: 8),
                ...pool.endpoints.indexed.map(
                  (entry) => _buildEndpointTile(
                    endpoint: entry.$2,
                    index: entry.$1,
                    endpointCount: pool.endpoints.length,
                    isCurrent:
                        currentEndpoint?.toString() == entry.$2.toString(),
                  ),
                ),
                if (!grok) const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEndpointTile({
    required Uri endpoint,
    required int index,
    required int endpointCount,
    required bool isCurrent,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final probe = endpointProbe(endpoint);
    final tlsRule =
        endpointPool?.tlsRuleFor(endpoint) ?? HomeserverEndpointTlsRule.strict;
    final isTlsFailure =
        probe?.failure == HomeserverEndpointSwitchResult.tlsFailure;
    final canConfigureTls = !kIsWeb && endpoint.scheme == 'https';
    final probeLabel = switch (probe?.state) {
      HomeserverEndpointState.reachable => l10n.homeserverEndpointReachable,
      HomeserverEndpointState.unavailable => isTlsFailure
          ? l10n.homeserverEndpointTlsMismatch
          : l10n.homeserverEndpointUnavailable,
      HomeserverEndpointState.wrongAccount =>
        l10n.homeserverEndpointWrongAccount,
      null => null,
    };
    final probeIcon = switch (probe?.state) {
      HomeserverEndpointState.reachable => Icon(
        Icons.check_circle_outline,
        color: theme.colorScheme.primary,
      ),
      HomeserverEndpointState.unavailable ||
      HomeserverEndpointState.wrongAccount => Icon(
        isTlsFailure ? Icons.gpp_maybe_outlined : Icons.error_outline,
        color: theme.colorScheme.error,
      ),
      null => const Icon(Icons.link_outlined),
    };
    final tlsLabel = switch (tlsRule.mode) {
      HomeserverEndpointTlsMode.strict => null,
      HomeserverEndpointTlsMode.pinSha256 => l10n.homeserverEndpointTlsPinned,
      HomeserverEndpointTlsMode.insecure => l10n.homeserverEndpointTlsInsecure,
    };
    final latency = probe?.latency;
    final subtitle = [
      if (isCurrent) l10n.homeserverEndpointCurrent,
      if (tlsLabel != null) tlsLabel,
      if (probeLabel != null)
        latency == null
            ? probeLabel
            : '$probeLabel · ${latency.inMilliseconds} ms',
    ].join(' · ');

    return ListTile(
      leading: probeIcon,
      title: Text(endpointLabel(endpoint)),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isTlsFailure && canConfigureTls)
            IconButton(
              tooltip: l10n.homeserverEndpointTlsSettings,
              onPressed: switchingEndpoint == null
                  ? () => configureEndpointTls(endpoint)
                  : null,
              icon: Icon(
                Icons.gpp_maybe_outlined,
                color: theme.colorScheme.error,
              ),
            ),
          IconButton(
            tooltip: l10n.homeserverEndpointTest,
            onPressed: switchingEndpoint == null
                ? () => testEndpoint(endpoint)
                : null,
            icon: const Icon(Icons.refresh_outlined),
          ),
          if (!isCurrent)
            IconButton(
              tooltip: l10n.homeserverEndpointSwitch,
              onPressed: switchingEndpoint != null
                  ? null
                  : () => switchEndpoint(endpoint),
              icon: switchingEndpoint == endpoint.toString()
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Icon(Icons.swap_horiz_outlined),
            ),
          PopupMenuButton<_EndpointAction>(
            tooltip: l10n.more,
            enabled: switchingEndpoint == null,
            onSelected: (action) async {
              switch (action) {
                case _EndpointAction.tlsTrust:
                  await configureEndpointTls(endpoint);
                case _EndpointAction.moveUp:
                  await moveEndpoint(endpoint, -1);
                case _EndpointAction.moveDown:
                  await moveEndpoint(endpoint, 1);
                case _EndpointAction.remove:
                  await removeEndpoint(endpoint);
              }
            },
            itemBuilder: (context) => [
              if (canConfigureTls)
                PopupMenuItem(
                  value: _EndpointAction.tlsTrust,
                  child: Row(
                    children: [
                      Icon(
                        tlsRule.mode == HomeserverEndpointTlsMode.insecure
                            ? Icons.gpp_maybe_outlined
                            : Icons.verified_user_outlined,
                      ),
                      const SizedBox(width: 12),
                      Text(l10n.homeserverEndpointTlsSettings),
                    ],
                  ),
                ),
              if (index > 0)
                PopupMenuItem(
                  value: _EndpointAction.moveUp,
                  child: Row(
                    children: [
                      const Icon(Icons.arrow_upward_outlined),
                      const SizedBox(width: 12),
                      Text(l10n.homeserverEndpointMoveUp),
                    ],
                  ),
                ),
              if (index < endpointCount - 1)
                PopupMenuItem(
                  value: _EndpointAction.moveDown,
                  child: Row(
                    children: [
                      const Icon(Icons.arrow_downward_outlined),
                      const SizedBox(width: 12),
                      Text(l10n.homeserverEndpointMoveDown),
                    ],
                  ),
                ),
              if (!isCurrent)
                PopupMenuItem(
                  value: _EndpointAction.remove,
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_outline,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 12),
                      Text(l10n.delete),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EndpointTlsTrustSheet extends StatefulWidget {
  final Uri endpoint;
  final HomeserverEndpointTlsRule currentRule;

  const _EndpointTlsTrustSheet({
    required this.endpoint,
    required this.currentRule,
  });

  @override
  State<_EndpointTlsTrustSheet> createState() => _EndpointTlsTrustSheetState();
}

class _EndpointTlsTrustSheetState extends State<_EndpointTlsTrustSheet> {
  bool _loading = true;
  HomeserverEndpointCertificateInfo? _cert;
  String? _error;

  @override
  void initState() {
    super.initState();
    _inspect();
  }

  Future<void> _inspect() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await CustomHttpClient.inspectEndpointCertificate(
        widget.endpoint,
      );
      if (!mounted) return;
      setState(() {
        _cert = info;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }

  String _formatSha256Lines(String sha256) {
    final parts = sha256.split(':');
    if (parts.length == 32) {
      return '${parts.take(16).join(':')}\n${parts.skip(16).join(':')}';
    }
    return sha256;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cert = _cert;
    final rule = widget.currentRule;
    final currentStatusLabel = switch (rule.mode) {
      HomeserverEndpointTlsMode.strict => l10n.homeserverEndpointTlsStrict,
      HomeserverEndpointTlsMode.pinSha256 => l10n.homeserverEndpointTlsPinned,
      HomeserverEndpointTlsMode.insecure => l10n.homeserverEndpointTlsInsecure,
    };

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.homeserverEndpointTlsSettings,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.endpoint.host}:${widget.endpoint.hasPort ? widget.endpoint.port : 443} · $currentStatusLabel',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: _loading
                  ? Row(
                      children: [
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.homeserverEndpointTlsInspecting,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    )
                  : cert == null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.homeserverEndpointTlsInspectFailed,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _error!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (cert.isSystemTrusted) ...[
                          Row(
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.homeserverEndpointTlsTrustedBySystem,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          'Subject: ${cert.subject}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Issuer: ${cert.issuer}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Valid: ${_formatDate(cert.startValidity)} ~ ${_formatDate(cert.endValidity)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'SHA-256',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          _formatSha256Lines(cert.sha256),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'RobotoMono',
                            fontSize: 11,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
            ),
            if (cert != null && !cert.isSystemTrusted) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(
                  HomeserverEndpointTlsRule.pinSha256(
                    cert.sha256,
                    subject: cert.subject,
                    issuer: cert.issuer,
                    expiresAt: cert.endValidity,
                  ),
                ),
                icon: const Icon(Icons.push_pin_outlined, size: 18),
                label: Text(l10n.homeserverEndpointTlsPinAction),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.homeserverEndpointTlsPinDescription,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.45)),
              ),
              onPressed: () => Navigator.of(context).pop(
                HomeserverEndpointTlsRule.insecure,
              ),
              icon: const Icon(Icons.gpp_maybe_outlined, size: 18),
              label: Text(l10n.homeserverEndpointTlsInsecureAction),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.homeserverEndpointTlsInsecureWarning,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (!rule.isStrict) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => Navigator.of(context).pop(
                  HomeserverEndpointTlsRule.strict,
                ),
                icon: const Icon(Icons.lock_outline, size: 18),
                label: Text(l10n.homeserverEndpointTlsRestoreStrict),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
