import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_theme.dart';
import '../controllers/equalizer_controller.dart';

class EqualizerScreen extends StatelessWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eq = Get.find<EqualizerController>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        title: const Text('EQ / AMP',
            style: TextStyle(color: AppTheme.ink, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_sharp, color: AppTheme.ink),
          onPressed: () => Get.back(),
        ),
        actions: [
          Obx(() => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(eq.enabled.value ? 'ON' : 'OFF', style: AppTheme.label),
                  Switch(
                    value: eq.enabled.value,
                    onChanged: eq.ready.value ? eq.setEnabled : null,
                  ),
                  const SizedBox(width: 4),
                ],
              )),
        ],
      ),
      body: Obx(() {
        if (!eq.ready.value || eq.numBands.value == 0) {
          return const Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.equalizer_sharp, size: 56, color: AppTheme.ink12),
              SizedBox(height: 12),
              Text('EQ not ready yet',
                  style: TextStyle(color: AppTheme.ink54, fontSize: 15)),
              SizedBox(height: 6),
              Text('Play a song first, then return here',
                  style: TextStyle(color: AppTheme.ink30, fontSize: 13)),
            ]),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Presets'),
            const SizedBox(height: 10),
            _PresetChips(eq: eq),
            const SizedBox(height: 24),
            _sectionTitle('Equalizer'),
            const SizedBox(height: 12),
            _EQBands(eq: eq),
            const SizedBox(height: 24),
            _sectionTitle('Bass Boost'),
            const SizedBox(height: 8),
            _EffectSlider(
              label: 'Strength',
              unit: '',
              value: eq.bassBoost,
              min: 0,
              max: 1000,
              color: AppTheme.primary,
              enabled: eq.enabled.value,
              onChanged: (v) => eq.setBassBoost(v.round()),
            ),
            const SizedBox(height: 24),
            _sectionTitle('Pre-amp (Gain)'),
            const SizedBox(height: 8),
            _EffectSlider(
              label: 'Boost',
              unit: ' mB',
              value: eq.gain,
              min: 0,
              max: 1200,
              color: AppTheme.primary,
              enabled: eq.enabled.value,
              onChanged: (v) => eq.setGain(v.round()),
            ),
            const SizedBox(height: 24),
            _sectionTitle('Virtualizer (Surround)'),
            const SizedBox(height: 8),
            _EffectSlider(
              label: 'Strength',
              unit: '',
              value: eq.virtualizer,
              min: 0,
              max: 1000,
              color: AppTheme.blue,
              enabled: eq.enabled.value,
              onChanged: (v) => eq.setVirtualizer(v.round()),
            ),
            const SizedBox(height: 32),
          ]),
        );
      }),
    );
  }

  Widget _sectionTitle(String t) => Row(children: [
        Container(width: 10, height: 10, color: AppTheme.primary),
        const SizedBox(width: 8),
        Text(t.toUpperCase(), style: AppTheme.label.copyWith(fontSize: 12)),
      ]);
}

class _PresetChips extends StatelessWidget {
  final EqualizerController eq;
  const _PresetChips({required this.eq});

  @override
  Widget build(BuildContext context) {
    return Obx(() => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(eq.presets.length, (i) {
            final selected = eq.selectedPreset.value == i;
            return GestureDetector(
              onTap: eq.enabled.value ? () => eq.applyPreset(i) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: AppTheme.brutal(
                    color: selected ? AppTheme.primary : AppTheme.surface,
                    shadow: selected ? 3 : 0),
                child: Text(eq.presets[i].name.toUpperCase(),
                    style: AppTheme.label.copyWith(
                        color:
                            eq.enabled.value ? AppTheme.ink : AppTheme.ink30)),
              ),
            );
          }),
        ));
  }
}

class _EQBands extends StatelessWidget {
  final EqualizerController eq;
  const _EQBands({required this.eq});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final n = eq.numBands.value;
      final isEnabled = eq.enabled.value;
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: AppTheme.brutal(shadow: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(n, (i) {
            final freq = eq.centerFreqs.length > i
                ? eq.freqLabel(eq.centerFreqs[i])
                : '${i + 1}';
            final level = eq.levels.length > i ? eq.levels[i] : 0;
            final minL = eq.minLevel.value.toDouble();
            final maxL = eq.maxLevel.value.toDouble();

            return Expanded(
              child: Column(children: [
                Text(
                  '${level > 0 ? '+' : ''}${(level / 100).toStringAsFixed(0)}',
                  style: AppTheme.label.copyWith(
                      fontSize: 10,
                      color: isEnabled ? AppTheme.ink : AppTheme.ink30),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 160,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 6,
                        thumbShape: const FaderThumbShape(),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor:
                            isEnabled ? AppTheme.primary : AppTheme.ink24,
                        inactiveTrackColor: AppTheme.ink12,
                        thumbColor: AppTheme.surface,
                        disabledActiveTrackColor: AppTheme.ink24,
                        disabledThumbColor: AppTheme.background,
                      ),
                      child: Slider(
                        value: level.toDouble().clamp(minL, maxL),
                        min: minL,
                        max: maxL,
                        divisions: ((maxL - minL) / 100).round(),
                        onChanged: isEnabled
                            ? (v) => eq.setBandLevel(i, v.round())
                            : null,
                      ),
                    ),
                  ),
                ),
                Text(freq.toUpperCase(),
                    style: AppTheme.label
                        .copyWith(fontSize: 10, color: AppTheme.ink54)),
              ]),
            );
          }),
        ),
      );
    });
  }
}

class _EffectSlider extends StatelessWidget {
  final String label;
  final String unit;
  final RxInt value;
  final int min;
  final int max;
  final Color color;
  final bool enabled;
  final Function(double) onChanged;

  const _EffectSlider({
    required this.label,
    required this.unit,
    required this.value,
    required this.min,
    required this.max,
    required this.color,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() => Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: AppTheme.brutal(),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(label.toUpperCase(),
                              style: AppTheme.label
                                  .copyWith(color: AppTheme.ink54)),
                          Text('${value.value}$unit'.toUpperCase(),
                              style: AppTheme.label.copyWith(
                                  color:
                                      enabled ? AppTheme.ink : AppTheme.ink30)),
                        ]),
                    const SizedBox(height: 4),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 6,
                        thumbShape: const FaderThumbShape(),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: enabled ? color : AppTheme.ink24,
                        inactiveTrackColor: AppTheme.ink12,
                        thumbColor: AppTheme.surface,
                        disabledActiveTrackColor: AppTheme.ink24,
                        disabledThumbColor: AppTheme.background,
                      ),
                      child: Slider(
                        value: value.value.toDouble(),
                        min: min.toDouble(),
                        max: max.toDouble(),
                        onChanged: enabled ? onChanged : null,
                      ),
                    ),
                  ]),
            ),
          ]),
        ));
  }
}
