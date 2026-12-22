// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later
// ignore_for_file: avoid-returning-widgets

import 'dart:async';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/cpa_management.dart';
import 'package:fluffychat/utils/custom_scroll_behaviour.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/feature_switches.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class CpaDashboardPage extends StatefulWidget {
  const CpaDashboardPage({super.key, this.inSettings = false});

  final bool inSettings;

  @override
  State<CpaDashboardPage> createState() => _CpaDashboardPageState();
}

class _CpaDashboardPageState extends State<CpaDashboardPage> {
  final _credentials = CpaManagementCredentials.instance;

  List<CpaAccountQuota> _accounts = [];
  CpaManagementError? _loadError;
  bool _loadingCredentials = true;
  bool _loadingAccounts = false;
  bool _loadingQuotas = false;
  bool _hasCredentials = false;
  int _loadGeneration = 0;
  String? _providerFilter;
  String? _cachedManagementKey;

  final Set<String> _refreshingAccountKeys = {};
  final Set<String> _resettingAccountKeys = {};
  final Map<String, CpaCodexCreditOverageStatus> _creditOverageStates = {};

  final TextEditingController _baseUrlController = TextEditingController();
  final TextEditingController _managementKeyController =
      TextEditingController();
  final TextEditingController _managementPageUrlController =
      TextEditingController();
  bool _showOptionalPageUrl = false;
  bool _savingConnection = false;
  String? _baseUrlError;
  String? _managementPageUrlError;

  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  String get _baseUrl => AppSettings.cpaManagementBaseUrl.value.trim();

  String get _managementPageUrl => AppSettings.cpaDashboardUrl.value.trim();

