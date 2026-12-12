// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

abstract final class PersistentErrorLog {
  // Each stream retains two segments: 48 MiB for the app and 2 MiB for
  // notification actions handled by the separate background engine.
  static const _appSegmentLimit = 24 * 1024 * 1024;
  static const _notificationSegmentLimit = 1024 * 1024;
  static const exportName = 'fluffychat-errors.jsonl';
  static const _enabledKey = 'chat.fluffy.persistent_error_logs';
  static final _lock = Lock();
  static final _preferences = SharedPreferencesAsync();
  static final _httpStatus = RegExp(r'\b(?:HTTP |status=)([1-5]\d{2})\b');
  static Future<Directory?>? _directory;
  static Future<bool>? _enabled;

  // The notification engine uses a separate file so it can append while the
  // main engine is starting or exporting logs.
  static const _foregroundFile = 'errors.jsonl';
  static const _backgroundFile = 'notification-errors.jsonl';

  static void install({bool background = false}) {
    if (kIsWeb || _directory != null) return;
    _directory = _openDirectory();
    if (!background) _enabled = _readEnabled();
    final fileName = background ? _backgroundFile : _foregroundFile;
    final logs = Logs();
    final previous = logs.onLog;
    logs.onLog = (event) {
      if (event.level.index <= Level.warning.index) {
        final stack = (event.stackTrace ?? StackTrace.current).toString();
        final exception = event.exception;
        final matrixException = exception is MatrixException ? exception : null;
        final status =
            matrixException?.response?.statusCode ??
            int.tryParse(_httpStatus.firstMatch(event.title)?.group(1) ?? '');
        // Titles and exception messages can contain Matrix payloads or secrets.
        final entry = jsonEncode({
          'time': DateTime.now().toUtc().toIso8601String(),
          'level': event.level.name,
          'source': background ? 'notification' : 'app',
          if (exception != null) 'exception': exception.runtimeType.toString(),
          if (matrixException != null)
            'matrixError': matrixException.error.name,
          if (status != null) 'httpStatus': status,
          'stack': stack.length > 6000 ? stack.substring(0, 6000) : stack,
        });
        unawaited(
          _lock.synchronized(() => _append(fileName, entry, background)),
        );
      }
      previous?.call(event);
    };
  }

  static Future<bool> get enabled async => await _enabled ?? false;

  static Future<void> setEnabled(bool value) => _lock.synchronized(() async {
    await _preferences.setBool(_enabledKey, value);
    _enabled = Future.value(value);
  });

  static Future<bool> _readEnabled() async {
    try {
      return await _preferences.getBool(_enabledKey) ?? true;
    } catch (error) {
      debugPrint('Unable to read error log setting (${error.runtimeType})');
      return false;
    }
  }

  static Future<Directory?> _openDirectory() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (error) {
      debugPrint('Unable to open error log directory (${error.runtimeType})');
      return null;
    }
  }

  static Future<void> _append(
    String fileName,
    String entry,
    bool background,
  ) async {
    try {
      if (!(background ? await _readEnabled() : await enabled)) return;
      final directory = await _directory;
      if (directory == null) return;
      final file = File(path.join(directory.path, fileName));
      final bytes = utf8.encode('$entry\n');
      final segmentLimit = background
          ? _notificationSegmentLimit
          : _appSegmentLimit;
      if (await file.exists() &&
          await file.length() + bytes.length > segmentLimit) {
        await file.rename('${file.path}.previous');
      }
      await file.writeAsBytes(bytes, mode: FileMode.append, flush: true);
    } catch (error) {
      // Going through Logs here would try to write the same error again.
      debugPrint('Unable to persist error log (${error.runtimeType})');
    }
  }

  static Future<void> flush() => _lock.synchronized(() {});

  static Future<File?> createExport() => _lock.synchronized(() async {
    final directory = await _directory;
    if (directory == null) throw StateError('Error log storage is unavailable');
    final temporary = await getTemporaryDirectory();
    final export = File(path.join(temporary.path, exportName));
    try {
      final output = await export.open(mode: FileMode.write);
      try {
        for (final name in [_foregroundFile, _backgroundFile]) {
          for (final suffix in ['.previous', '']) {
            final file = File(path.join(directory.path, '$name$suffix'));
            await _copySegment(file, output);
          }
        }
      } finally {
        await output.close();
      }
      if (await export.length() > 0) return export;
      await export.delete();
      return null;
    } catch (_) {
      if (await export.exists()) await export.delete();
      rethrow;
    }
  });

  static Future<void> _copySegment(File file, RandomAccessFile output) async {
    final RandomAccessFile input;
    try {
      input = await file.open();
    } on PathNotFoundException {
      // The segment may not exist yet or may rotate during export.
      return;
    }
    try {
      var remaining = await input.length();
      int? lastByte;
      while (remaining > 0) {
        final bytes = await input.read(min(remaining, 64 * 1024));
        if (bytes.isEmpty) break;
        await output.writeFrom(bytes);
        remaining -= bytes.length;
        lastByte = bytes.last;
      }
      if (lastByte != null && lastByte != 10) await output.writeByte(10);
    } finally {
      await input.close();
    }
  }
}
