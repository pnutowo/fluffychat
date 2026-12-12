// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:material_ui/material_ui.dart';

class EmptyPage extends StatelessWidget {
  static const double _width = 400;
  final bool isSettings;
  const EmptyPage({super.key, this.isSettings = false});
  @override
  Widget build(BuildContext context) {
    final width = min(MediaQuery.sizeOf(context).width, EmptyPage._width) / 2;
    final theme = Theme.of(context);
    final isGrok = GrokStyle.isActive;
    final logoColor = isGrok
        ? (theme.brightness == Brightness.light
              ? const Color(0xFFE5E5E7)
              : const Color(0xFF262628))
        : theme.colorScheme.surfaceContainerHigh;
    return Scaffold(
      backgroundColor: isGrok
          ? (isSettings ? theme.grokBackgroundColor : theme.chatRootColor)
          : null,
      // Add invisible appbar to make status bar on Android tablets bright.
      appBar: AppBar(
        automaticallyImplyLeading: false,
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      extendBodyBehindAppBar: true,
      body: Container(
        alignment: Alignment.center,
        child: Image.asset(
          'assets/logo/mini/logo_mono_mini.png',
          color: logoColor,
          width: width,
          height: width,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}
