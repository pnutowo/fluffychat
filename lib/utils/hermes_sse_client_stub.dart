// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:http/http.dart' as http;

/// Creates an HTTP client capable of incremental SSE streaming.
///
/// On native platforms [http.Client] already streams response chunks as they
/// arrive.
http.Client createHermesSseClient() => http.Client();