  @override
  void initState() {
    super.initState();
    _baseUrlController.text = _baseUrl;
    _managementPageUrlController.text = _managementPageUrl;
    _showOptionalPageUrl = _managementPageUrl.isNotEmpty;
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
      });
    });
    _loadAccounts();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _baseUrlController.dispose();
    _managementKeyController.dispose();
    _managementPageUrlController.dispose();
    super.dispose();
  }

  String _accountKey(CpaAuthFile account) =>
      account.authIndex.isNotEmpty ? account.authIndex : account.displayName;

  String? _codexOverageKey(CpaAuthFile account) {
    if (account.chatgptAccountId.isEmpty) return null;
    final email = account.email.trim().toLowerCase();
    return email.isNotEmpty
        ? '${account.chatgptAccountId}|email:$email'
        : '${account.chatgptAccountId}|file:${account.name}';
  }

  Future<CpaManagementApi?> _buildApi() async {
    final key = _cachedManagementKey ?? await _credentials.read(_baseUrl);
    if (key == null || key.trim().isEmpty) return null;
    _cachedManagementKey = key;
    return CpaManagementApi(baseUrl: _baseUrl, managementKey: key);
  }

  bool get _busy => _loadingAccounts || _loadingQuotas || _savingConnection;

  Future<void> _refresh() async {
    if (_busy ||
        _creditOverageStates.containsValue(
          CpaCodexCreditOverageStatus.writing,
        )) {
      return;
    }
    await _loadAccounts(preserveExisting: true);
  }

  Future<void> _loadAccounts({bool preserveExisting = false}) async {
    final generation = ++_loadGeneration;
    final wasConfigured = _hasCredentials;
    final previousByKey = {
      for (final item in _accounts) _accountKey(item.account): item,
    };
    if (mounted) {
      setState(() {
        _loadError = null;
        _loadingAccounts = true;
        _loadingQuotas = false;
        _now = DateTime.now();
        if (!preserveExisting) {
          _providerFilter = null;
          _creditOverageStates.clear();
          _accounts = [];
        }
        if (!wasConfigured) _loadingCredentials = true;
      });
    }

    String? key;
    try {
      key = await _credentials.read(_baseUrl);
    } on Object {
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _loadingCredentials = false;
        _loadingAccounts = false;
        _loadingQuotas = false;
        _hasCredentials = false;
        _cachedManagementKey = null;
        _accounts = [];
        _loadError = CpaManagementError.secureStorage;
      });
      return;
    }

    if (!_isCurrentLoad(generation)) return;
    if (key == null || key.trim().isEmpty) {
      if (_managementKeyController.text.isNotEmpty && !_savingConnection) {
        _managementKeyController.clear();
      }
      setState(() {
        _loadingCredentials = false;
        _loadingAccounts = false;
        _loadingQuotas = false;
        _hasCredentials = false;
        _cachedManagementKey = null;
        _accounts = [];
      });
      return;
    }

    _cachedManagementKey = key;
    final api = CpaManagementApi(baseUrl: _baseUrl, managementKey: key);
    setState(() {
      _loadingCredentials = false;
      _hasCredentials = true;
    });

    List<CpaAuthFile> accounts;
    try {
      accounts = (await api.fetchAuthFiles())
          .where((account) => !account.isDisabled)
          .toList();
    } on CpaManagementException catch (exception) {
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _loadingAccounts = false;
        _loadingQuotas = false;
        _loadError = exception.error;
      });
      return;
    } on Object {
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _loadingAccounts = false;
        _loadingQuotas = false;
        _loadError = CpaManagementError.connection;
      });
      return;
    }

    if (!_isCurrentLoad(generation)) return;
    setState(() {
      _loadingAccounts = false;
      _loadingQuotas = accounts.isNotEmpty;
      if (!accounts.any(
        (account) => _providerKey(account) == _providerFilter,
      )) {
        _providerFilter = null;
      }
      _accounts = accounts.map((account) {
        final existing = preserveExisting
            ? previousByKey[_accountKey(account)]
            : null;
        if (existing != null && existing.quota.state == CpaQuotaState.loaded) {
          return CpaAccountQuota(account: account, quota: existing.quota);
        }
        return CpaAccountQuota(
          account: account,
          quota: CpaQuotaInfo.loading(provider: account.quotaProvider),
        );
      }).toList();
    });
    if (accounts.isNotEmpty) {
      await _loadQuotas(api, accounts, generation);
    }
  }

  Future<void> _loadQuotas(
    CpaManagementApi api,
    List<CpaAuthFile> accounts,
    int generation,
  ) async {
    try {
      await api.fetchQuotas(
        accounts,
        onAccount: (index, accountQuota) {
          if (!_isCurrentLoad(generation) || index >= _accounts.length) return;
          setState(() {
            _now = DateTime.now();
            _accounts[index] = accountQuota;
          });
        },
      );
    } on CpaManagementException catch (exception) {
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _loadError = exception.error;
        for (var index = 0; index < _accounts.length; index++) {
          final accountQuota = _accounts[index];
          if (accountQuota.quota.state != CpaQuotaState.loading) continue;
          final provider = accountQuota.account.quotaProvider;
          _accounts[index] = CpaAccountQuota(
            account: accountQuota.account,
            quota: provider == null
                ? const CpaQuotaInfo.unsupported()
                : CpaQuotaInfo.error(provider: provider),
          );
        }
      });
    } finally {
      if (_isCurrentLoad(generation)) {
        setState(() {
          _loadingQuotas = false;
        });
      }
    }
  }

  Future<void> _refreshSingleAccount(CpaAccountQuota item) async {
    final key = _accountKey(item.account);
    if (_busy || _refreshingAccountKeys.contains(key)) return;
    final generation = _loadGeneration;
    final api = await _buildApi();
    if (api == null || !_isCurrentLoad(generation)) return;

    setState(() {
      _refreshingAccountKeys.add(key);
    });

    try {
      final updated = await api.fetchAccountQuota(item.account);
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _now = DateTime.now();
        final idx = _accounts.indexWhere(
          (entry) => _accountKey(entry.account) == key,
        );
        if (idx >= 0) _accounts[idx] = updated;
      });
    } on CpaManagementException catch (exception) {
      if (!_isCurrentLoad(generation)) return;
      setState(() {
        _loadError = exception.error;
      });
    } finally {
      if (mounted) {
        setState(() {
          _refreshingAccountKeys.remove(key);
        });
      }
    }
  }

  Future<void> _resetCodexAccountQuota(CpaAccountQuota item) async {
    final l10n = L10n.of(context);
    final key = _accountKey(item.account);
    if (_resettingAccountKeys.contains(key)) return;
    final generation = _loadGeneration;

    final confirm = await showOkCancelAlertDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.cpaResetQuotaConfirmTitle,
      message: l10n.cpaResetQuotaConfirmMessage(item.account.displayName),
      okLabel: l10n.cpaResetQuota,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (confirm != OkCancelResult.ok || !_isCurrentLoad(generation)) return;

    final api = await _buildApi();
    if (api == null || !_isCurrentLoad(generation)) return;

    setState(() {
      _resettingAccountKeys.add(key);
    });
    try {
      final updated = await api.resetCodexQuota(item.account);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _now = DateTime.now();
        final idx = _accounts.indexWhere(
          (entry) => _accountKey(entry.account) == key,
        );
        if (idx >= 0) _accounts[idx] = updated;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.cpaResetQuotaSuccess)));
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.cpaResetQuotaFailed(error.toString()))),
      );
    } finally {
      if (mounted) {
        setState(() {
          _resettingAccountKeys.remove(key);
        });
      }
    }
  }

  Future<void> _manageCodexCreditOverage(CpaAccountQuota item) async {
    final l10n = L10n.of(context);
    final generation = _loadGeneration;
    final overageKey = _codexOverageKey(item.account);
    if (overageKey == null) return;
    if (_creditOverageStates[overageKey] ==
        CpaCodexCreditOverageStatus.writing) {
      return;
    }

    final choice = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.cpaCreditOverageLabel),
          content: Text(
            l10n.cpaCreditOverageDialogMessage(
              item.account.email.isNotEmpty
                  ? item.account.email
                  : item.account.displayName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cpaCreditOverageBlockAction),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.cpaCreditOverageAllowAction),
            ),
          ],
        );
      },
    );
    if (choice == null || !_isCurrentLoad(generation)) return;

    final api = await _buildApi();
    if (api == null || !_isCurrentLoad(generation)) return;

    final previous = _creditOverageStates[overageKey];
    setState(() {
      _creditOverageStates[overageKey] = CpaCodexCreditOverageStatus.writing;
    });
    try {
      final confirmed = await api.setCodexCreditOverage(item.account, choice);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _creditOverageStates[overageKey] = confirmed
            ? CpaCodexCreditOverageStatus.allowed
            : CpaCodexCreditOverageStatus.blocked;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.cpaCreditOverageUpdated)));
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (previous != null) {
          _creditOverageStates[overageKey] = previous;
        } else {
          _creditOverageStates.remove(overageKey);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.cpaCreditOverageFailed(error.toString()))),
      );
    }
  }

  bool _isCurrentLoad(int generation) {
    return mounted && generation == _loadGeneration;
  }

  Future<void> _saveConnectionSettings() async {
    if (_savingConnection) return;
    final l10n = L10n.of(context);
    final rawBaseUrl = _baseUrlController.text.trim();
    final rawPageUrl = _managementPageUrlController.text.trim();
    final rawKey = _managementKeyController.text.trim();

    String? baseError;
    if (!CpaManagementApi.isAllowedBaseUrl(rawBaseUrl)) {
      baseError = l10n.cpaInvalidManagementUrl;
    }
    String? pageError;
    if (rawPageUrl.isNotEmpty &&
        !CpaManagementApi.isAllowedManagementPageUrl(rawPageUrl)) {
      pageError = l10n.invalidUrl;
    }
    if (baseError != null || pageError != null) {
      setState(() {
        _baseUrlError = baseError;
        _managementPageUrlError = pageError;
      });
      return;
    }

    setState(() {
      _savingConnection = true;
      _baseUrlError = null;
      _managementPageUrlError = null;
    });

    final previousBaseUrl = _baseUrl;
    try {
      if (rawKey.isNotEmpty) {
        await _credentials.write(rawBaseUrl, rawKey);
      }
      await AppSettings.cpaDashboardUrl.setItem(rawPageUrl);
      await AppSettings.cpaManagementBaseUrl.setItem(rawBaseUrl);
      if (rawKey.isNotEmpty) {
        _cachedManagementKey = rawKey;
        if (mounted) _managementKeyController.clear();
      } else if (rawBaseUrl != previousBaseUrl) {
        _cachedManagementKey = null;
      }
      notifyFeatureSwitchesChanged();
    } on Object {
      if (!mounted) return;
      setState(() => _savingConnection = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.cpaSecureStorageError)));
      return;
    }

    if (!mounted) return;
    setState(() => _savingConnection = false);
    await _loadAccounts();
  }

  Future<void> _pasteManagementKey() async {
    final text = await readTextFromClipboard();
    final pasted = text?.trim() ?? '';
    if (!mounted) return;
    if (pasted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb
                ? '${L10n.of(context).voiceDictationClipboardEmpty} (Ctrl+V)'
                : L10n.of(context).voiceDictationClipboardEmpty,
          ),
        ),
      );
      return;
    }
    setState(() {
      _managementKeyController.text = pasted;
    });
  }

  Future<void> _removeManagementKey() async {
    final l10n = L10n.of(context);
    final result = await showOkCancelAlertDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.cpaRemoveManagementKey,
      message: l10n.cpaRemoveManagementKeyConfirmation,
      okLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (result != OkCancelResult.ok || !mounted || _savingConnection) return;
    setState(() => _savingConnection = true);

    try {
      await _credentials.delete(_baseUrl);
      _cachedManagementKey = null;
      if (mounted) _managementKeyController.clear();
      notifyFeatureSwitchesChanged();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.cpaSecureStorageError)));
      return;
    } finally {
      if (mounted) setState(() => _savingConnection = false);
    }
    if (mounted) await _loadAccounts();
  }

  Future<void> _openManagementPage() async {
    final baseCandidate = _baseUrlController.text.trim().isNotEmpty
        ? _baseUrlController.text.trim()
        : _baseUrl;
    final pageCandidate = _managementPageUrlController.text.trim();
    final uri = CpaManagementApi.resolveManagementPageUrl(
      baseUrl: baseCandidate,
      customUrl: pageCandidate,
    );
    if (uri == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(L10n.of(context).invalidUrl)));
      return;
    }
    await UrlLauncher(context, uri.toString()).launchUrl();
  }

  @override
  Widget build(BuildContext context) {
    return GrokPage(
      title: L10n.of(context).cpaQuotaDashboard,
      classicLeading: widget.inSettings ? null : const BackButton(),
      scrollBehindHeader: !(_loadingCredentials && !_hasCredentials),
      actions: [
        if (_busy)
          const Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          )
        else
          GrokHeaderAction(
            icon: Icons.refresh_outlined,
            tooltip: L10n.of(context).cpaRefresh,
            onTap: _refresh,
          ),
      ],
      body: SafeArea(
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 960 && _accounts.length > 1;
              return ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1200 : 760),
                child: _buildBody(context, constraints.maxWidth),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, double width) {
    if (_loadingCredentials && !_hasCredentials) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_loadError != null && _accounts.isEmpty) {
      return _buildError(context, _loadError!);
    }
    if (!_hasCredentials) {
      return _buildSetup(context);
    }

    return _buildAccounts(context, width);
  }

  double get _horizontalPadding =>
      GrokStyle.isActive ? GrokStyle.cardMargin : 16.0;

  double get _cardRadius => GrokStyle.isActive ? GrokStyle.cardRadius : 18.0;

  Color _cardColor(ThemeData theme) => GrokStyle.isActive
      ? theme.grokCardColor
      : theme.colorScheme.surfaceContainerLow;

  BorderSide _cardBorder(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return BorderSide(
      color: theme.colorScheme.outlineVariant.withValues(
        alpha: GrokStyle.isActive ? (isDark ? 0.28 : 0.45) : 0.9,
      ),
    );
  }

  Widget _buildSurfaceCard(
    BuildContext context, {
    required Widget child,
    EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 12),
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: margin,
      elevation: 0,
      color: _cardColor(theme),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_cardRadius),
        side: _cardBorder(theme),
      ),
      child: child,
    );
  }

  Widget _buildSetup(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        _horizontalPadding,
        12 + (GrokStyle.isActive ? GrokStyle.floatingHeaderExtent : 0),
        _horizontalPadding,
        24,
      ),
      children: [
        _buildSurfaceCard(
          context,
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.cpaManagementKeyNotStored,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        kIsWeb
                            ? l10n.cpaManagementKeyWebWarning
                            : l10n.cpaNativeKeyStorage,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        _buildConnectionCard(context),
      ],
    );
  }

  Widget _buildAccounts(BuildContext context, double width) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final accounts = _accounts;
    final providerCounts = <String, int>{};
    for (final account in accounts) {
      final provider = _providerKey(account.account);
      providerCounts.update(provider, (count) => count + 1, ifAbsent: () => 1);
    }
    final providers = providerCounts.keys.toList()..sort();
    final visibleAccounts = accounts
        .where((account) {
          return _providerFilter == null ||
              _providerKey(account.account) == _providerFilter;
        })
        .toList(growable: false);
    final loadedCount = accounts
        .where((account) => account.quota.hasQuotaData)
        .length;
    final attentionCount = accounts.where((account) {
      final hasUnresolvedUnavailable =
          account.account.isDisabled ||
          (account.account.isUnavailable && !account.quota.hasQuotaData);
      if (hasUnresolvedUnavailable ||
          account.quota.state == CpaQuotaState.error ||
          account.quota.state == CpaQuotaState.unavailable) {
        return true;
      }
      if (account.quota.hasExhaustedQuota) return true;
      return account.quota.windows.any(
        (window) => (window.remainingPercent ?? 100) < 30,
      );
    }).length;

    final filters = <Widget>[
      _buildFilterPill(
        context,
        label: '${l10n.cpaAllProviders} (${accounts.length})',
        selected: _providerFilter == null,
        onTap: () => setState(() => _providerFilter = null),
      ),
      for (final provider in providers)
        _buildFilterPill(
          context,
          label: '${_providerTitle(provider)} (${providerCounts[provider]})',
          selected: _providerFilter == provider,
          onTap: () => setState(() => _providerFilter = provider),
        ),
    ];
    final twoColumns = width >= 960 && visibleAccounts.length > 1;
    final rows = twoColumns
        ? (visibleAccounts.length + 1) ~/ 2
        : visibleAccounts.length;
    return RefreshIndicator.adaptive(
      edgeOffset: GrokStyle.isActive ? GrokStyle.floatingHeaderExtent : 0,
      onRefresh: _refresh,
      child: ListView.builder(
        itemCount: rows + 1,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          _horizontalPadding,
          12 + (GrokStyle.isActive ? GrokStyle.floatingHeaderExtent : 0),
          _horizontalPadding,
          24,
        ),
        itemBuilder: (context, index) {
          if (index > 0) {
            if (!twoColumns) {
              return _buildAccountCard(context, visibleAccounts[index - 1]);
            }
            final first = (index - 1) * 2;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Expanded(
                  child: _buildAccountCard(context, visibleAccounts[first]),
                ),
                if (first + 1 < visibleAccounts.length)
                  Expanded(
                    child: _buildAccountCard(
                      context,
                      visibleAccounts[first + 1],
                    ),
                  )
                else
                  const Spacer(),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loadError != null)
                _buildErrorCard(context, _loadError!, stale: true),
              _buildConnectionCard(context, compact: true),
              _buildSurfaceCard(
                context,
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.data_usage_outlined,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.cpaQuotaOverviewTitle,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n.cpaQuotaOverview(
                                accounts.length,
                                loadedCount,
                                attentionCount,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: l10n.cpaQuotaDetailsUnavailable,
                        triggerMode: TooltipTriggerMode.tap,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.info_outline,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_loadingAccounts || _loadingQuotas) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: const LinearProgressIndicator(minHeight: 3),
                ),
                const SizedBox(height: 12),
              ],
              if (accounts.isEmpty)
                _loadingAccounts
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: CircularProgressIndicator.adaptive(),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          l10n.cpaNoAccounts,
                          textAlign: TextAlign.center,
                        ),
                      )
              else ...[
                if (providers.length > 1 || _providerFilter != null) ...[
                  if (width >= 600)
                    Wrap(spacing: 6, runSpacing: 6, children: filters)
                  else
                    ScrollConfiguration(
                      behavior: const HorizontalMouseScrollBehavior(),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(spacing: 6, children: filters),
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
                if (visibleAccounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      l10n.cpaNoMatchingAccounts,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterPill(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final bg = selected
        ? (GrokStyle.isActive
              ? theme.colorScheme.inverseSurface
              : theme.colorScheme.secondaryContainer)
        : _cardColor(theme);
    final fg = selected
        ? (GrokStyle.isActive
              ? theme.colorScheme.onInverseSurface
              : theme.colorScheme.onSecondaryContainer)
        : theme.colorScheme.onSurfaceVariant;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: ShapeDecoration(
        color: bg,
        shape: StadiumBorder(
          side: selected ? BorderSide.none : _cardBorder(theme),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              style: (theme.textTheme.labelMedium ?? const TextStyle())
                  .copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWebHintBanner(
    BuildContext context, {
    required IconData icon,
    required String text,
    bool isWarning = false,
  }) {
    final theme = Theme.of(context);
    final bg = isWarning
        ? theme.colorScheme.errorContainer.withValues(alpha: 0.65)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7);
    final fg = isWarning
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fg,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionForm(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
    );

    final candidateUrl = _baseUrlController.text.trim();
    final pageOrigin = kIsWeb ? Uri.base.origin : '';
    final mixedContentBlocked =
        kIsWeb &&
        CpaManagementApi.isWebMixedContentBlocked(
          pageOrigin: pageOrigin,
          targetBaseUrl: candidateUrl,
        );
    final remoteLoopback =
        kIsWeb &&
        !mixedContentBlocked &&
        CpaManagementApi.isRemoteWebPointingToLoopback(
          pageOrigin: pageOrigin,
          targetBaseUrl: candidateUrl,
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() => _baseUrlError = null),
            onSubmitted: (_) => _saveConnectionSettings(),
            decoration: InputDecoration(
              isDense: true,
              labelText: l10n.cpaManagementServerUrl,
              hintText: l10n.cpaManagementServerUrlHint,
              errorText: _baseUrlError,
              border: inputBorder,
              enabledBorder: inputBorder,
            ),
          ),
          if (mixedContentBlocked) ...[
            const SizedBox(height: 8),
            _buildWebHintBanner(
              context,
              icon: Icons.gpp_maybe_outlined,
              text: l10n.cpaWebMixedContentWarning,
              isWarning: true,
            ),
          ] else if (remoteLoopback) ...[
            const SizedBox(height: 8),
            _buildWebHintBanner(
              context,
              icon: Icons.info_outline_rounded,
              text: l10n.cpaWebLoopbackHint,
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _managementKeyController,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _saveConnectionSettings(),
            decoration: InputDecoration(
              isDense: true,
              labelText: l10n.cpaManagementKey,
              floatingLabelBehavior: _hasCredentials
                  ? FloatingLabelBehavior.always
                  : FloatingLabelBehavior.auto,
              hintText: _hasApiKeyHint(l10n),
              border: inputBorder,
              enabledBorder: inputBorder,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: l10n.voiceDictationPaste,
                    icon: const Icon(Icons.content_paste_rounded, size: 19),
                    onPressed: _pasteManagementKey,
                  ),
                  if (_managementKeyController.text.isNotEmpty)
                    IconButton(
                      tooltip: l10n.clear,
                      icon: const Icon(Icons.close_rounded, size: 19),
                      onPressed: () => setState(_managementKeyController.clear),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () =>
                setState(() => _showOptionalPageUrl = !_showOptionalPageUrl),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showOptionalPageUrl
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      l10n.cpaQuotaDashboardUrl,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showOptionalPageUrl) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _managementPageUrlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() => _managementPageUrlError = null),
              onSubmitted: (_) => _saveConnectionSettings(),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.cpaQuotaDashboardUrl,
                hintText: l10n.cpaManagementPageUrlHint,
                helperText: l10n.cpaManagementPageUrlDescription,
                helperMaxLines: 2,
                errorText: _managementPageUrlError,
                border: inputBorder,
                enabledBorder: inputBorder,
              ),
            ),
          ],
          if (kIsWeb) ...[
            const SizedBox(height: 10),
            Text(
              l10n.cpaWebCorsWarning,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _savingConnection ? null : _saveConnectionSettings,
                icon: _savingConnection
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(l10n.cpaSaveAndConnect),
              ),
              OutlinedButton.icon(
                onPressed: _openManagementPage,
                icon: const Icon(Icons.open_in_new_outlined, size: 17),
                label: Text(l10n.cpaOpenManagementPage),
              ),
              if (_hasCredentials)
                TextButton.icon(
                  onPressed: _savingConnection ? null : _removeManagementKey,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline, size: 17),
                  label: Text(l10n.delete),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _hasApiKeyHint(L10n l10n) =>
      _hasCredentials ? l10n.cpaManagementKeyStored : l10n.cpaManagementKey;

  Widget _buildConnectionCard(BuildContext context, {bool compact = false}) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    if (compact) {
      return _buildSurfaceCard(
        context,
        margin: const EdgeInsets.only(bottom: 10),
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 2,
            ),
            leading: const Icon(Icons.dns_outlined, size: 20),
            title: Text(
              l10n.cpaManagementConnection,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              _baseUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            children: [_buildConnectionForm(context)],
          ),
        ),
      );
    }
    return _buildSurfaceCard(
      context,
      margin: EdgeInsets.zero,
      child: _buildConnectionForm(context),
    );
  }

  Widget _buildAccountCard(BuildContext context, CpaAccountQuota accountQuota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final account = accountQuota.account;
    final quota = accountQuota.quota;
    final accountKey = _accountKey(account);
    final isRefreshing = _refreshingAccountKeys.contains(accountKey);
    final isResetting = _resettingAccountKeys.contains(accountKey);

    final quotaLoadedHealthy =
        !account.isDisabled &&
        quota.state == CpaQuotaState.loaded &&
        quota.hasQuotaData;
    final suppressQuotaLimitProblem =
        !account.isDisabled &&
        (account.isQuotaExhaustedStatus ||
            (quotaLoadedHealthy &&
                (account.unavailable || quota.hasExhaustedQuota)));

    final status = account.isUnavailable
        ? l10n.cpaStatusUnavailable
        : account.status.isEmpty
        ? l10n.cpaStatusUnknown
        : account.status;
    final hasProblemStatus =
        !suppressQuotaLimitProblem &&
        (account.isUnavailable ||
            const {
              'error',
              'disabled',
              'unavailable',
              'expired',
            }.contains(account.status.toLowerCase()));

    final canRefresh = account.quotaProvider != null && account.canQueryQuota;
    final canResetCodex =
        quota.state == CpaQuotaState.loaded &&
        quota.provider == CpaQuotaProvider.codex &&
        (quota.codex?.canResetQuota ?? false);

    final stats = l10n.cpaRequestStats(account.success, account.failed);
    final refreshTime = _formatLastRefresh(context, account);

    return _buildSurfaceCard(
      context,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: compact provider badge + full filename + optional problem pill
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildProviderBadge(context, account.quotaProvider),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    account.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
                if (hasProblemStatus) ...[
                  const SizedBox(width: 8),
                  _buildStatusBadge(context, status, isError: true),
                ],
              ],
            ),

            // Status message banner if present (suppressed for normal
            // quota-exhausted cooldowns since the quota bars already show 0%)
            if (account.statusMessage.isNotEmpty &&
                !suppressQuotaLimitProblem) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: hasProblemStatus
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      hasProblemStatus
                          ? Icons.warning_amber_outlined
                          : Icons.info_outline,
                      size: 16,
                      color: hasProblemStatus
                          ? theme.colorScheme.onErrorContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        account.statusMessage,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: hasProblemStatus
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),

            // Provider-specific quota body with smooth loading-to-loaded transition
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.03),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('${quota.state.name}-${quota.hasQuotaData}'),
                  child: _buildQuotaBody(context, accountQuota),
                ),
              ),
            ),

            // Compact footer: request stats row + right-aligned action pills
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildMetaChip(
                  context,
                  icon: Icons.sync_outlined,
                  label: stats,
                  showHealthyDot: !hasProblemStatus,
                ),
                if (refreshTime != null)
                  _buildMetaChip(
                    context,
                    icon: Icons.schedule_outlined,
                    label: refreshTime,
                  ),
              ],
            ),
            if (canResetCodex || canRefresh) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    if (canResetCodex)
                      _buildCardActionButton(
                        context,
                        icon: Icons.restart_alt_rounded,
                        label: l10n.cpaResetQuota,
                        loading: isResetting,
                        onTap: _busy || isRefreshing || isResetting
                            ? null
                            : () => _resetCodexAccountQuota(accountQuota),
                      ),
                    if (canRefresh)
                      _buildCardActionButton(
                        context,
                        icon: Icons.refresh_rounded,
                        label: l10n.cpaRefreshQuota,
                        loading: isRefreshing,
                        onTap: _busy || isRefreshing || isResetting
                            ? null
                            : () => _refreshSingleAccount(accountQuota),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProviderBadge(BuildContext context, CpaQuotaProvider? provider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (icon, bg, fg, border) = switch (provider) {
      CpaQuotaProvider.antigravity => (
        Icons.flight_takeoff_rounded,
        isDark ? const Color(0xFF004D40) : const Color(0xFFE0F7FA),
        isDark ? const Color(0xFF80DEEA) : const Color(0xFF006064),
        null,
      ),
      CpaQuotaProvider.codex => (
        Icons.code_rounded,
        isDark ? const Color(0xFF262395) : const Color(0xFFEAE7FF),
        isDark ? const Color(0xFFB5B0FF) : const Color(0xFF3538D4),
        null,
      ),
      CpaQuotaProvider.xai => (
        Icons.auto_awesome_outlined,
        isDark ? const Color(0xFF1F242D) : const Color(0xFFF3F4F6),
        isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827),
        isDark ? const Color(0xFF374151) : const Color(0xFFD1D5DB),
      ),
      CpaQuotaProvider.claude => (
        Icons.psychology_outlined,
        isDark ? const Color(0xFF5E2C14) : const Color(0xFFFBEDE4),
        isDark ? const Color(0xFFE8A882) : const Color(0xFFC05621),
        null,
      ),
      CpaQuotaProvider.kimi => (
        Icons.nightlight_round,
        isDark ? const Color(0xFF003880) : const Color(0xFFDCE8FF),
        isDark ? const Color(0xFF70B5FF) : const Color(0xFF0560CF),
        null,
      ),
      null => (
        Icons.smart_toy_outlined,
        Theme.of(context).colorScheme.surfaceContainerHighest,
        Theme.of(context).colorScheme.onSurfaceVariant,
        null,
      ),
    };
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        border: border != null ? Border.all(color: border) : null,
      ),
      child: Icon(icon, size: 17, color: fg),
    );
  }

  Widget _buildStatusBadge(
    BuildContext context,
    String label, {
    required bool isError,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 110),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isError ? cs.errorContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: isError ? cs.error : _healthyGreen(theme),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: isError ? cs.onErrorContainer : cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    bool showHealthyDot = false,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHealthyDot) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: _healthyGreen(theme),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
        ] else ...[
          Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCardActionButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool loading,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.55 : 0.85,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: loading
                    ? SizedBox(
                        key: const ValueKey('loading'),
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Icon(
                        icon,
                        key: const ValueKey('idle'),
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuotaBody(BuildContext context, CpaAccountQuota accountQuota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final quota = accountQuota.quota;

    if (quota.state == CpaQuotaState.loading) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: _insetColor(theme),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              '${l10n.cpaQuota}: ${l10n.loadingPleaseWait}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (quota.state != CpaQuotaState.loaded || !quota.hasQuotaData) {
      final isError = quota.state == CpaQuotaState.error;
      final baseMessage = switch (quota.state) {
        CpaQuotaState.loading => l10n.loadingPleaseWait,
        CpaQuotaState.unsupported => l10n.cpaQuotaUnsupported,
        CpaQuotaState.unavailable => l10n.cpaQuotaUnavailable,
        CpaQuotaState.error => l10n.cpaQuotaFetchFailed,
        CpaQuotaState.loaded => l10n.cpaQuotaNoData,
      };
      final detail = quota.errorMessage;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isError
              ? theme.colorScheme.errorContainer.withValues(alpha: 0.45)
              : _insetColor(theme),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.info_outline,
              size: 16,
              color: isError
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    baseMessage,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isError
                          ? theme.colorScheme.onErrorContainer
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: isError ? FontWeight.w500 : null,
                    ),
                  ),
                  if (detail != null && detail.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return switch (quota.provider) {
      CpaQuotaProvider.antigravity when quota.antigravity != null =>
        _buildAntigravityBody(context, quota),
      CpaQuotaProvider.codex when quota.codex != null => _buildCodexBody(
        context,
        accountQuota,
      ),
      CpaQuotaProvider.xai when quota.xai != null => _buildXaiBody(
        context,
        quota,
      ),
      CpaQuotaProvider.claude => _buildClaudeBody(context, quota),
      _ => _buildGenericWindowsBody(context, quota),
    };
  }

  // ---------------------------------------------------------------------------
  // Antigravity Body
  // ---------------------------------------------------------------------------

  Widget _buildAntigravityBody(BuildContext context, CpaQuotaInfo quota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final ag = quota.antigravity!;
    final offsetMs = ag.serverTimeOffsetMs ?? 0;
    final adjustedNow = _now.add(Duration(milliseconds: offsetMs));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quota.planLabel != null && quota.planLabel!.isNotEmpty) ...[
          _buildPlanMetaStrip(context, [
            _buildPlanMetaItem(
              context,
              label: l10n.cpaPlanLabel,
              value: quota.planLabel!,
              tier: quota.planTier,
            ),
          ]),
          const SizedBox(height: 12),
        ],
        for (var gIdx = 0; gIdx < ag.groups.length; gIdx++) ...[
          if (gIdx > 0) const SizedBox(height: 14),
          _buildAntigravityGroup(
            context,
            ag.groups[gIdx],
            adjustedNow: adjustedNow,
            theme: theme,
          ),
        ],
      ],
    );
  }

  Widget _buildAntigravityGroup(
    BuildContext context,
    CpaAntigravityGroup group, {
    required DateTime adjustedNow,
    required ThemeData theme,
  }) {
    final l10n = L10n.of(context);
    final groupKey = resolveAntigravityGroupKey(group.label);
    final groupTitle = switch (groupKey) {
      'gemini' => l10n.cpaAntigravityGroupGemini,
      'claude_gpt' => l10n.cpaAntigravityGroupClaudeGpt,
      _ => group.label.toUpperCase(),
    };
    final hasModelsInfo =
        group.models.isNotEmpty ||
        (group.description != null && group.description!.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              groupTitle,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (hasModelsInfo) ...[
              const SizedBox(width: 4),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _showAntigravityModelsDialog(
                  context,
                  title: groupTitle,
                  models: group.models,
                  fallbackDescription: group.description,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.info_outline,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        for (var bIdx = 0; bIdx < group.buckets.length; bIdx++) ...[
          if (bIdx > 0) const SizedBox(height: 10),
          _buildAntigravityBucketRow(
            context,
            group,
            group.buckets[bIdx],
            adjustedNow: adjustedNow,
          ),
        ],
      ],
    );
  }

  Widget _buildAntigravityBucketRow(
    BuildContext context,
    CpaAntigravityGroup group,
    CpaAntigravityBucket bucket, {
    required DateTime adjustedNow,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final bucketKey = resolveAntigravityBucketKey(bucket.label, bucket.window);
    final bucketTitle = switch (bucketKey) {
      'five_hour' => l10n.cpaQuotaWindowFiveHour,
      'daily' => l10n.cpaQuotaWindowDaily,
      'weekly' => l10n.cpaQuotaWindowWeekly,
      'monthly' => l10n.cpaQuotaWindowMonthly,
      _ => bucket.label,
    };

    final showAvailable = group.shouldShowQuotaAvailable(bucket);
    final remainingPct = bucket.remainingPercent;
    final statusLabel = showAvailable
        ? l10n.cpaQuotaAvailable
        : l10n.cpaQuotaRemaining(remainingPct.round().toString());

    String? refreshLabel;
    if (bucket.resetAt != null) {
      final delta = bucket.resetAt!.difference(adjustedNow);
      if (delta.inSeconds > 0) {
        refreshLabel = l10n.cpaAntigravityRefreshIn(
          _formatDurationShort(l10n, delta),
        );
      } else {
        refreshLabel = _formatCompactDateTime(bucket.resetAt!);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                bucketTitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              statusLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            if (refreshLabel != null) ...[
              const SizedBox(width: 6),
              Text(
                refreshLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        _buildRemainingBar(context, remainingPercent: remainingPct),
      ],
    );
  }

  Future<void> _showAntigravityModelsDialog(
    BuildContext context, {
    required String title,
    required List<String> models,
    String? fallbackDescription,
  }) async {
    final l10n = L10n.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$title · ${l10n.cpaAntigravityModelsTitle}'),
        content: models.isNotEmpty
            ? SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final model in models)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text('• $model'),
                      ),
                  ],
                ),
              )
            : Text(fallbackDescription ?? ''),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Codex Body
  // ---------------------------------------------------------------------------

  // Credit balance and overage controls are hidden from Codex cards until
  // needed again.
  static bool get _showCodexCreditUi => false;

  Widget _buildCodexBody(BuildContext context, CpaAccountQuota accountQuota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final quota = accountQuota.quota;
    final codex = quota.codex!;
    final urgentRowId = _pickUrgentRowId(quota);

    final metaItems = <Widget>[];
    if (quota.planLabel != null && quota.planLabel!.isNotEmpty) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaPlanLabel,
          value: quota.planLabel!,
          tier: quota.planTier,
        ),
      );
    }
    if (codex.subscriptionActiveUntil != null) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaRenewalTimeLabel,
          value: _formatCompactDateTime(codex.subscriptionActiveUntil!),
          secondary:
              '· ${_formatRelativeInstant(l10n, codex.subscriptionActiveUntil!)}',
        ),
      );
    }
    if (_showCodexCreditUi &&
        (codex.creditsUnlimited || codex.creditBalance != null)) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaCreditBalanceLabel,
          value: codex.creditsUnlimited
              ? l10n.cpaCreditUnlimited
              : codex.creditBalance!,
        ),
      );
    }
    if (codex.resetCreditsAvailableCount != null) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaActiveResetsLabel,
          value: codex.resetCreditsAvailableCount.toString(),
        ),
      );
    }

    final overageKey = _showCodexCreditUi
        ? _codexOverageKey(accountQuota.account)
        : null;
    final overageStatus = overageKey != null
        ? (_creditOverageStates[overageKey] ??
              CpaCodexCreditOverageStatus.unknown)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (metaItems.isNotEmpty) ...[
          _buildPlanMetaStrip(context, metaItems),
          const SizedBox(height: 10),
        ],

        // Credit overage control row
        if (overageStatus != null) ...[
          _buildCodexCreditOverageRow(
            context,
            accountQuota: accountQuota,
            status: overageStatus,
          ),
          const SizedBox(height: 10),
        ],

        // Active reset credits expiry list
        if (codex.resetCredits.isNotEmpty) ...[
          Text(
            l10n.cpaActiveResetExpiryTitle(_localGmtLabel()),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: _insetColor(theme),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < codex.resetCredits.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.3,
                      ),
                    ),
                  _buildCodexResetCreditRow(
                    context,
                    index: i + 1,
                    credit: codex.resetCredits[i],
                    isUrgent:
                        urgentRowId ==
                        'credit:${codex.resetCredits[i].id.isNotEmpty ? codex.resetCredits[i].id : i}',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Rate limit windows
        for (var i = 0; i < quota.windows.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          _buildStandardQuotaRow(
            context,
            quota.windows[i],
            isUrgent: urgentRowId == quota.windows[i].id,
          ),
        ],
      ],
    );
  }

  Widget _buildCodexCreditOverageRow(
    BuildContext context, {
    required CpaAccountQuota accountQuota,
    required CpaCodexCreditOverageStatus status,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final (statusText, statusBg, statusFg) = switch (status) {
      CpaCodexCreditOverageStatus.unknown => (
        l10n.cpaCreditOverageUnknown,
        _insetColor(theme),
        theme.colorScheme.onSurfaceVariant,
      ),
      CpaCodexCreditOverageStatus.writing => (
        l10n.cpaCreditOverageSaving,
        theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
        theme.colorScheme.onPrimaryContainer,
      ),
      CpaCodexCreditOverageStatus.allowed => (
        l10n.cpaCreditOverageAllowed,
        _healthyGreen(theme).withValues(alpha: 0.16),
        _healthyGreen(theme),
      ),
      CpaCodexCreditOverageStatus.blocked => (
        l10n.cpaCreditOverageBlocked,
        theme.colorScheme.errorContainer.withValues(alpha: 0.6),
        theme.colorScheme.error,
      ),
      CpaCodexCreditOverageStatus.unconfirmed => (
        l10n.cpaCreditOverageUnconfirmed,
        _warningAmber(theme).withValues(alpha: 0.18),
        _warningAmber(theme),
      ),
    };

    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.cpaCreditOverageLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    color: statusFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 28,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: status == CpaCodexCreditOverageStatus.writing
                ? null
                : () => _manageCodexCreditOverage(accountQuota),
            child: Text(
              l10n.cpaCreditOverageManage,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCodexResetCreditRow(
    BuildContext context, {
    required int index,
    required CpaCodexResetCredit credit,
    required bool isUrgent,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final expiresAt = credit.expiresAt;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Text(
            l10n.cpaActiveResetNth(index),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          if (expiresAt != null)
            _buildCompactResetText(context, expiresAt, isUrgent: isUrgent),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // xAI Body
  // ---------------------------------------------------------------------------

  Widget _buildXaiBody(BuildContext context, CpaQuotaInfo quota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final xai = quota.xai!;
    final urgentRowId = _pickUrgentRowId(quota);

    if (xai.isPaidHealth) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPlanMetaStrip(context, [
            _buildPlanMetaItem(
              context,
              label: l10n.cpaPlanLabel,
              value: xai.planLabel ?? 'Paid',
              tier: xai.planTier,
            ),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _healthyGreen(theme).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: _healthyGreen(theme),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.cpaXaiPaidActive,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _healthyGreen(theme),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final hasOnDemand =
        xai.onDemandCapCents != null && xai.onDemandCapCents! > 0;
    final hasPrepaid =
        xai.prepaidBalanceCents != null && xai.prepaidBalanceCents! > 0;
    final monthlyPercent = xai.monthlyRemainingPercent;

    final metaItems = <Widget>[];
    if (xai.planLabel != null && xai.planLabel!.isNotEmpty) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaPlanLabel,
          value: xai.planLabel!,
          tier: xai.planTier,
          pill: xai.planTier != CpaPlanTier.plain,
        ),
      );
    }
    if (!hasOnDemand) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaXaiPayAsYouGoLabel,
          value: l10n.cpaXaiPayAsYouGoDisabled,
        ),
      );
    }
    if (xai.periodEnd != null) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaXaiResetPrefix,
          value: _formatCompactDateTime(xai.periodEnd!),
          secondary: '· ${_formatRelativeInstant(l10n, xai.periodEnd!)}',
        ),
      );
    }
    if (hasPrepaid) {
      metaItems.add(
        _buildPlanMetaItem(
          context,
          label: l10n.cpaXaiPrepaidBalanceLabel,
          value: _formatUsdCents(xai.prepaidBalanceCents!),
        ),
      );
    }

    final weeklyLabel = xai.periodType == 'monthly'
        ? l10n.cpaQuotaWindowMonthly
        : l10n.cpaQuotaWindowWeekly;
    final weeklyRemaining = xai.remainingPercent;

    final monthlyLimit = xai.monthlyLimitCents;
    final monthlyUsed = xai.includedUsedCents ?? xai.usedCents;
    final monthlyRemainingCents = monthlyLimit != null && monthlyUsed != null
        ? (monthlyLimit - monthlyUsed).clamp(0, monthlyLimit).toDouble()
        : null;
    final monthlyAmountText =
        monthlyLimit != null && monthlyRemainingCents != null
        ? '${_formatUsdCents(monthlyRemainingCents)} / ${_formatUsdCents(monthlyLimit)}'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (metaItems.isNotEmpty) ...[
          _buildPlanMetaStrip(context, metaItems),
          const SizedBox(height: 12),
        ],

        // Weekly / period quota meter
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    weeklyLabel,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  weeklyRemaining == null
                      ? '--'
                      : '${weeklyRemaining.round()}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (xai.periodEnd != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    l10n.cpaXaiResetPrefix,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _buildCompactResetText(
                    context,
                    xai.periodEnd!,
                    isUrgent: urgentRowId == 'xai:weekly',
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            _buildRemainingBar(context, remainingPercent: weeklyRemaining),
          ],
        ),

        // On-demand meter if enabled
        if (hasOnDemand) ...[
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.cpaXaiPayAsYouGoLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    xai.onDemandRemainingPercent == null
                        ? '--'
                        : '${xai.onDemandRemainingPercent!.round()}%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${_formatUsdCents((xai.onDemandCapCents! - (xai.onDemandUsedCents ?? 0)).clamp(0, xai.onDemandCapCents!).toDouble())} / ${_formatUsdCents(xai.onDemandCapCents!)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _buildRemainingBar(
                context,
                remainingPercent: xai.onDemandRemainingPercent,
              ),
            ],
          ),
        ],

        // Shared usage breakdown box (e.g. GrokBuild / GrokChat)
        if (xai.productUsage.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _insetColor(theme),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  l10n.cpaXaiSharedBreakdownTitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                for (final item in xai.productUsage)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Text(
                      l10n.cpaXaiProductUsed(
                        item.product,
                        item.usagePercent == null
                            ? l10n.cpaXaiTemporarilyUnavailable
                            : '${_formatWholeOrOneDecimal(item.usagePercent!)}%',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: item.usagePercent == null
                            ? theme.colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.75,
                              )
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // Monthly credits row
        if (monthlyPercent != null) ...[
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    l10n.cpaXaiMonthlyCredits,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${monthlyPercent.round()}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (monthlyAmountText != null)
                          Text(
                            monthlyAmountText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        if (xai.billingPeriodEnd != null)
                          _buildCompactResetText(
                            context,
                            xai.billingPeriodEnd!,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _buildRemainingBar(context, remainingPercent: monthlyPercent),
            ],
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Claude & Generic Bodies
  // ---------------------------------------------------------------------------

  Widget _buildClaudeBody(BuildContext context, CpaQuotaInfo quota) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final extra = quota.claude?.extraUsage;
    final urgentRowId = _pickUrgentRowId(quota);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quota.planLabel != null && quota.planLabel!.isNotEmpty) ...[
          _buildPlanMetaStrip(context, [
            _buildPlanMetaItem(
              context,
              label: l10n.cpaPlanLabel,
              value: quota.planLabel!,
              tier: quota.planTier,
            ),
          ]),
          const SizedBox(height: 10),
        ],
        if (extra != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _insetColor(theme),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Text(
                  l10n.cpaClaudeExtraUsageLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  extra.isEnabled == true
                      ? l10n.cpaClaudeExtraUsageEnabled
                      : extra.isEnabled == false
                      ? l10n.cpaClaudeExtraUsageDisabled
                      : l10n.cpaStatusUnknown,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: extra.isEnabled == true
                        ? _healthyGreen(theme)
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (extra.usedCreditsCents != null &&
                    extra.monthlyLimitCents != null)
                  Text(
                    '${_formatUsdCents(extra.usedCreditsCents!)} / ${_formatUsdCents(extra.monthlyLimitCents!)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (var i = 0; i < quota.windows.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          _buildStandardQuotaRow(
            context,
            quota.windows[i],
            isUrgent: urgentRowId == quota.windows[i].id,
          ),
        ],
      ],
    );
  }

  Widget _buildGenericWindowsBody(BuildContext context, CpaQuotaInfo quota) {
    final urgentRowId = _pickUrgentRowId(quota);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < quota.windows.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          _buildStandardQuotaRow(
            context,
            quota.windows[i],
            isUrgent: urgentRowId == quota.windows[i].id,
          ),
        ],
      ],
    );
  }

  Widget _buildStandardQuotaRow(
    BuildContext context,
    CpaQuotaWindow window, {
    bool isUrgent = false,
  }) {
    final theme = Theme.of(context);
    final remaining = window.remainingPercent;
    final percentText = remaining == null ? '--' : '${remaining.round()}%';
    final amountText = window.usedValue != null || window.limitValue != null
        ? '${_formatQuotaNumber(window.usedValue)} / ${_formatQuotaNumber(window.limitValue)}'
        : null;
    final windowLabel = _quotaWindowLabel(context, window.label);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                windowLabel,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              percentText,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            if (amountText != null) ...[
              const SizedBox(width: 6),
              Text(
                amountText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (window.resetAt != null) ...[
              const SizedBox(width: 6),
              _buildCompactResetText(
                context,
                window.resetAt!,
                isUrgent: isUrgent,
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        _buildRemainingBar(context, remainingPercent: remaining),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Shared Visual Primitives (Remaining Bar, Plan Strip, Reset Labels)
  // ---------------------------------------------------------------------------

  Widget _buildPlanMetaStrip(BuildContext context, List<Widget> items) {
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }

  Widget _buildPlanMetaItem(
    BuildContext context, {
    required String label,
    required String value,
    String? secondary,
    CpaPlanTier tier = CpaPlanTier.plain,
    bool pill = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final valueColor = switch (tier) {
      CpaPlanTier.elite =>
        isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED),
      CpaPlanTier.premium =>
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      CpaPlanTier.plain => theme.colorScheme.onSurface,
    };

    Widget valueWidget;
    if (pill) {
      final pillBg = tier == CpaPlanTier.elite
          ? (isDark ? const Color(0xFF4C1D95) : const Color(0xFFEDE9FE))
          : (isDark ? const Color(0xFF5C4716) : const Color(0xFFFEF3C7));
      final pillBorder = tier == CpaPlanTier.elite
          ? (isDark ? const Color(0xFF8B5CF6) : const Color(0xFFA78BFA))
          : (isDark ? const Color(0xFFD4A12A) : const Color(0xFFF59E0B));
      final pillFg = tier == CpaPlanTier.elite
          ? (isDark ? const Color(0xFFE9D5FF) : const Color(0xFF5B21B6))
          : (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E));
      valueWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: pillBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: pillBorder.withValues(alpha: 0.7)),
        ),
        child: Text(
          value,
          style: theme.textTheme.labelSmall?.copyWith(
            color: pillFg,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    } else {
      valueWidget = Text(
        value,
        style: theme.textTheme.labelMedium?.copyWith(
          color: valueColor,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 5),
        valueWidget,
        if (secondary != null) ...[
          const SizedBox(width: 4),
          Text(
            secondary,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRemainingBar(
    BuildContext context, {
    required double? remainingPercent,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final trackColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.black.withValues(alpha: 0.08);
    final fillColor = remainingPercent == null
        ? Colors.transparent
        : remainingPercent >= 70
        ? _healthyGreen(theme)
        : remainingPercent >= 30
        ? _warningAmber(theme)
        : _dangerRed(theme);
    final clamped = remainingPercent == null
        ? 0.0
        : (remainingPercent / 100).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 6,
        width: double.infinity,
        color: trackColor,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: clamped),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) {
            if (value <= 0) return const SizedBox.shrink();
            return FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: value,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: fillColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactResetText(
    BuildContext context,
    DateTime target, {
    bool isUrgent = false,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final abs = _formatCompactDateTime(target);
    final rel = _formatRelativeInstant(l10n, target);
    final urgentColor = _urgentCoral(theme);
    return Text.rich(
      TextSpan(
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: [
          TextSpan(text: abs),
          TextSpan(
            text: ' · $rel',
            style: isUrgent
                ? TextStyle(color: urgentColor, fontWeight: FontWeight.w700)
                : null,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Formatting & Semantic Colors
  // ---------------------------------------------------------------------------

  Color _insetColor(ThemeData theme) => theme.brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.045)
      : Colors.black.withValues(alpha: 0.04);

  Color _healthyGreen(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFF10B981)
      : const Color(0xFF16A34A);

  Color _warningAmber(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFF59E0B)
      : const Color(0xFFD97706);

  Color _dangerRed(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFEF4444)
      : const Color(0xFFDC2626);

  Color _urgentCoral(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFF87171)
      : const Color(0xFFDC2626);

  String? _pickUrgentRowId(CpaQuotaInfo quota) {
    final nowMs = _now.millisecondsSinceEpoch;
    const hourMs = 3600 * 1000;
    String? bestId;
    int? bestMs;

    void consider(String id, DateTime? dt) {
      if (dt == null || id.isEmpty) return;
      final ms = dt.millisecondsSinceEpoch;
      final delta = ms - nowMs;
      if (delta <= 0 || delta >= hourMs) return;
      if (bestMs == null || ms < bestMs!) {
        bestMs = ms;
        bestId = id;
      }
    }

    for (final w in quota.windows) {
      consider(w.id, w.resetAt);
    }
    final credits = quota.codex?.resetCredits;
    if (credits != null) {
      for (var i = 0; i < credits.length; i++) {
        final c = credits[i];
        consider('credit:${c.id.isNotEmpty ? c.id : i}', c.expiresAt);
      }
    }
    return bestId;
  }

  String _formatCompactDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.month)}/${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  String _formatRelativeInstant(L10n l10n, DateTime target) {
    final deltaMs = target.millisecondsSinceEpoch - _now.millisecondsSinceEpoch;
    final isFuture = deltaMs >= 0;
    final absMs = deltaMs.abs();
    const minuteMs = 60 * 1000;
    const hourMs = 60 * minuteMs;
    const dayMs = 24 * hourMs;

    if (absMs >= dayMs) {
      final days = absMs ~/ dayMs;
      return isFuture ? l10n.cpaTimeInDays(days) : l10n.cpaTimeDaysAgo(days);
    }
    if (absMs >= hourMs) {
      final hours = absMs ~/ hourMs;
      return isFuture
          ? l10n.cpaTimeInHours(hours)
          : l10n.cpaTimeHoursAgo(hours);
    }
    final minutes = (absMs ~/ minuteMs).clamp(1, 59);
    return isFuture
        ? l10n.cpaTimeInMinutes(minutes)
        : l10n.cpaTimeMinutesAgo(minutes);
  }

  String _formatDurationShort(L10n l10n, Duration delta) {
    final totalMinutes = (delta.inSeconds / 60).floor().clamp(1, 1000000);
    final days = totalMinutes ~/ 1440;
    final hours = (totalMinutes % 1440) ~/ 60;
    final minutes = totalMinutes % 60;
    if (days > 0) return l10n.cpaDurationDaysHours(days, hours);
    if (hours > 0) return l10n.cpaDurationHoursMinutes(hours, minutes);
    return l10n.cpaDurationMinutesOnly(minutes);
  }

  String _localGmtLabel() {
    final offset = DateTime.now().timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final hours = offset.inHours.abs();
    final mins = offset.inMinutes.abs() % 60;
    return mins == 0
        ? 'GMT$sign$hours'
        : 'GMT$sign$hours:${mins.toString().padLeft(2, '0')}';
  }

  String _formatUsdCents(double cents) {
    return 'US\$${(cents / 100).toStringAsFixed(2)}';
  }

  String? _formatLastRefresh(BuildContext context, CpaAuthFile account) {
    if (account.lastRefresh.isEmpty) return null;
    return account.lastRefreshAt?.localizedTime(context) ?? account.lastRefresh;
  }

  String _providerKey(CpaAuthFile account) =>
      account.quotaProvider?.name ?? account.providerName.trim().toLowerCase();

  String _providerTitle(String provider) => switch (provider) {
    'codex' => 'Codex',
    'claude' => 'Claude',
    'kimi' => 'Kimi',
    'antigravity' => 'Antigravity',
    'xai' => 'xAI',
    _ => provider,
  };

  String _quotaWindowLabel(BuildContext context, String label) {
    final l10n = L10n.of(context);
    final normalized = label.trim().toLowerCase();
    if (normalized == '5-hour') return l10n.cpaQuotaWindowFiveHour;
    if (normalized == '7-day' || normalized == 'weekly') {
      return l10n.cpaQuotaWindowWeekly;
    }
    if (normalized == 'monthly' || normalized == '30-day') {
      return l10n.cpaQuotaWindowMonthly;
    }
    if (normalized == 'daily') {
      return l10n.cpaQuotaWindowDaily;
    }

    const weeklyPrefix = '7-day · ';
    if (normalized.startsWith(weeklyPrefix)) {
      return '${l10n.cpaQuotaWindowWeekly} · ${label.substring(weeklyPrefix.length)}';
    }

    const fiveHourPrefix = '5-hour · ';
    if (normalized.startsWith(fiveHourPrefix)) {
      return '${l10n.cpaQuotaWindowFiveHour} · ${label.substring(fiveHourPrefix.length)}';
    }

    if (normalized.endsWith(' · 5-hour')) {
      final prefix = label.substring(0, label.length - ' · 5-hour'.length);
      return '$prefix · ${l10n.cpaQuotaWindowFiveHour}';
    }
    if (normalized.endsWith(' · 7-day')) {
      final prefix = label.substring(0, label.length - ' · 7-day'.length);
      return '$prefix · ${l10n.cpaQuotaWindowWeekly}';
    }
    if (normalized.endsWith(' · monthly')) {
      final prefix = label.substring(0, label.length - ' · monthly'.length);
      return '$prefix · ${l10n.cpaQuotaWindowMonthly}';
    }

    return label;
  }

  String _formatWholeOrOneDecimal(double value) {
    final rounded = double.parse(value.toStringAsFixed(1));
    return rounded == rounded.roundToDouble()
        ? rounded.toInt().toString()
        : rounded.toString();
  }

  String _formatQuotaNumber(double? value) {
    if (value == null) return '-';
    final rounded = double.parse(value.toStringAsFixed(2));
    return rounded == rounded.roundToDouble()
        ? rounded.toInt().toString()
        : rounded.toString();
  }

  Widget _buildError(BuildContext context, CpaManagementError error) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        _horizontalPadding,
        12 + (GrokStyle.isActive ? GrokStyle.floatingHeaderExtent : 0),
        _horizontalPadding,
        24,
      ),
      children: [
        _buildErrorCard(context, error),
        _buildConnectionCard(context),
      ],
    );
  }

  Widget _buildErrorCard(
    BuildContext context,
    CpaManagementError error, {
    bool stale = false,
  }) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final message = switch (error) {
      CpaManagementError.invalidBaseUrl => l10n.cpaInvalidManagementUrl,
      CpaManagementError.unauthorized => l10n.cpaInvalidManagementKey,
      CpaManagementError.notFound => l10n.cpaManagementApiUnavailable,
      CpaManagementError.invalidResponse => l10n.cpaInvalidResponse,
      CpaManagementError.connection => l10n.cpaConnectionError,
      CpaManagementError.secureStorage => l10n.cpaSecureStorageError,
    };

    String? webDiagnostic;
    if (kIsWeb && error == CpaManagementError.connection) {
      final pageOrigin = Uri.base.origin;
      if (CpaManagementApi.isWebMixedContentBlocked(
        pageOrigin: pageOrigin,
        targetBaseUrl: _baseUrl,
      )) {
        webDiagnostic = l10n.cpaWebMixedContentWarning;
      } else if (CpaManagementApi.isRemoteWebPointingToLoopback(
        pageOrigin: pageOrigin,
        targetBaseUrl: _baseUrl,
      )) {
        webDiagnostic = l10n.cpaWebLoopbackHint;
      } else {
        webDiagnostic = l10n.cpaWebCorsDiagnostic;
      }
    }

    return _buildSurfaceCard(
      context,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 22,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (stale) ...[const SizedBox(height: 8), Text(l10n.cpaStaleData)],
            if (webDiagnostic != null) ...[
              const SizedBox(height: 10),
              Text(
                webDiagnostic,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _refresh,
                  icon: const Icon(Icons.refresh_outlined, size: 17),
                  label: Text(l10n.cpaRefresh),
                ),
                OutlinedButton.icon(
                  onPressed: _openManagementPage,
                  icon: const Icon(Icons.open_in_new_outlined, size: 17),
                  label: Text(l10n.cpaOpenManagementPage),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
