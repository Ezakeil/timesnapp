import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Method-channel bridge to the native hardware-accelerated image processor.
///
/// Two modes:
/// - burnFromYuv(): ZSL stream capture — YUV420 → NV21 → HW JPEG → overlay → encode
/// - burnOverlay(): Traditional JPEG → decode → overlay → re-encode
class NativeImageChannel {
  static const _channel = MethodChannel('anti_fraud_timestamp/image_processor');

  /// ZSL stream capture: burn overlay onto raw YUV420 frame bytes.
  /// Returns composited JPEG, or null if native channel unavailable.
  static Future<Uint8List?> burnFromYuv({
    required Uint8List yBytes,
    required Uint8List uBytes,
    required Uint8List vBytes,
    required int width,
    required int height,
    required int yRowStride,
    required int uvRowStride,
    required int uvPixelStride,
    required int sensorRotation,
    required double viewportAspect,
    required String timeStr,
    required String dateStr,
    required String address,
    required bool isOnline,
    required bool fontWhite,
    required double contrast,
  }) async {
    try {
      final result = await _channel.invokeMethod<dynamic>('burnFromYuv', {
        'yBytes': yBytes, 'uBytes': uBytes, 'vBytes': vBytes,
        'width': width, 'height': height,
        'yRowStride': yRowStride,
        'uvRowStride': uvRowStride,
        'uvPixelStride': uvPixelStride,
        'sensorRotation': sensorRotation,
        'viewportAspect': viewportAspect,
        'timeStr': timeStr, 'dateStr': dateStr, 'address': address,
        'isOnline': isOnline, 'fontWhite': fontWhite, 'contrast': contrast,
      });
      if (result is Uint8List) return result;
      if (result is List<int>) return Uint8List.fromList(result);
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Post-process a recorded video: decode each frame, burn timestamp, re-encode.
  /// Returns true on success.
  static Future<bool> processVideo({
    required String inputPath,
    required String outputPath,
    required int startTimeMs,
    required bool use24h,
    required bool ddMm,
    required String address,
    required bool isOnline,
    required bool fontWhite,
    required double contrast,
  }) async {
    try {
      final result = await _channel.invokeMethod<dynamic>('processVideo', {
        'inputPath': inputPath, 'outputPath': outputPath,
        'startTimeMs': startTimeMs,
        'use24h': use24h, 'ddMm': ddMm,
        'address': address, 'isOnline': isOnline,
        'fontWhite': fontWhite, 'contrast': contrast,
      });
      return result == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Traditional: burn overlay onto JPEG bytes.
  static Future<Uint8List?> burnOverlay({
    required Uint8List jpegBytes,
    required double viewportAspect,
    required String timeStr,
    required String dateStr,
    required String address,
    required bool isOnline,
    required bool fontWhite,
    required double contrast,
  }) async {
    try {
      final result = await _channel.invokeMethod<dynamic>('burnOverlay', {
        'jpegBytes': jpegBytes, 'viewportAspect': viewportAspect,
        'timeStr': timeStr, 'dateStr': dateStr, 'address': address,
        'isOnline': isOnline, 'fontWhite': fontWhite, 'contrast': contrast,
      });
      if (result is Uint8List) return result;
      if (result is List<int>) return Uint8List.fromList(result);
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
