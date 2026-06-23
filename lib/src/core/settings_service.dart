import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const _k24Hour     = '24hour';
  static const _kDdMm       = 'ddmm';
  static const _kFontColor  = 'font_color';
  static const _kStampScale = 'stamp_scale';

  Future<bool> get24Hour() async =>
      (await SharedPreferences.getInstance()).getBool(_k24Hour) ?? true;
  Future<void> set24Hour(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_k24Hour, v);

  Future<bool> getDdMm() async =>
      (await SharedPreferences.getInstance()).getBool(_kDdMm) ?? true;
  Future<void> setDdMm(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kDdMm, v);

  Future<int> getFontColor() async =>
      (await SharedPreferences.getInstance()).getInt(_kFontColor) ?? 0xFFFFFFFF;
  Future<void> setFontColor(int v) async =>
      (await SharedPreferences.getInstance()).setInt(_kFontColor, v);

  Future<double> getStampScale() async =>
      (await SharedPreferences.getInstance()).getDouble(_kStampScale) ?? 1.0;
  Future<void> setStampScale(double v) async =>
      (await SharedPreferences.getInstance()).setDouble(_kStampScale, v);
}
