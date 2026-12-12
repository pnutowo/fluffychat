// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/clipboard_utils.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../widgets/matrix.dart';
import 'settings_homeserver.dart';

class SettingsHomeserverView extends StatelessWidget {
  final SettingsHomeserverController controller;

  const SettingsHomeserverView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final client = Matrix.of(context).client;

    final isGrok = GrokStyle.isActive;
    final supportInfoFuture = FutureBuilder(
      future: controller.supportInfoFuture,
      builder: (context, snapshot) {
        final error = snapshot.error;
        final data = snapshot.data;
        if (error != null) {
          return ListTile(
            leading: const Icon(Icons.error_outlined),
            title: Text(
              error.toLocalizedString(
                context,
                ExceptionContext.checkServerSupportInfo,
              ),
              style: const TextStyle(fontSize: 14),
            ),
          );
        }
        if (data == null) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          );
        }
        final supportPage = data.supportPage;
        final contacts = data.contacts;
        if (supportPage == null && contacts == null) {
          return ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(
              L10n.of(context).noContactInformationProvided,
              style: const TextStyle(fontSize: 14),
            ),
          );
        }
        return Column(
          mainAxisSize: .min,
          children: [
            if (supportPage != null)
              ListTile(
                title: Text(L10n.of(context).supportPage),
                subtitle: Text(supportPage.toString()),
              ),
            if (contacts != null)
              ...contacts.map((contact) {
                return ListTile(
                  title: Text(contact.role.localizedString(L10n.of(context))),
                  subtitle: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (contact.emailAddress != null)
                        TextButton(
                          onPressed: () => launchUrlString(
                            'mailto:${contact.emailAddress!}',
                          ),
                          child: Text(contact.emailAddress!),
                        ),
                      if (contact.matrixId != null)
                        TextButton(
                          onPressed: () async {
                            await copyTextToClipboard(contact.matrixId!);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  L10n.of(context).copiedToClipboard,
                                ),
                              ),
                            );
                          },
                          child: Text(contact.matrixId!),
                        ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
    final serverInfoFuture = FutureBuilder(
      future: controller.serverInfoFuture,
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error != null) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: .center,
              children: [
                Icon(Icons.error_outlined, color: theme.colorScheme.error),
                const SizedBox(height: 12),
                Text(
                  error.toLocalizedString(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          );
        }
        return Column(
          mainAxisSize: .min,
          children: [
            ListTile(
              title: Text(L10n.of(context).name),
              subtitle: Text(data.name),
            ),
            ListTile(
              title: Text(L10n.of(context).version),
              subtitle: Text(data.version),
            ),
            if (data.federationBaseUrl != null)
              ListTile(
                title: Text(L10n.of(context).federationBaseUrl),
                subtitle: Linkify(
                  text: data.federationBaseUrl.toString(),
                  style: TextStyle(color: theme.colorScheme.onSurface),
                  textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                  options: const LinkifyOptions(humanize: false),
                  linkStyle: TextStyle(
                    color: theme.colorScheme.primary,
                    decorationColor: theme.colorScheme.primary,
                  ),
                  onOpen: (link) => launchUrlString(link.url),
                ),
              ),
          ],
        );
      },
    );
    final wellKnownFuture = FutureBuilder(
      future: controller.wellKnownFuture,
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error != null) {
          final errorWidget = Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: .center,
              children: [
                Icon(Icons.error_outlined, color: theme.colorScheme.error),
                const SizedBox(height: 12),
                Text(
                  error.toLocalizedString(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ),
          );
          return isGrok ? GrokCard(children: [errorWidget]) : errorWidget;
        }
        final wellKnown = snapshot.data;
        if (wellKnown == null) {
          const loading = Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          );
          return isGrok
              ? const Padding(padding: EdgeInsets.only(top: 16), child: loading)
              : loading;
        }
        final identityServer = wellKnown.mIdentityServer;
        final rows = <Widget>[
          ListTile(
            title: Text(L10n.of(context).baseUrl),
            subtitle: Linkify(
              text: wellKnown.mHomeserver.baseUrl.toString(),
              style: TextStyle(color: theme.colorScheme.onSurface),
              textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
              options: const LinkifyOptions(humanize: false),
              linkStyle: TextStyle(
                color: theme.colorScheme.primary,
                decorationColor: theme.colorScheme.primary,
              ),
              onOpen: (link) => launchUrlString(link.url),
            ),
          ),
          if (identityServer != null)
            ListTile(
              title: Text(L10n.of(context).identityServer),
              subtitle: Linkify(
                text: identityServer.baseUrl.toString(),
                style: TextStyle(color: theme.colorScheme.onSurface),
                textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                options: const LinkifyOptions(humanize: false),
                linkStyle: TextStyle(
                  color: theme.colorScheme.primary,
                  decorationColor: theme.colorScheme.primary,
                ),
                onOpen: (link) => launchUrlString(link.url),
              ),
            ),
          ...wellKnown.additionalProperties.entries.map(
            (entry) => ListTile(
              title: Text(entry.key),
              subtitle: Material(
                borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                color: theme.colorScheme.surfaceContainer,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  scrollDirection: Axis.horizontal,
                  child: Text(
                    const JsonEncoder.withIndent('    ').convert(entry.value),
                    style: TextStyle(color: theme.colorScheme.onSurface),
                  ),
                ),
              ),
            ),
          ),
        ];
        if (isGrok) {
          return Column(
            mainAxisSize: .min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GrokSection(title: L10n.of(context).clientWellKnownInformation),
              GrokCard(children: rows),
            ],
          );
        }
        return Column(
          mainAxisSize: .min,
          children: [
            GrokSection(title: L10n.of(context).clientWellKnownInformation),
            ...rows,
          ],
        );
      },
    );

    return GrokPage(
      title: L10n.of(
        context,
      ).aboutHomeserver(client.userID?.domain ?? 'Homeserver'),
      scrollBehindHeader: true,
      body: MaxWidthBody(
        scrollBehindGrokHeader: true,
        withScrolling: true,
        child: SelectionArea(
          child: isGrok
              ? ListTileTheme(
                  data: ListTileThemeData(
                    contentPadding: const EdgeInsetsDirectional.symmetric(
                      horizontal: GrokStyle.rowPadding,
                    ),
                    minTileHeight: GrokStyle.rowMinHeight,
                    horizontalTitleGap: GrokStyle.gap,
                    minLeadingWidth: GrokStyle.iconSize,
                    iconColor: theme.headerIconColor,
                    titleTextStyle:
                        (theme.textTheme.bodyLarge ?? const TextStyle())
                            .copyWith(
                              fontSize: 16,
                              color: theme.colorScheme.onSurface,
                            ),
                    subtitleTextStyle:
                        (theme.textTheme.bodySmall ?? const TextStyle())
                            .copyWith(
                              fontSize: 13,
                              color: theme.grokSubtitleColor,
                            ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GrokSection(
                        title: L10n.of(context).serverInformation,
                        topPadding: 0,
                      ),
                      GrokCard(children: [supportInfoFuture, serverInfoFuture]),
                      wellKnownFuture,
                      const SizedBox(height: GrokStyle.listBottomInset),
                    ],
                  ),
                )
              : GrokColumn(
                  children: [
                    GrokSection(title: L10n.of(context).serverInformation),
                    supportInfoFuture,
                    serverInfoFuture,
                    Divider(color: theme.dividerColor),
                    wellKnownFuture,
                  ],
                ),
        ),
      ),
    );
  }
}

extension on Role {
  String localizedString(L10n l10n) {
    switch (this) {
      case Role.mRoleAdmin:
        return l10n.contactServerAdmin;
      case Role.mRoleSecurity:
        return l10n.contactServerSecurity;
    }
  }
}
