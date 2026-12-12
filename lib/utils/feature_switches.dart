// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';

/// Bumped whenever one of the feature switches changes.
///
/// [AppSettings] reads its booleans straight from the store, so a page that
/// looks at one of them during `build` has no way to know that a switch on
/// another route changed. The feature switches page bumps this notifier and the
/// pages that show or hide rows listen to it.
final featureSwitchesRevision = ValueNotifier<int>(0);

void notifyFeatureSwitchesChanged() => featureSwitchesRevision.value++;
