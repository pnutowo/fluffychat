// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math' show min;
import 'dart:typed_data';
import 'dart:ui';

import 'package:matrix/matrix.dart';

extension ClientDownloadContentExtension on Client {
  Future<Uint8List> downloadMxcCached(
    Uri mxc, {
    num? width,
    num? height,
    bool isThumbnail = false,
    bool? animated,
    ThumbnailMethod? thumbnailMethod,
    bool rounded = false,
  }) async {
    // To stay compatible with previous storeKeys while isolating circular
    // notification renders from rectangular in-app thumbnails:
    final baseCacheKey = isThumbnail
        // ignore: deprecated_member_use
        ? mxc.getThumbnail(
            this,
            width: width,
            height: height,
            animated: animated,
            method: thumbnailMethod,
          )
        : mxc;
    final cacheKey = rounded
        ? baseCacheKey.replace(fragment: 'rounded_hq_v2')
        : baseCacheKey;

    final cachedData = await database.getFile(cacheKey);
    if (cachedData != null) return cachedData;

    Uint8List? imageData = rounded ? await database.getFile(baseCacheKey) : null;
    if (imageData == null) {
      final httpUri = isThumbnail
          ? await mxc.getThumbnailUri(
              this,
              width: width,
              height: height,
              animated: animated,
              method: thumbnailMethod,
            )
          : await mxc.getDownloadUri(this);

      final response = await httpClient.get(
        httpUri,
        headers: accessToken == null
            ? null
            : {'authorization': 'Bearer $accessToken'},
      );
      if (response.statusCode != 200) {
        unexpectedResponse(response, response.bodyBytes);
      }
      imageData = response.bodyBytes;
      if (rounded) {
        await database.storeFile(baseCacheKey, imageData, 0);
      }
    }

    if (rounded) {
      imageData = await renderCircularAvatarPng(
        imageData,
        min(width ?? 64, height ?? 64).round(),
      );
    }

    await database.storeFile(cacheKey, imageData, 0);

    return imageData;
  }
}

Rect _centerSquareCropRect(int width, int height) {
  final side = min(width, height).toDouble();
  final left = (width - side) / 2;
  final top = (height - side) / 2;
  return Rect.fromLTWH(left, top, side, side);
}

/// Center-crops [imageBytes] to a square, scales with high-quality filtering,
/// and clips to a crisp anti-aliased circle at [size]×[size] PNG.
Future<Uint8List> renderCircularAvatarPng(
  Uint8List imageBytes,
  int size,
) async {
  final codec = await instantiateImageCodec(imageBytes);
  final frame = await codec.getNextFrame();
  final originalImage = frame.image;
  try {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);

    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high;
    final rect = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
    final srcRect = _centerSquareCropRect(
      originalImage.width,
      originalImage.height,
    );

    final clipPath = Path()
      ..addOval(
        Rect.fromCircle(center: Offset(size / 2, size / 2), radius: size / 2),
      );

    canvas.clipPath(clipPath);
    canvas.drawImageRect(originalImage, srcRect, rect, paint);

    final picture = recorder.endRecording();
    final circularImage = await picture.toImage(size, size);
    try {
      final byteData = await circularImage.toByteData(
        format: ImageByteFormat.png,
      );
      return byteData!.buffer.asUint8List();
    } finally {
      circularImage.dispose();
      picture.dispose();
    }
  } finally {
    originalImage.dispose();
    codec.dispose();
  }
}

/// Renders [imageBytes] into an Android Adaptive Icon canvas ([size]×[size])
/// so `Icon.createWithAdaptiveBitmap` displays the full avatar sharply inside
/// the 72/108dp safe zone while keeping a soft full-bleed background outside
/// the mask (no zoom-chopping, no transparent corner gaps).
Future<Uint8List> renderAdaptiveShortcutIconPng(
  Uint8List imageBytes,
  int size,
) async {
  final codec = await instantiateImageCodec(imageBytes);
  final frame = await codec.getNextFrame();
  final originalImage = frame.image;
  try {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);

    final fullRect = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
    final srcRect = _centerSquareCropRect(
      originalImage.width,
      originalImage.height,
    );

    // Soft blurred full-bleed backdrop for the outer 18/108 adaptive bleed ring.
    final bleedPaint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high
      ..imageFilter = ImageFilter.blur(sigmaX: 12, sigmaY: 12);
    canvas.drawImageRect(originalImage, srcRect, fullRect, bleedPaint);

    // Draw the crisp avatar across the central 72% box (14% inset per side),
    // fully covering Android's 66.7% (72/108dp) adaptive icon mask on every
    // shape (circle, squircle, rounded square) without over-zooming the face.
    final inset = size * 0.14;
    final safeRect = Rect.fromLTRB(
      inset,
      inset,
      size - inset,
      size - inset,
    );
    final fgPaint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high;
    canvas.drawImageRect(originalImage, srcRect, safeRect, fgPaint);

    final picture = recorder.endRecording();
    final adaptiveImage = await picture.toImage(size, size);
    try {
      final byteData = await adaptiveImage.toByteData(
        format: ImageByteFormat.png,
      );
      return byteData!.buffer.asUint8List();
    } finally {
      adaptiveImage.dispose();
      picture.dispose();
    }
  } finally {
    originalImage.dispose();
    codec.dispose();
  }
}
