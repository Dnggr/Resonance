import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart';
import '../../library/song_widgets.dart';
import '../controllers/equalizer_controller.dart';

class EqualizerScreen extends StatelessWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eq = Get.find<EqualizerController>();
    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          final on = eq.enabled.value;
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
              child: Row(children: [
                IconButton(icon: const Icon(Icons.arrow_back_sharp), onPressed: () => closeScreen(context)),
                const Spacer(),
                Text(on ? 'ENGINE ON' : 'BYPASS',
                    style: AppTheme.label
                        .copyWith(color: on ? AppTheme.primary : AppTheme.ink38)),
                const SizedBox(width: 8),
                Switch(value: on, onChanged: eq.setEnabled),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Equalizer', style: AppTheme.display),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _Badge(
                      eq.engine.value == 'dynamics'
                          ? 'DSP · 10 BAND'
                          : eq.engine.value == 'legacy'
                              ? 'DEVICE EQ · MAPPED'
                              : 'IDLE · PLAY A SONG',
                      eq.ready.value ? AppTheme.cyan : AppTheme.ink38),
                  _Badge('OUT · ${(routeLabels[eq.route.value] ?? eq.route.value).toUpperCase()}',
                      AppTheme.yellow),
                  if (eq.preset.value.isNotEmpty)
                    _Badge(eq.preset.value.toUpperCase(), AppTheme.primary),
                ]),
              ]),
            ),
            const SizedBox(height: 22),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('01', 'Presets'),
            ),
            const SizedBox(height: 10),
            _Presets(eq: eq),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('02', 'Bands · dB',
                  trailing: GestureDetector(
                    onTap: eq.reset,
                    child: Text('RESET',
                        style: AppTheme.label.copyWith(color: AppTheme.ink54)),
                  )),
            ),
            const SizedBox(height: 10),
            _Bands(eq: eq),
            const SizedBox(height: 24),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('03', 'Tone'),
            ),
            _Row(
              label: 'Bass',
              value: eq.bass.value,
              min: -12,
              max: 12,
              display: _db(eq.bass.value),
              enabled: on,
              onChanged: eq.setBass,
            ),
            _Row(
              label: 'Treble',
              value: eq.treble.value,
              min: -12,
              max: 12,
              display: _db(eq.treble.value),
              enabled: on,
              onChanged: eq.setTreble,
            ),
            _Row(
              label: 'Preamp',
              value: eq.preamp.value,
              min: -12,
              max: 6,
              display: _db(eq.preamp.value),
              enabled: on,
              color: AppTheme.yellow,
              onChanged: eq.setPreamp,
            ),
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('04', 'Dynamics', color: AppTheme.cyan),
            ),
            _SwitchRow(
              label: 'Volume leveler',
              hint: eq.engine.value == 'legacy'
                  ? 'Needs Android 9 or newer'
                  : 'Compresses loud and quiet songs toward one level',
              value: eq.leveler.value,
              enabled: on && eq.engine.value != 'legacy',
              onChanged: eq.setLeveler,
            ),
            _Row(
              label: 'Amp',
              value: eq.amp.value.toDouble(),
              min: 0,
              max: 1500,
              display: '+${(eq.amp.value / 100).toStringAsFixed(1)} dB',
              enabled: on,
              color: AppTheme.cyan,
              onChanged: (v) => eq.setAmp(v.round()),
            ),
            _Row(
              label: 'Surround',
              value: eq.virtualizer.value.toDouble(),
              min: 0,
              max: 1000,
              display: '${(eq.virtualizer.value / 10).round()}%',
              enabled: on,
              color: AppTheme.cyan,
              onChanged: (v) => eq.setVirtualizer(v.round()),
            ),
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('05', 'Output profiles', color: AppTheme.yellow),
            ),
            _SwitchRow(
              label: 'Per-device EQ',
              hint:
                  'Remember separate settings for speaker, wired, Bluetooth and USB. Now: ${routeLabels[eq.route.value] ?? eq.route.value}',
              value: eq.perDevice.value,
              enabled: true,
              onChanged: eq.setPerDevice,
            ),
          ]);
        }),
      ),
    );
  }

  static String _db(double v) =>
      '${v > 0 ? '+' : ''}${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)} dB';
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge(this.text, this.color);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: color)),
        child: Text(text, style: AppTheme.label.copyWith(color: color, fontSize: 9)),
      );
}

