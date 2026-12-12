// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';

/// Visual style of the chat timeline.
///
/// The tokens that differ between the two styles live on
/// `BubbleColorTheme` and on [FluffyThemes]; messages, the composer and the
/// style preview all read them, so switching the style here is enough to
/// repaint the whole chat surface.
enum MessageStyle {
  /// Large radius cards: incoming messages become full-width cards and own
  /// messages large rounded bubbles, following the Grok chat design.
  grok,

  /// The original FluffyChat look: compact bubbles with a small hard corner
  /// on the grouping side.
  classic;

  static MessageStyle get current {
    final raw = AppSettings.messageStyle.value;
    return MessageStyle.values.firstWhere(
      (style) => style.name == raw,
      orElse: () => MessageStyle.grok,
    );
  }

  bool get isGrok => this == MessageStyle.grok;

  Future<void> save() => AppSettings.messageStyle.setItem(name);
}
