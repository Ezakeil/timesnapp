import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/settings_service.dart';

class SettingsPanel extends StatefulWidget {
  final bool   initial24Hour;
  final bool   initialDdMm;
  final Color  initialFontColor;
  final double initialStampScale;

  final VoidCallback          onSyncTime;
  final ValueChanged<bool>    on24HourChanged;
  final ValueChanged<bool>    onDdMmChanged;
  final ValueChanged<Color>   onFontColorChanged;
  final ValueChanged<double>  onStampScaleChanged;

  const SettingsPanel({
    super.key,
    required this.initial24Hour,
    required this.initialDdMm,
    required this.initialFontColor,
    required this.initialStampScale,
    required this.onSyncTime,
    required this.on24HourChanged,
    required this.onDdMmChanged,
    required this.onFontColorChanged,
    required this.onStampScaleChanged,
  });

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  final _svc = SettingsService();

  late bool  _is24;
  late bool  _isDdMm;
  late Color _color;
  bool _syncing = false;

  static const _colors = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFF00E676),
    Color(0xFFFFD600),
    Color(0xFF40C4FF),
    Color(0xFFFF5252),
    Color(0xFFE040FB),
    Color(0xFFFF6D00),
  ];

  @override
  void initState() {
    super.initState();
    _is24  = widget.initial24Hour;
    _isDdMm = widget.initialDdMm;
    _color = widget.initialFontColor;
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8, left: 2),
    child: Text(t.toUpperCase(), style: const TextStyle(
        color: Colors.white38, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
  );

  Widget _tile(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFF1C1C1C),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: Colors.white12, width: 0.5)),
    child: child,
  );

  void _resetDefaults() {
    setState(() { _is24 = true; _isDdMm = true; _color = Colors.white; });
    widget.on24HourChanged(true);
    widget.onDdMmChanged(true);
    widget.onFontColorChanged(Colors.white);
    widget.onStampScaleChanged(1.0);
    _svc.set24Hour(true);
    _svc.setDdMm(true);
    _svc.setFontColor(0xFFFFFFFF);
    _svc.setStampScale(1.0);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.58, minChildSize: 0.38, maxChildSize: 0.92, expand: false,
      builder: (ctx, sc) {
        return Material(
          color: Colors.transparent,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                color: const Color(0xD9111111),
                child: Column(children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Color(0xD9111111),
                      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                      border: Border(top: BorderSide(color: Colors.white12, width: 0.5))),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Column(children: [
                      Center(child: Container(width: 40, height: 4,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)))),
                      const SizedBox(height: 16),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Text('Settings', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(width: 32, height: 32,
                            decoration: const BoxDecoration(color: Color(0x1AFFFFFF), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, color: Colors.white60, size: 18)),
                        ),
                      ]),
                    ]),
                  ),
                  Expanded(child: ListView(
                    controller: sc,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    children: [
                      // ── TIME SYNC ──────────────────────────────────
                      _section('Time Sync'),
                      _tile(Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Re-sync NTP time', style: TextStyle(color: Colors.white, fontSize: 14)),
                            SizedBox(height: 2),
                            Text('Force fresh query to pool.ntp.org', style: TextStyle(color: Colors.white38, fontSize: 11)),
                          ])),
                          const SizedBox(width: 12),
                          GestureDetector(
                            onTap: _syncing ? null : () async {
                              setState(() => _syncing = true);
                              widget.onSyncTime();
                              await Future.delayed(const Duration(seconds: 2));
                              if (mounted) setState(() => _syncing = false);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: _syncing ? Colors.white10 : const Color(0x26FFFFFF),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white24, width: 0.5)),
                              child: _syncing
                                  ? const SizedBox(width: 16, height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 1.5))
                                  : const Row(mainAxisSize: MainAxisSize.min, children: [
                                      Icon(Icons.refresh_rounded, color: Colors.white, size: 16),
                                      SizedBox(width: 6),
                                      Text('Sync', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                    ]),
                            ),
                          ),
                        ]),
                      )),

                      // ── TIME FORMAT ────────────────────────────────
                      _section('Time Format'),
                      _tile(SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('24-hour clock', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: Text(_is24 ? 'e.g.  18:45:00' : 'e.g.  06:45 PM',
                            style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        value: _is24,
                        activeColor: Colors.white, activeTrackColor: Colors.white30, inactiveTrackColor: Colors.white12,
                        onChanged: (v) { setState(() => _is24 = v); widget.on24HourChanged(v); _svc.set24Hour(v); },
                      )),
                      _tile(SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('DD/MM/YYYY date', style: TextStyle(color: Colors.white, fontSize: 14)),
                        subtitle: Text(_isDdMm ? 'e.g.  21/06/2026' : 'e.g.  06/21/2026',
                            style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        value: _isDdMm,
                        activeColor: Colors.white, activeTrackColor: Colors.white30, inactiveTrackColor: Colors.white12,
                        onChanged: (v) { setState(() => _isDdMm = v); widget.onDdMmChanged(v); _svc.setDdMm(v); },
                      )),

                      // ── STAMP COLOUR ───────────────────────────────
                      _section('Stamp Colour'),
                      _tile(Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Wrap(spacing: 10, runSpacing: 10, children: _colors.map((c) {
                          final sel = _color.value == c.value;
                          return GestureDetector(
                            onTap: () {
                              setState(() => _color = c);
                              widget.onFontColorChanged(c);
                              _svc.setFontColor(c.value);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 36, height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle, color: c,
                                border: Border.all(
                                  color: sel ? Colors.blueAccent : (c == const Color(0xFF000000) ? Colors.white24 : Colors.transparent),
                                  width: 2.5)),
                              child: sel ? Icon(Icons.check_rounded,
                                  color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white, size: 16) : null,
                            ),
                          );
                        }).toList()),
                      )),

                      // ── RESET ──────────────────────────────────────
                      _section(''),
                      _tile(ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Reset to defaults', style: TextStyle(color: Colors.redAccent, fontSize: 14)),
                        subtitle: const Text('Restore all settings to factory defaults',
                            style: TextStyle(color: Colors.white38, fontSize: 11)),
                        trailing: const Icon(Icons.restart_alt_rounded, color: Colors.redAccent, size: 20),
                        onTap: () {
                          _resetDefaults();
                          Navigator.pop(context);
                        },
                      )),

                      // ── ABOUT ──────────────────────────────────────
                      _section('About'),
                      _tile(const ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('TimeSnap', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Anti-fraud camera v0.1.0', style: TextStyle(color: Colors.white38, fontSize: 11)),
                          SizedBox(height: 2),
                          Text('rivontech.co', style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w500)),
                        ]),
                        trailing: Icon(Icons.verified_rounded, color: Colors.greenAccent, size: 20),
                      )),
                      const SizedBox(height: 8),
                    ],
                  )),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
