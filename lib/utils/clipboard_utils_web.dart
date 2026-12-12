// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';

import 'package:flutter/services.dart';

@JS('window.isSecureContext')
external bool? get _isSecureContext;

@JS('document')
external _JsDocument? get _document;

extension type _JsDocument._(JSObject _) implements JSObject {
  external _JsElement? get body;
  external _JsTextArea createElement(String tagName);
  external bool execCommand(String command);
}

extension type _JsElement._(JSObject _) implements JSObject {
  external void appendChild(_JsElement child);
  external void remove();
}

extension type _JsStyle._(JSObject _) implements JSObject {
  external set position(String v);
  external set top(String v);
  external set left(String v);
  external set opacity(String v);
  external set pointerEvents(String v);
}

extension type _JsTextArea._(JSObject _) implements _JsElement {
  external set value(String v);
  external set readOnly(bool v);
  external _JsStyle get style;
  external void focus();
  external void select();
  external void setSelectionRange(int start, int end);
}

/// Copies [text] to the clipboard on Web, working on both HTTPS/localhost
/// (`navigator.clipboard`) and non-secure LAN HTTP origins (`execCommand`
/// fallback via a hidden textarea).
Future<bool> copyTextToClipboard(String text) async {
  if (_isSecureContext == true) {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (_) {
      // Fall through to legacy textarea copy.
    }
  }
  return _copyViaHiddenTextarea(text);
}

/// Safely reads plain text from the browser clipboard. Returns `null` on
/// non-secure HTTP origins (where browsers block `navigator.clipboard.readText`)
/// or when permission is denied, without throwing.
Future<String?> readTextFromClipboard() async {
  if (_isSecureContext != true) return null;
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  } catch (_) {
    return null;
  }
}

bool _copyViaHiddenTextarea(String text) {
  final doc = _document;
  final body = doc?.body;
  if (doc == null || body == null) return false;
  final textarea = doc.createElement('textarea')
    ..value = text
    ..readOnly = true;
  textarea.style
    ..position = 'fixed'
    ..top = '0'
    ..left = '-9999px'
    ..opacity = '0'
    ..pointerEvents = 'none';
  body.appendChild(textarea);
  try {
    textarea.focus();
    textarea.select();
    textarea.setSelectionRange(0, text.length);
    return doc.execCommand('copy');
  } catch (_) {
    return false;
  } finally {
    textarea.remove();
  }
}
