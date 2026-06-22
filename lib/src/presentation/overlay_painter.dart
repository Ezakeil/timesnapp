import 'dart:ui' as ui;
import 'package:flutter/material.dart';

typedef OverlayDataGetter = DateTime Function();
typedef AddressGetter = String Function();
typedef OnlineGetter = bool Function();

/// Paints a compact, glassy timestamp overlay onto a canvas.
/// Used for burning the overlay into captured photos and video frames
/// at the full sensor resolution (WYSIWYG).
class OverlayPainter extends CustomPainter {
  final OverlayDataGetter nowGetter;
  final AddressGetter addressGetter;
  final OnlineGetter onlineGetter;
  final Color fontColor;
  final double contrastOpacity;
  final bool use24Hour;
  final bool useDdMm;

  OverlayPainter({
    required this.nowGetter,
    required this.addressGetter,
    required this.onlineGetter,
    this.fontColor = Colors.white,
    this.contrastOpacity = 0.45,
    this.use24Hour = true,
    this.useDdMm = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Scale factor: overlay is designed for a 1080-wide canvas.
    // At full sensor resolution (e.g. 4K) it scales up proportionally.
    final scale = size.width / 1080.0;

    final dt = nowGetter();
    final timeStr = _fmtTime(dt);
    final dateStr = _fmtDate(dt);
    final address = addressGetter();
    final isOnline = onlineGetter();

    // ── Dimensions ──────────────────────────────────────────────────────────
    final pad = 12.0 * scale;
    final fontSize = 22.0 * scale;
    final smallFont = 16.0 * scale;
    final tinyFont = 13.0 * scale;
    final radius = Radius.circular(10 * scale);

    // ── Top-right data block ─────────────────────────────────────────────────
    final timePainter = _tp(timeStr, fontSize, fontColor, bold: true);
    final datePainter = _tp(dateStr, smallFont, fontColor.withOpacity(0.80));
    final addrPainter = address.isNotEmpty
        ? _tp(address, tinyFont, fontColor.withOpacity(0.70), maxWidth: 260 * scale)
        : null;

    timePainter.layout();
    datePainter.layout();
    addrPainter?.layout(maxWidth: 260 * scale);

    final blockW = [
      timePainter.width,
      datePainter.width,
      addrPainter?.width ?? 0,
    ].reduce((a, b) => a > b ? a : b) + pad * 2;

    final lineH = timePainter.height + datePainter.height +
        (addrPainter != null ? addrPainter.height + 2 * scale : 0) +
        4 * scale;
    final blockH = lineH + pad * 2;

    final blockX = size.width - blockW - 10 * scale;
    final blockY = 10.0 * scale;
    final blockRect = RRect.fromLTRBR(blockX, blockY, blockX + blockW, blockY + blockH, radius);

    // Glass background for top-right block
    _paintGlass(canvas, blockRect, contrastOpacity);

    // Draw text right-aligned inside block
    double ty = blockY + pad;
    final rightEdge = blockX + blockW - pad;

    timePainter.paint(canvas, Offset(rightEdge - timePainter.width, ty));
    ty += timePainter.height + 2 * scale;
    datePainter.paint(canvas, Offset(rightEdge - datePainter.width, ty));
    ty += datePainter.height + 2 * scale;
    addrPainter?.paint(canvas, Offset(rightEdge - (addrPainter.width), ty));

    // ── Top-left status badge ────────────────────────────────────────────────
    final statusText = isOnline ? 'Live' : 'Offline';
    final statusPainter = _tp(statusText, smallFont, fontColor, bold: false);
    statusPainter.layout();

    final dotR = 5.0 * scale;
    final statusW = dotR * 2 + 6 * scale + statusPainter.width + pad * 2;
    final statusH = statusPainter.height + pad;
    final statusRect = RRect.fromLTRBR(
        10 * scale, blockY, 10 * scale + statusW, blockY + statusH, radius);

    _paintGlass(canvas, statusRect, contrastOpacity);

    final dotX = 10 * scale + pad + dotR;
    final dotY = blockY + statusH / 2;
    final dotPaint = Paint()..color = isOnline ? Colors.greenAccent : Colors.amber;
    canvas.drawCircle(Offset(dotX, dotY), dotR, dotPaint);

    statusPainter.paint(canvas, Offset(dotX + dotR + 6 * scale, blockY + pad / 2));

    // ── Bottom-left branding watermark ───────────────────────────────────────
    final brand = _tp('TimeSnap', tinyFont, fontColor.withOpacity(0.55), bold: false);
    brand.layout();
    brand.paint(canvas, Offset(12 * scale, size.height - brand.height - 12 * scale));
  }

  void _paintGlass(Canvas canvas, RRect rRect, double opacity) {
    final bgPaint = Paint()..color = Colors.black.withOpacity(opacity);
    canvas.drawRRect(rRect, bgPaint);
    final borderPaint = Paint()
      ..color = Colors.white.withOpacity(0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    canvas.drawRRect(rRect, borderPaint);
  }

  TextPainter _tp(String text, double size, Color color,
      {bool bold = false, double? maxWidth}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout(maxWidth: maxWidth ?? double.infinity);
    return tp;
  }

  String _fmtTime(DateTime dt) {
    if (use24Hour) {
      return '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')}';
    }
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final p = dt.hour >= 12 ? 'PM' : 'AM';
    return '${h.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')} $p';
  }

  String _fmtDate(DateTime dt) {
    if (useDdMm) {
      return '${dt.day.toString().padLeft(2,'0')}/${dt.month.toString().padLeft(2,'0')}/${dt.year}';
    }
    return '${dt.month.toString().padLeft(2,'0')}/${dt.day.toString().padLeft(2,'0')}/${dt.year}';
  }

  @override
  bool shouldRepaint(covariant OverlayPainter old) => true;
}