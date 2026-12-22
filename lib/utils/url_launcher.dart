// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart' show IterableExtension;
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/user_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:punycode/punycode.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../widgets/adaptive_dialogs/public_room_dialog.dart';
import 'platform_infos.dart';

class UrlLauncher {
  /// The url to open.
  final String? url;

  /// The visible name in the GUI. For example the name of a markdown link
  /// which may differ from the actual url to open.
  final String? name;

  final BuildContext context;

  const UrlLauncher(this.context, this.url, [this.name]);

  Future<void> launchUrl() async {
    final l10n = L10n.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (url!.toLowerCase().startsWith(AppConfig.deepLinkPrefix) ||
        url!.toLowerCase().startsWith(AppConfig.inviteLinkPrefix) ||
        {'#', '@', '!', '+', '\$'}.contains(url![0]) ||
        url!.toLowerCase().startsWith(AppConfig.schemePrefix)) {
      return openMatrixToUrl();
    }
    final uri = Uri.tryParse(url!);
    if (uri == null) {
      // we can't open this thing
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(l10n.cantOpenUri(url!))),
      );
      return;
    }

    final isHttpUrl = {'https', 'http'}.contains(uri.scheme.toLowerCase());
    if (!GrokStyle.isActive && name != null && url != name) {
      // If there is a name which differs from the url, we need to make sure
      // that the user can see the actual url before opening the browser.
      final consent = await showOkCancelAlertDialog(
        context: context,
        title: l10n.openLinkInBrowser,
        message: url,
        okLabel: l10n.open,
        cancelLabel: l10n.cancel,
      );
      if (consent != OkCancelResult.ok) return;
    }

    if (!isHttpUrl) {
      // just launch non-https / non-http uris directly

      // we need to transmute geo URIs on every platform
      if (uri.scheme == 'geo') {
        final latlong = uri.path
            .split(';')
            .first
            .split(',')
            .map(double.tryParse)
            .toList();
        if (latlong.length == 2 &&
            latlong.first != null &&
            latlong.last != null) {
          if (PlatformInfos.isIOS) {
            // iOS is great at not following standards, so we need to transmute the geo URI
            // to an apple maps thingy
            // https://developer.apple.com/library/archive/featuredarticles/iPhoneURLScheme_Reference/MapLinks/MapLinks.html
            final ll = '${latlong.first},${latlong.last}';
            launchUrlString('https://maps.apple.com/?q=$ll&sll=$ll');
          } else if (PlatformInfos.isAndroid) {
            // Google Maps ignores the coordinates in the path of geo URIs and
            // only shows a pin for the q parameter. The label prevents it from
            // snapping to the nearest place.
            final ll = '${latlong.first},${latlong.last}';
            final label = Uri.encodeComponent(l10n.sharedLocation);
            launchUrlString('geo:$ll?q=$ll($label)');
          } else {
            // transmute geo URIs on desktop to openstreetmap links, as those usually can't handle
            // geo URIs
            launchUrlString(
              'https://www.openstreetmap.org/?mlat=${latlong.first}&mlon=${latlong.last}#map=16/${latlong.first}/${latlong.last}',
            );
          }
          return;
        }
      }
      launchUrlString(url!);
      return;
    }
    if (uri.host.isEmpty) {
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(l10n.cantOpenUri(url!))),
      );
      return;
    }

    if (GrokStyle.isActive) {
      if (!context.mounted) return;
      final confirmed = await showGrokExternalLinkSheet(
        context,
        rawUrl: url!,
        uri: uri,
        displayName: (name != null && name != url) ? name : null,
      );
      if (confirmed != true) return;
    }
    // okay, we have either an http or an https URI.
    // As some platforms have issues with opening unicode URLs, we are going to help
    // them out by punycode-encoding them for them ourself.
    final newHost = uri.host
        .split('.')
        .map((hostPartEncoded) {
          final hostPart = Uri.decodeComponent(hostPartEncoded);
          final hostPartPunycode = punycodeEncode(hostPart);
          return hostPartPunycode != '$hostPart-'
              ? 'xn--$hostPartPunycode'
              : hostPart;
        })
        .join('.');
    // Force LaunchMode.externalApplication, otherwise url_launcher will default
    // to opening links in a webview on mobile platforms.
    launchUrlString(
      uri.replace(host: newHost).toString(),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> openMatrixToUrl() async {
    final matrix = Matrix.of(context);
    final url = this.url!.replaceFirst(
      AppConfig.deepLinkPrefix,
      AppConfig.inviteLinkPrefix,
    );

    // The identifier might be a matrix.to url and needs escaping. Or, it might have multiple
    // identifiers (room id & event id), or it might also have a query part.
    // All this needs parsing.
    final identityParts =
        url.parseIdentifierIntoParts() ??
        Uri.tryParse(url)?.host.parseIdentifierIntoParts() ??
        Uri.tryParse(url)?.pathSegments
            .lastWhereOrNull((_) => true)
            ?.parseIdentifierIntoParts();
    if (identityParts == null) {
      return; // no match, nothing to do
    }
    if (identityParts.primaryIdentifier.sigil == '#' ||
        identityParts.primaryIdentifier.sigil == '!') {
      // we got a room! Let's open that one
      final roomIdOrAlias = identityParts.primaryIdentifier;
      final event = identityParts.secondaryIdentifier;
      var room =
          matrix.client.getRoomByAlias(RoomAlias(roomIdOrAlias)) ??
          matrix.client.getRoomById(RoomId(roomIdOrAlias));
      String? roomId = room?.id;
      // we make the servers a set and later on convert to a list, so that we can easily
      // deduplicate servers added via alias lookup and query parameter
      final servers = <String>{};
      if (room == null && roomIdOrAlias.sigil == '#') {
        // we were unable to find the room locally...so resolve it
        final response = await showFutureLoadingDialog(
          context: context,
          future: () =>
              matrix.client.getRoomIdByAlias(RoomAlias(roomIdOrAlias)),
        );
        final result = response.result;
        if (result != null) {
          roomId = result.roomId;
          servers.addAll(result.servers!);
          room = matrix.client.getRoomById(RoomId(roomId!));
        }
      }
      servers.addAll(identityParts.via);
      if (!context.mounted) return;
      if (room != null) {
        if (room.isSpace) {
          context.go('/rooms?spaceId=${room.id}');

          return;
        }
        // we have the room, so....just open it
        if (event != null) {
          context.go(
            '/${Uri(pathSegments: ['rooms', room.id], queryParameters: {'event': event})}',
          );
        } else {
          context.go('/rooms/${room.id}');
        }
        return;
      } else {
        if (!context.mounted) return;
        await showAdaptiveDialog(
          context: context,
          barrierDismissible: true,
          builder: (c) =>
              PublicRoomDialog(roomAlias: identityParts.primaryIdentifier),
        );
      }
      if (roomIdOrAlias.sigil == '!') {
        if (!context.mounted) return;
        if (await showOkCancelAlertDialog(
              useRootNavigator: false,
              context: context,
              title: 'Join room $roomIdOrAlias',
            ) ==
            OkCancelResult.ok) {
          roomId = roomIdOrAlias;
          if (!context.mounted) return;
          final response = await showFutureLoadingDialog(
            context: context,
            future: () => matrix.client.joinRoom(
              roomIdOrAlias,
              via: servers.isNotEmpty ? servers.toList() : null,
            ),
          );
          if (response.error != null) return;
          if (!context.mounted) return;
          // wait for two seconds so that it probably came down /sync
          await showFutureLoadingDialog(
            context: context,
            future: () => Future.delayed(const Duration(seconds: 2)),
          );
          if (!context.mounted) return;
          if (event != null) {
            context.go(
              Uri(
                pathSegments: ['rooms', response.result!],
                queryParameters: {'event': event},
              ).toString(),
            );
          } else {
            context.go('/rooms/${response.result!}');
          }
        }
      }
    } else if (identityParts.primaryIdentifier.sigil == '@') {
      final userId = identityParts.primaryIdentifier;
      var noProfileWarning = false;
      final profileResult = await showFutureLoadingDialog(
        context: context,
        future: () =>
            matrix.client.getProfileFromUserId(UserId(userId)).catchError((_) {
              noProfileWarning = true;
              return Profile(userId: UserId(userId));
            }),
      );
      if (!context.mounted) return;
      await UserDialog.show(
        context: context,
        profile: profileResult.result!,
        noProfileWarning: noProfileWarning,
      );
    }
  }
}

