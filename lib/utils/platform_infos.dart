// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../config/app_config.dart';

abstract class PlatformInfos {
  static bool get isWeb => kIsWeb;
  static bool get isLinux => !kIsWeb && Platform.isLinux;
  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isMacOS => !kIsWeb && Platform.isMacOS;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool get isCupertinoStyle => isIOS || isMacOS;

  static bool get isMobile => isAndroid || isIOS;

  /// For desktops which don't support ChachedNetworkImage yet
  static bool get isBetaDesktop => isWindows || isLinux;

  static bool get isDesktop => isLinux || isWindows || isMacOS;

  static bool get usesTouchscreen => !isMobile;

  static bool get supportsVideoPlayer =>
      !PlatformInfos.isWindows && !PlatformInfos.isLinux;

  static bool get supportsCustomImageResizer =>
      PlatformInfos.isWeb || PlatformInfos.isMobile;

  /// Web could also record in theory but currently creates broken opus
  static bool get platformCanRecord => (isMobile || isMacOS);

  static bool get supportsAppLock => (isMobile || isMacOS);

  /// In a snap without the password-manager-service plug connected, any
  /// libsecret call aborts the whole process with an uncaught C++ exception.
  static final bool canUseSecureStorage = () {
    if (!isLinux || !Platform.environment.containsKey('SNAP')) return true;
    try {
      // Exit code 1 means "not connected", anything else keeps the old behavior.
      return Process.runSync('snapctl', [
            'is-connected',
            'password-manager-service',
          ]).exitCode !=
          1;
    } catch (_) {
      return true;
    }
  }();

  static String get appDisplayName =>
      '${AppSettings.applicationName.value} ${isWeb ? 'web' : Platform.operatingSystem}${kReleaseMode ? '' : 'Debug'}';

  // Keep the local client namespace independent from the device display name.
  static String get deviceDisplayName =>
      'FluffyChat fork ${isWeb ? 'web' : Platform.operatingSystem}${kReleaseMode ? '' : 'Debug'}';

  static Future<String> getVersion() async {
    var version = kIsWeb ? 'Web' : 'Unknown';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    return version;
  }

  static Future<void> copyRecentLogs(
    BuildContext context, {
    int maxLines = 120,
  }) async {
    final l10n = L10n.of(context);
    final events = Logs().outputEvents;
    final tail = events.length > maxLines
        ? events.sublist(events.length - maxLines)
        : events;
    final buffer = StringBuffer();
    for (final event in tail) {
      final level = event.level.toString().split('.').last.toUpperCase();
      buffer.write('# [$level] ${event.title}');
      if (event.exception != null) {
        buffer.write(' - ${event.exception}');
      }
      if (event.stackTrace != null) {
        buffer.write('\n${event.stackTrace}');
      }
      buffer.writeln();
    }
    await copyTextToClipboard(buffer.toString().trim());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          showCloseIcon: true,
          content: Text(l10n.copiedToClipboard),
        ),
      );
  }

  static Future<void> showDialog(BuildContext context) async {
    final l10n = L10n.of(context);
    final version = await PlatformInfos.getVersion();
    if (!context.mounted) return;
    if (GrokStyle.isActive) {
      final theme = Theme.of(context);
      await showAdaptiveBottomSheet<void>(
        context: context,
        builder: (sheetContext) => GrokSheet(
          title: l10n.about,
          onClose: () => Navigator.of(sheetContext).pop(),
          body: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Builder(
                    builder: (context) {
                      final compact = MediaQuery.sizeOf(context).height < 540;
                      final logo = ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          './assets/logo/mini/logo_mini.png',
                          width: 64,
                          height: 64,
                        ),
                      );
                      final details = Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: compact
                            ? CrossAxisAlignment.start
                            : CrossAxisAlignment.center,
                        children: [
                          Text(
                            AppSettings.applicationName.value,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.versionWithNumber(version),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.grokSubtitleColor,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      );
                      if (compact) {
                        return Row(
                          spacing: 16,
                          children: [
                            logo,
                            Expanded(child: details),
                          ],
                        );
                      }
                      return Column(spacing: 12, children: [logo, details]);
                    },
                  ),
                ),
                GrokCard(
                  muted: true,
                  children: [
                    GrokRow(
                      icon: Icons.article_outlined,
                      title: l10n.logs,
                      chevron: true,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        context.go('/logs');
                      },
                    ),
                    GrokRow(
                      icon: Icons.copy_outlined,
                      title: l10n.copyRecentLogs,
                      chevron: false,
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await copyRecentLogs(context);
                      },
                    ),
                    GrokRow(
                      icon: Icons.tune_outlined,
                      title: l10n.advancedConfigs,
                      chevron: true,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        context.go('/configs');
                      },
                    ),
                    GrokRow(
                      icon: Icons.code_outlined,
                      title: l10n.sourceCode,
                      chevron: false,
                      trailing: Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: theme.grokSubtitleColor,
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        launchUrlString(AppConfig.sourceCodeUrl);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    showAboutDialog(
      context: context,
      children: [
        Text(l10n.versionWithNumber(version)),
        TextButton.icon(
          onPressed: () => launchUrlString(AppConfig.sourceCodeUrl),
          icon: const Icon(Icons.source_outlined),
          label: Text(l10n.sourceCode),
        ),
        Builder(
          builder: (innerContext) {
            return TextButton.icon(
              onPressed: () {
                context.go('/logs');
                Navigator.of(innerContext).pop();
              },
              icon: const Icon(Icons.list_outlined),
              label: Text(l10n.logs),
            );
          },
        ),
        Builder(
          builder: (innerContext) {
            return TextButton.icon(
              onPressed: () {
                context.go('/configs');
                Navigator.of(innerContext).pop();
              },
              icon: const Icon(Icons.settings_applications_outlined),
              label: Text(l10n.advancedConfigs),
            );
          },
        ),
      ],
      applicationIcon: ClipRRect(
        borderRadius: BorderRadius.circular(64),
        child: Image.asset(
          './assets/logo/mini/logo_mini.png',
          width: 64,
          height: 64,
        ),
      ),
      applicationName: AppSettings.applicationName.value,
    );
  }
}
