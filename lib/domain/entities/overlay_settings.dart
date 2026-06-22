import 'package:flutter/material.dart';

/// Configuration for overlay rendering settings.
class OverlaySettings {
  /// Whether to display the status indicator (Live/Offline).
  final bool showStatusIndicator;

  /// Whether to display date and time overlay.
  final bool showTimestamp;

  /// Whether to display location address.
  final bool showLocation;

  /// Whether to display the app watermark logo.
  final bool showWatermark;

  /// Time format: true for 24-hour, false for 12-hour (AM/PM).
  final bool use24HourFormat;

  /// Date format: true for DD/MM/YYYY, false for MM/DD/YYYY.
  final bool useDdMmYyyyFormat;

  /// Text color (White or Black).
  final Color textColor;

  /// Background opacity for text blocks (0.0 to 1.0).
  /// 0.0 = fully transparent, 1.0 = fully opaque.
  final double backgroundOpacity;

  /// Font size scale factor (1.0 = normal, 1.5 = 150%, etc).
  final double fontSizeScale;

  OverlaySettings({
    this.showStatusIndicator = true,
    this.showTimestamp = true,
    this.showLocation = true,
    this.showWatermark = true,
    this.use24HourFormat = true,
    this.useDdMmYyyyFormat = true,
    this.textColor = Colors.white,
    this.backgroundOpacity = 0.6,
    this.fontSizeScale = 1.0,
  });

  /// Create a copy with optional field overrides.
  OverlaySettings copyWith({
    bool? showStatusIndicator,
    bool? showTimestamp,
    bool? showLocation,
    bool? showWatermark,
    bool? use24HourFormat,
    bool? useDdMmYyyyFormat,
    Color? textColor,
    double? backgroundOpacity,
    double? fontSizeScale,
  }) {
    return OverlaySettings(
      showStatusIndicator: showStatusIndicator ?? this.showStatusIndicator,
      showTimestamp: showTimestamp ?? this.showTimestamp,
      showLocation: showLocation ?? this.showLocation,
      showWatermark: showWatermark ?? this.showWatermark,
      use24HourFormat: use24HourFormat ?? this.use24HourFormat,
      useDdMmYyyyFormat: useDdMmYyyyFormat ?? this.useDdMmYyyyFormat,
      textColor: textColor ?? this.textColor,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      fontSizeScale: fontSizeScale ?? this.fontSizeScale,
    );
  }

  @override
  String toString() =>
      'OverlaySettings(24h: $use24HourFormat, opacity: $backgroundOpacity)';
}
