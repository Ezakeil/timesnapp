import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const _k24Hour     = '24hour';
  static const _kDdMm       = 'ddmm';
  static const _kFontWhite  = 'font_white';
  static const _kContrast   = 'contrast';

  // ── 24-hour clock ─────────────────────────────────────────────────────────
  Future<bool> get24Hour() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_k24Hour) ?? true;
  }
  Future<void> set24Hour(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_k24Hour, v);
  }

  // ── DD/MM date format ──────────────────────────────────────────────────────
  Future<bool> getDdMm() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kDdMm) ?? true;
  }
  Future<void> setDdMm(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kDdMm, v);
  }

  // ── font colour ────────────────────────────────────────────────────────────
  Future<bool> getFontWhite() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kFontWhite) ?? true;
  }
  Future<void> setFontWhite(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kFontWhite, v);
  }

  // ── overlay contrast ───────────────────────────────────────────────────────
  Future<double> getContrast() async {
    final p = await SharedPreferences.getInstance();
    return p.getDouble(_kContrast) ?? 0.45;
  }
  Future<void> setContrast(double v) async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble(_kContrast, v);
  }
}