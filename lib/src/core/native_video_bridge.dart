import 'dart:typed_data';
import 'package:flutter/services.dart';

class NativeVideoBridge {
  static const MethodChannel _channel = MethodChannel('anti_fraud_timestamp/native_video');

  static Future<bool> startRecording(Map<String, dynamic> config) async {
    try {
      final res = await _channel.invokeMethod('startRecording', config);
      return res == true;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> pushCameraFrame(Uint8List rgbaBytes) async {
    try {
      final res = await _channel.invokeMethod('pushCameraFrame', {'bytes': rgbaBytes});
      return res == true;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> pushOverlayFrame(Uint8List rgbaBytes) async {
    try {
      final res = await _channel.invokeMethod('pushOverlayFrame', {'bytes': rgbaBytes});
      return res == true;
    } on PlatformException {
      return false;
    }
  }

  static Future<String?> stopRecording() async {
    try {
      final res = await _channel.invokeMethod('stopRecording');
      return res as String?;
    } on PlatformException {
      return null;
    }
  }
}