/// Grok-style external link confirmation sheet with site favicon badge,
/// plain-HTTP security warning, selectable URL preview, and Copy / Open actions.
Future<bool?> showGrokExternalLinkSheet(
  BuildContext context, {
  required String rawUrl,
  required Uri uri,
  String? displayName,
}) {
  final l10n = L10n.of(context);
  final host = uri.host;
  final isPlainHttp = uri.scheme.toLowerCase() == 'http';
  final isZh =
      Localizations.localeOf(context).languageCode.toLowerCase() == 'zh';

  return showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(GrokStyle.actionSheetRadius),
      ),
    ),
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final hostSubtitle = isPlainHttp
          ? (isZh ? '$host · 非加密 HTTP 连接' : '$host · Unencrypted HTTP')
          : host;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: GrokStyle.actionSheetHandleWidth,
                height: GrokStyle.actionSheetHandleHeight,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(90),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _GrokSiteFaviconBadge(host: host, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.openLinkInBrowser,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hostSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isPlainHttp
                              ? const Color(0xFFF59E0B)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (displayName != null && displayName.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                displayName.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withAlpha(110),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.dividerColor.withAlpha(110),
                ),
              ),
              child: SelectableText(
                rawUrl,
                maxLines: 4,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'RobotoMono',
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      copyTextToClipboard(rawUrl);
                      Navigator.of(ctx).pop(false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n.copiedToClipboard),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(l10n.copy),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(l10n.open),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _GrokSiteFaviconBadge extends StatelessWidget {
  final String host;
  final double size;

  const _GrokSiteFaviconBadge({required this.host, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final lower = host.toLowerCase();
    final radius = BorderRadius.circular(size * 0.28);
    if (lower.contains('youtube.com') || lower.contains('youtu.be')) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFFF0033),
          borderRadius: radius,
        ),
        child: Icon(
          Icons.play_arrow_rounded,
          size: size * 0.72,
          color: Colors.white,
        ),
      );
    }
    if (lower == 'x.com' ||
        lower.endsWith('.x.com') ||
        lower.contains('twitter.com')) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: radius,
        ),
        alignment: Alignment.center,
        child: Text(
          '𝕏',
          style: TextStyle(
            color: Colors.black,
            fontSize: size * 0.64,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      );
    }
    if (lower.contains('github.com')) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF24292F),
          borderRadius: radius,
        ),
        child: Icon(
          Icons.code_rounded,
          size: size * 0.66,
          color: Colors.white,
        ),
      );
    }

    final fallbackIcon = Icon(
      Icons.public_rounded,
      size: size * 0.66,
      color: const Color(0xFF1F2328),
    );
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        width: size,
        height: size,
        color: Colors.white,
        alignment: Alignment.center,
        child: kIsWeb
            ? fallbackIcon
            : Image.network(
                'https://$host/favicon.ico',
                width: size * 0.78,
                height: size * 0.78,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => fallbackIcon,
              ),
      ),
    );
  }
}