class _Presets extends StatelessWidget {
  final EqualizerController eq;
  const _Presets({required this.eq});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final all = eq.presets;
      return SizedBox(
        height: 38,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: all.length + 1,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            if (i == all.length) {
              return GestureDetector(
                onTap: () async {
                  final name = await promptText(context, 'Save preset', 'Preset name');
                  if (name != null) eq.saveCustomPreset(name);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(border: Border.all(color: AppTheme.yellow)),
                  child: Row(children: [
                    const Icon(Icons.add_sharp, size: 16, color: AppTheme.yellow),
                    const SizedBox(width: 4),
                    Text('SAVE', style: AppTheme.label.copyWith(color: AppTheme.yellow)),
                  ]),
                ),
              );
            }
            final p = all[i];
            final selected = eq.preset.value == p.name;
            return GestureDetector(
              onTap: () => eq.applyPreset(p),
              onLongPress: p.custom
                  ? () => showDialog<void>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: Text('DELETE "${p.name.toUpperCase()}"?'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.of(d).pop(),
                                child: const Text('CANCEL')),
                            ElevatedButton(
                                onPressed: () {
                                  Navigator.of(d).pop();
                                  eq.deleteCustomPreset(p);
                                },
                                child: const Text('DELETE')),
                          ],
                        ),
                      )
                  : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? AppTheme.primary : Colors.transparent,
                  border: Border.all(
                      color: selected
                          ? AppTheme.primary
                          : p.custom
                              ? AppTheme.cyan
                              : AppTheme.ink24),
                ),
                child: Text(p.name.toUpperCase(),
                    style: AppTheme.label.copyWith(
                        color: selected ? AppTheme.onPrimary : AppTheme.ink)),
              ),
            );
          },
        ),
      );
    });
  }
}

class _Bands extends StatelessWidget {
  final EqualizerController eq;
  const _Bands({required this.eq});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final on = eq.enabled.value;
      final gains = eq.gains.toList();
      final curve = eq.curve;
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
        decoration: AppTheme.panel(border: on ? AppTheme.ink24 : AppTheme.ink12),
        child: SizedBox(
          height: 250,
          child: Stack(children: [
            Positioned.fill(
              top: 22,
              bottom: 22,
              child: IgnorePointer(
                child: CustomPaint(painter: _CurvePainter(curve, on)),
              ),
            ),
            Row(
              children: List.generate(10, (i) {
                return Expanded(
                  child: Column(children: [
                    SizedBox(
                      height: 18,
                      child: Text(
                        '${gains[i] > 0 ? '+' : ''}${gains[i].toStringAsFixed(gains[i] % 1 == 0 ? 0 : 1)}',
                        style: AppTheme.label.copyWith(
                            fontSize: 9,
                            color: gains[i] == 0 ? AppTheme.ink38 : AppTheme.ink),
                      ),
                    ),
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2,
                            thumbShape: const FaderThumbShape(width: 20, height: 12),
                            activeTrackColor: on ? AppTheme.primary : AppTheme.ink24,
                            inactiveTrackColor: AppTheme.ink12,
                            thumbColor: on ? AppTheme.ink : AppTheme.ink38,
                          ),
                          child: Slider(
                            value: gains[i].clamp(eqMinDb, eqMaxDb),
                            min: eqMinDb,
                            max: eqMaxDb,
                            onChanged: on ? (v) => eq.setBand(i, v) : null,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 16,
                      child: Text(eq.freqLabel(eqFrequencies[i]),
                          style: AppTheme.label.copyWith(fontSize: 9, color: AppTheme.ink54)),
                    ),
                  ]),
                );
              }),
            ),
          ]),
        ),
      );
    });
  }
}

class _CurvePainter extends CustomPainter {
  final List<double> curve;
  final bool on;
  _CurvePainter(this.curve, this.on);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = AppTheme.ink10
      ..strokeWidth = 1;
    for (final db in [-12.0, -6.0, 0.0, 6.0, 12.0]) {
      final y = _y(db, size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y),
          db == 0 ? (Paint()..color = AppTheme.ink24) : grid);
    }
    if (curve.isEmpty) return;
    final slot = size.width / curve.length;
    final pts = [
      for (var i = 0; i < curve.length; i++)
        Offset(slot * i + slot / 2, _y(curve[i].clamp(-12.0, 12.0), size.height))
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    final color = on ? AppTheme.cyan : AppTheme.ink24;
    canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  double _y(double db, double h) => h / 2 - (db / 12) * (h / 2);

  @override
  bool shouldRepaint(covariant _CurvePainter old) =>
      old.on != on || !_same(old.curve, curve);

  bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.01) return false;
    }
    return true;
  }
}

class _Row extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final bool enabled;
  final Color color;
  final ValueChanged<double> onChanged;
  const _Row({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.enabled,
    required this.onChanged,
    this.color = AppTheme.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
      child: Row(children: [
        SizedBox(
          width: 78,
          child: Text(label.toUpperCase(),
              style: AppTheme.label.copyWith(color: enabled ? AppTheme.ink : AppTheme.ink38)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: enabled ? color : AppTheme.ink24,
              thumbColor: enabled ? AppTheme.ink : AppTheme.ink38,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(display,
              textAlign: TextAlign.right,
              style: AppTheme.label.copyWith(color: enabled ? color : AppTheme.ink38)),
        ),
      ]),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String label;
  final String hint;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({
    required this.label,
    required this.hint,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: TextStyle(
                    color: enabled ? AppTheme.ink : AppTheme.ink38, fontSize: 15)),
            const SizedBox(height: 2),
            Text(hint, style: const TextStyle(color: AppTheme.ink38, fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 8),
        Switch(value: value, onChanged: enabled ? onChanged : null),
      ]),
    );
  }
}
