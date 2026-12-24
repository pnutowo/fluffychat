// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/homeserver_endpoint_pool.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

// Refresh through the trusted endpoint pool before rotating the token.
Future<void> onSoftLogout(Client client) async {
  try {
    await HomeserverEndpointPoolStore.refreshSession(
      client,
      await AppSettings.init(),
    );
  } on MatrixException catch (_) {
    rethrow;
  } on IOException catch (_) {
    rethrow;
  } on http.ClientException catch (_) {
    rethrow;
  } on TimeoutException catch (_) {
    rethrow;
  } on SyncConnectionException catch (_) {
    rethrow;
  } on HomeserverEndpointPoolUnreachableException catch (_) {
    rethrow;
  } catch (e, s) {
    if (ErrorReporter.shouldIgnoreError(e)) {
      rethrow;
    }
    final context =
        FluffyChatApp.router.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      ErrorReporter(
        context,
        'Error on refresh access token!',
      ).onErrorCallback(e, s);
    }
    rethrow;
  }
}
