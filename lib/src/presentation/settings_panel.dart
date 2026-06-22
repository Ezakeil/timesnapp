import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/settings_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SettingsPanel — glassmorphic bottom-sheet modal
//
// New params vs old version:
//   • initialDdMm / onDdMmChanged  — DD/MM vs MM/DD date format toggle
//   • initialFontWhite             — replaces the old on24HourChanged-only ctor
//   All callbacks fire immediately so the live camera overlay updates in real
//   time while the sheet is still open.
// ─────────────────────────────────────────────────────────────────────────────

class SettingsPanel extends StatefulWidget {
  final bool initial24Hour;
  final bool initialDdMm;
  final bool initialFontWhite;
  final double initialContrast;

  final ValueChanged<bool> on24HourChanged;
  final ValueChanged<bool> onDdMmChanged;
  final ValueChanged<Color> onFontColorChanged;
  final ValueChanged<double> onContrastChanged;

  const SettingsPanel({
    super.key,
    required this.initial24Hour,
    required this.initialDdMm,
    required this.initialFontWhite,
    required this.initialContrast,
    required this.on24HourChanged,
    required this.onDdMmChanged,
    required this.onFontColorChanged,
    required this.onContrastChanged,
  });

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  final _svc = SettingsService();

  late bool _is24;
  late bool _isDdMm;
  late bool _fontIsWhite;
  late double _contrast;

  @override
  void initState() {
    super.initState();
    _is24 = widget.initial24Hour;
    _isDdMm = widget.initialDdMm;
    _fontIsWhite = widget.initialFontWhite;
    _contrast = widget.initialContrast;
  }

  // ── helpers ───────────────────────────────────────────────────────────────

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
      );

  Widget _glassRow({required Widget child}) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12, width: 0.5),
        ),
        child: child,
      );

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.52,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.72),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(22)),
                border: const Border(
                  top: BorderSide(color: Colors.white12, width: 0.5),
                  left: BorderSide(color: Colors.white10, width: 0.5),
                  right: BorderSide(color: Colors.white10, width: 0.5),
                ),
              ),
              child: ListView(
                controller: scrollController,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                children: [
                  // ── drag handle ──────────────────────────────────────────
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── header ───────────────────────────────────────────────
                  const Text(
                    'Settings',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  // ── TIME CONFIGURATION ───────────────────────────────────
                  _sectionTitle('Time Configuration'),

                  _glassRow(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        '24-hour clock',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: Text(
                        _is24 ? 'e.g. 18:45:00' : 'e.g. 06:45:00 PM',
                        style:
                            const TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      value: _is24,
                      activeColor: Colors.white,
                      activeTrackColor: Colors.white30,
                      onChanged: (v) {
                        setState(() => _is24 = v);
                        widget.on24HourChanged(v);
                        _svc.set24Hour(v);
                      },
                    ),
                  ),

                  _glassRow(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'DD/MM/YYYY date format',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: Text(
                        _isDdMm ? 'e.g. 21/06/2026' : 'e.g. 06/21/2026',
                        style:
                            const TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      value: _isDdMm,
                      activeColor: Colors.white,
                      activeTrackColor: Colors.white30,
                      onChanged: (v) {
                        setState(() => _isDdMm = v);
                        widget.onDdMmChanged(v);
                        _svc.setDdMm(v);
                      },
                    ),
                  ),

                  // ── TEXT READABILITY ─────────────────────────────────────
                  _sectionTitle('Overlay Appearance'),

                  // Font colour selector
                  _glassRow(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Overlay text colour',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 12),
                          // White option
                          GestureDetector(
                            onTap: () {
                              setState(() => _fontIsWhite = true);
                              widget.onFontColorChanged(Colors.white);
                              _svc.setFontWhite(true);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                                border: Border.all(
                                  color: _fontIsWhite
                                      ? Colors.blueAccent
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Black option
                          GestureDetector(
                            onTap: () {
                              setState(() => _fontIsWhite = false);
                              widget.onFontColorChanged(Colors.black);
                              _svc.setFontWhite(false);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black,
                                border: Border.all(
                                  color: !_fontIsWhite
                                      ? Colors.blueAccent
                                      : Colors.white24,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Contrast slider
                  _glassRow(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Background opacity',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 14),
                              ),
                              Text(
                                '${(_contrast * 100).round()}%',
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 13),
                              ),
                            ],
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: Colors.white,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: Colors.white,
                              overlayColor: Colors.white12,
                              trackHeight: 2,
                              thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 7),
                            ),
                            child: Slider(
                              value: _contrast,
                              min: 0.0,
                              max: 1.0,
                              onChanged: (v) {
                                setState(() => _contrast = v);
                                widget.onContrastChanged(v);
                                _svc.setContrast(v);
                              },
                            ),
                          ),
                          // Live preview swatch
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(_contrast),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: Colors.white12, width: 0.5),
                              ),
                              child: Text(
                                '18:45:00  21/06/2026',
                                style: TextStyle(
                                  color: _fontIsWhite
                                      ? Colors.white
                                      : Colors.black,
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── ABOUT ────────────────────────────────────────────────
                  _sectionTitle('About'),
                  _glassRow(
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'TimeSnap',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: Text(
                        'Anti-fraud timestamp camera v0.1.0',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      trailing: Icon(Icons.verified_rounded,
                          color: Colors.greenAccent, size: 20),
                    ),
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}