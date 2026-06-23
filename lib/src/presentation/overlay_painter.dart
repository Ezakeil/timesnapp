import 'dart:math' as math;
import 'package:flutter/material.dart';

typedef OverlayDataGetter = DateTime Function();
typedef AddressGetter     = String Function();
typedef OnlineGetter      = bool Function();

/// Timestamp overlay — reference design, top-right corner.
/// Same code for preview + capture = WYSIWYG.
class OverlayPainter extends CustomPainter {
  final OverlayDataGetter nowGetter;
  final AddressGetter     addressGetter;
  final OnlineGetter      onlineGetter;
  final Color             fontColor;
  final double            stampScale;
  final bool              use24Hour;
  final bool              useDdMm;
  final int               deviceRotation;
  final String? overrideTimeStr;
  final String? overrideDateStr;

  OverlayPainter({
    required this.nowGetter,
    required this.addressGetter,
    required this.onlineGetter,
    this.fontColor       = Colors.white,
    this.stampScale      = 1.0,
    this.use24Hour       = true,
    this.useDdMm         = true,
    this.deviceRotation  = 0,
    this.overrideTimeStr,
    this.overrideDateStr,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (deviceRotation != 0) {
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.rotate(deviceRotation * math.pi / 180);
      canvas.translate(-size.width / 2, -size.height / 2);
    }
    _paintStamp(canvas, size);
    if (deviceRotation != 0) canvas.restore();
  }

  void _paintStamp(Canvas canvas, Size size) {
    final w = size.width;
    final s = stampScale.clamp(0.5, 2.0);
    final sOff = w * 0.002;
    final shadow = const Color(0xDD000000);

    final dt      = nowGetter();
    final timeStr = overrideTimeStr ?? _fmtTime(dt);
    final dateStr = overrideDateStr ?? _fmtDate(dt);
    final address = addressGetter();
    final online  = onlineGetter();
    final tz      = dt.timeZoneName;

    final accent     = online ? const Color(0xFF00E676) : const Color(0xFFFFD600);
    final headerText = online ? 'VERIFIED METADATA' : 'UNVERIFIED METADATA';

    // Measure text
    final tpHeader = _tp(headerText, w * 0.034 * s, accent, weight: FontWeight.w800, spacing: 2.5);
    final tpDate   = _tp(dateStr, w * 0.055 * s, fontColor, weight: FontWeight.w700, spacing: 2.0);
    final tpTime   = _tp(timeStr, w * 0.095 * s, fontColor, weight: FontWeight.w900, spacing: 1.5);
    final tpTz     = _tp(tz, w * 0.03 * s, fontColor.withOpacity(0.45), weight: FontWeight.w600, spacing: 0.8);
    final tpAddr   = address.isNotEmpty
        ? _tp(address.toUpperCase(), w * 0.025 * s, fontColor.withOpacity(0.55),
              weight: FontWeight.w600, maxWidth: w * 0.7, spacing: 1.0)
        : null;

    final blockW = [
      tpHeader.width + w * 0.04 * s,
      tpDate.width,
      tpTime.width + w * 0.012 + tpTz.width,
      tpAddr?.width ?? 0.0,
    ].reduce((a, b) => a > b ? a : b);

    final margin = w * 0.04;
    final dotR   = w * 0.009 * s;
    final barW   = w * 0.005;
    final barGap = w * 0.012;

    // Gaps
    final g1 = w * 0.012 * s;
    final g2 = w * 0.008 * s;
    final ruleH = w * 0.012 * s;
    final g3 = w * 0.006 * s;

    // ── Top-right: block right edge at w - margin ───────────────────────
    final blockRight = w - margin - barGap - barW;
    final blockLeft  = blockRight - blockW;
    double cx(TextPainter tp) => blockLeft + (blockW - tp.width) / 2;

    double y = margin;

    // ● HEADER
    final headerX = cx(tpHeader) - dotR - w * 0.008;
    _drawDot(canvas, Offset(headerX + dotR, y + tpHeader.height / 2), dotR, accent, shadow, sOff);
    _paintS(canvas, tpHeader, Offset(headerX + dotR * 2 + w * 0.008, y), shadow, sOff);
    y += tpHeader.height + g1;

    // DATE
    _paintS(canvas, tpDate, Offset(cx(tpDate), y), shadow, sOff);
    y += tpDate.height + g2;

    // HORIZONTAL RULE
    final ruleY = y + ruleH / 2;
    canvas.drawLine(Offset(blockLeft + sOff, ruleY + sOff), Offset(blockRight + sOff, ruleY + sOff),
        Paint()..color = shadow..strokeWidth = w * 0.002);
    canvas.drawLine(Offset(blockLeft, ruleY), Offset(blockRight, ruleY),
        Paint()..color = fontColor.withOpacity(0.3)..strokeWidth = w * 0.002);
    y += ruleH;

    // ACCENT BAR (right side, from top to rule)
    final barX = blockRight + barGap;
    canvas.drawRRect(
      RRect.fromLTRBR(barX, margin, barX + barW, ruleY, Radius.circular(barW / 2)),
      Paint()..color = accent.withOpacity(0.55));

    // TIME + TZ
    final timeX = cx(tpTime);
    _paintS(canvas, tpTime, Offset(timeX, y), shadow, sOff);
    _paintS(canvas, tpTz,
        Offset(timeX + tpTime.width + w * 0.012,
               y + tpTime.height - tpTz.height - w * 0.005),
        shadow, sOff);
    y += tpTime.height + g3;

    // ADDRESS
    if (tpAddr != null) {
      _paintS(canvas, tpAddr, Offset(cx(tpAddr), y), shadow, sOff);
    }

    // WATERMARK bottom-right
    final tpBrand = _tp('TimeSnap', w * 0.032, fontColor.withOpacity(0.18), weight: FontWeight.w700, spacing: 1.5);
    _paintS(canvas, tpBrand, Offset(w - margin - tpBrand.width, size.height - margin - tpBrand.height), shadow, sOff);
  }

  void _drawDot(Canvas canvas, Offset center, double r, Color color, Color shadow, double sOff) {
    canvas.drawCircle(Offset(center.dx + sOff, center.dy + sOff), r + sOff, Paint()..color = shadow);
    canvas.drawCircle(center, r, Paint()..color = color);
  }

  void _paintS(Canvas canvas, TextPainter tp, Offset pos, Color sc, double off) {
    final sTp = TextPainter(
      text: TextSpan(text: tp.text?.toPlainText() ?? '', style: (tp.text as TextSpan).style?.copyWith(color: sc)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: tp.width + 1);
    sTp.paint(canvas, Offset(pos.dx + off, pos.dy + off));
    tp.paint(canvas, pos);
  }

  TextPainter _tp(String text, double size, Color color,
      {FontWeight weight = FontWeight.w400, double? maxWidth, double spacing = 0}) {
    return TextPainter(
      text: TextSpan(text: text, style: TextStyle(
        color: color, fontSize: size, fontWeight: weight, height: 1.15, letterSpacing: spacing)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth ?? double.infinity);
  }

  String _fmtTime(DateTime dt) {
    if (use24Hour) return '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')}';
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final p = dt.hour >= 12 ? 'PM' : 'AM';
    return '${h.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}:${dt.second.toString().padLeft(2,'0')} $p';
  }

  String _fmtDate(DateTime dt) {
    if (useDdMm) return '${dt.day.toString().padLeft(2,'0')}/${dt.month.toString().padLeft(2,'0')}/${dt.year}';
    return '${dt.month.toString().padLeft(2,'0')}/${dt.day.toString().padLeft(2,'0')}/${dt.year}';
  }

  @override
  bool shouldRepaint(covariant OverlayPainter old) => true;
}
