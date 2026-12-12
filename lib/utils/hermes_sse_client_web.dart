// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:http/http.dart' as http;

@JS('fetch')
external JSPromise<_JsResponse> _jsFetch(JSString url, JSObject init);

@JS('AbortController')
extension type _JsAbortController._(JSObject _) implements JSObject {
  external factory _JsAbortController();
  external JSObject get signal;
  external void abort();
}

extension type _JsResponse._(JSObject _) implements JSObject {
  external int get status;
  external String get statusText;
  external _JsHeaders get headers;
  external _JsReadableStream? get body;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _JsHeaders._(JSObject _) implements JSObject {
  external void forEach(JSFunction callback);
}

extension type _JsReadableStream._(JSObject _) implements JSObject {
  external _JsReadableStreamReader getReader();
}

extension type _JsReadableStreamReader._(JSObject _) implements JSObject {
  external JSPromise<_JsReadResult> read();
  external JSPromise<JSAny?> cancel();
}

extension type _JsReadResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSUint8Array? get value;
}

/// Creates a browser `fetch()`-backed HTTP client for incremental SSE streaming.
///
/// `package:http`'s default `BrowserClient` uses `XMLHttpRequest` and buffers
/// the entire response before resolving [http.Client.send], which causes
/// long-lived `text/event-stream` requests to hang until timeout.
http.Client createHermesSseClient() => _WebFetchSseClient();

class _WebFetchSseClient extends http.BaseClient {
  final Set<_JsAbortController> _abortControllers = {};
  final Set<_JsReadableStreamReader> _activeReaders = {};
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) {
      throw http.ClientException(
        'HTTP request failed. Client is already closed.',
        request.url,
      );
    }

    final abortController = _JsAbortController();
    _abortControllers.add(abortController);

    final jsHeaders = JSObject();
    request.headers.forEach((key, value) {
      jsHeaders[key] = value.toJS;
    });

    final init = JSObject();
    init['method'] = request.method.toJS;
    init['headers'] = jsHeaders;
    init['signal'] = abortController.signal;
    init['mode'] = 'cors'.toJS;
    init['cache'] = 'no-store'.toJS;

    if (request.method != 'GET' && request.method != 'HEAD') {
      final bodyBytes = await request.finalize().toBytes();
      if (bodyBytes.isNotEmpty) {
        init['body'] = bodyBytes.toJS;
      }
    } else {
      request.finalize();
    }

    final _JsResponse response;
    try {
      response = await _jsFetch(request.url.toString().toJS, init).toDart;
    } catch (error) {
      _abortControllers.remove(abortController);
      throw http.ClientException('$error', request.url);
    }

    final headers = <String, String>{};
    response.headers.forEach(
      ((JSString value, JSString key) {
        headers[key.toDart.toLowerCase()] = value.toDart;
      }).toJS,
    );

    final body = response.body;
    if (body == null) {
      _abortControllers.remove(abortController);
      try {
        final buffer = await response.arrayBuffer().toDart;
        final bytes = buffer.toDart.asUint8List();
        return http.StreamedResponse(
          bytes.isEmpty
              ? const Stream<List<int>>.empty()
              : Stream<List<int>>.value(bytes),
          response.status,
          contentLength: bytes.length,
          request: request,
          headers: headers,
          reasonPhrase: response.statusText,
        );
      } catch (error) {
        throw http.ClientException('$error', request.url);
      }
    }

    final reader = body.getReader();
    _activeReaders.add(reader);
    var cancelled = false;
    late final StreamController<List<int>> controller;

    void cleanup() {
      _activeReaders.remove(reader);
      _abortControllers.remove(abortController);
    }

    Future<void> pump() async {
      try {
        while (!cancelled && !_closed && !controller.isClosed) {
          final chunk = await reader.read().toDart;
          if (chunk.done) break;
          final value = chunk.value;
          if (value != null && !cancelled && !_closed && !controller.isClosed) {
            controller.add(value.toDart);
          }
        }
      } catch (error, stackTrace) {
        if (!cancelled && !_closed && !controller.isClosed) {
          controller.addError(
            http.ClientException('$error', request.url),
            stackTrace,
          );
        }
      } finally {
        cleanup();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }

    controller = StreamController<List<int>>(
      onListen: () {
        unawaited(pump());
      },
      onCancel: () {
        cancelled = true;
        cleanup();
        try {
          abortController.abort();
        } catch (_) {
          // Ignore already-aborted controller errors.
        }
        try {
          unawaited(reader.cancel().toDart.catchError((Object _) => null));
        } catch (_) {
          // Ignore already-closed reader errors.
        }
      },
    );

    return http.StreamedResponse(
      controller.stream,
      response.status,
      request: request,
      headers: headers,
      reasonPhrase: response.statusText,
    );
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    final controllers = _abortControllers.toList(growable: false);
    final readers = _activeReaders.toList(growable: false);
    _abortControllers.clear();
    _activeReaders.clear();
    for (final abortController in controllers) {
      try {
        abortController.abort();
      } catch (_) {
        // Ignore abort errors during shutdown.
      }
    }
    for (final reader in readers) {
      try {
        unawaited(reader.cancel().toDart.catchError((Object _) => null));
      } catch (_) {
        // Ignore cancel errors during shutdown.
      }
    }
    super.close();
  }
}
