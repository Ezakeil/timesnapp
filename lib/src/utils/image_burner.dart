import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../presentation/overlay_painter.dart';

Future<String> burnOverlayOntoJpeg(Uint8List imageBytes, OverlayPainter painter, {String? filenamePrefix}) async {
  // Decode image to ui.Image
  final codec = await ui.instantiateImageCodec(imageBytes);
  final frame = await codec.getNextFrame();
  final ui.Image srcImage = frame.image;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, srcImage.width.toDouble(), srcImage.height.toDouble()));

  // Paint the original image to the canvas
  final paint = Paint();
  final srcRect = Rect.fromLTWH(0, 0, srcImage.width.toDouble(), srcImage.height.toDouble());
  final dstRect = srcRect;
  canvas.drawImageRect(srcImage, srcRect, dstRect, paint);

  // Paint overlay scaled to image size
  painter.paint(canvas, Size(srcImage.width.toDouble(), srcImage.height.toDouble()));

  final picture = recorder.endRecording();
  final img = await picture.toImage(srcImage.width, srcImage.height);
  final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
  final bytes = byteData!.buffer.asUint8List();

  final dir = await getApplicationDocumentsDirectory();
  final name = filenamePrefix ?? 'capture';
  final file = File('${dir.path}/$name-${DateTime.now().toIso8601String().replaceAll(':', '-')}.png');
  await file.writeAsBytes(bytes);
  return file.path;
}
