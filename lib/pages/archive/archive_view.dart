// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/archive/archive.dart';
import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ArchiveView extends StatelessWidget {
  final ArchiveController controller;

  const ArchiveView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ArchivedRoom>>(
      future: controller.getArchive(context),
      builder: (BuildContext context, snapshot) => GrokPage(
        title: L10n.of(context).archive,
        classicBareAppBar: true,
        classicLeading: const Center(child: BackButton()),
        scrollBehindHeader:
            !snapshot.hasError &&
            snapshot.hasData &&
            controller.archive.isNotEmpty,
        actions: [
          if (snapshot.data?.isNotEmpty ?? false)
            if (GrokStyle.isActive)
              GrokHeaderAction(
                icon: Icons.cleaning_services_outlined,
                tooltip: L10n.of(context).clearArchive,
                onTap: controller.forgetAllAction,
              )
            else
              Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton.icon(
                  onPressed: controller.forgetAllAction,
                  icon: const Icon(Icons.cleaning_services_outlined),
                  label: Text(L10n.of(context).clearArchive),
                ),
              ),
        ],
        body: MaxWidthBody(
          withScrolling: false,
          child: Builder(
            builder: (BuildContext context) {
              if (snapshot.hasError) {
                return GrokEmptyState(
                  icon: Icons.error_outline,
                  title: L10n.of(context).oopsSomethingWentWrong,
                );
              }
              if (!snapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                );
              }
              if (controller.archive.isEmpty) {
                return GrokEmptyState(
                  icon: Icons.archive_outlined,
                  title: L10n.of(context).nothingFound,
                );
              }
              return ListView.builder(
                padding: GrokStyle.isActive
                    ? const EdgeInsets.only(top: GrokStyle.floatingHeaderExtent)
                    : null,
                itemCount: controller.archive.length,
                itemBuilder: (BuildContext context, int i) => ChatListItem(
                  controller.archive[i].room,
                  onForget: () => controller.forgetRoomAction(i),
                  onTap: () => context.go(
                    '/rooms/archive/${controller.archive[i].room.id}',
                    extra: controller.archive[i].timeline,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
