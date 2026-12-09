import 'package:flutter/material.dart';

import '../../services/theme_controller.dart';

/// Appearance settings: light/dark mode and the app colour palette, with a
/// custom colour picker. Available to every user on their own device.
class ColorPaletteSection extends StatelessWidget {
  const ColorPaletteSection({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.themeMode,
      builder: (context, mode, _) => ValueListenableBuilder<Color>(
        valueListenable: ThemeController.accentColor,
        builder: (context, selected, _) {
          final scheme = Theme.of(context).colorScheme;
          final selectedName = ThemeController.accentName;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _ReadabilityControls(),
                const SizedBox(height: 22),
                Text('Mode', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode_outlined, size: 18),
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode_outlined, size: 18),
                        label: Text('Dark'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto_outlined, size: 18),
                        label: Text('Device'),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (value) =>
                        ThemeController.setTheme(value.first),
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Colour',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      selectedName,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Used for buttons, headers and highlights on this device.',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 14,
                  children: [
                    for (final entry in ThemeController.accentChoices.entries)
                      _Swatch(
                        name: entry.key,
                        color: entry.value,
                        selected: entry.value.toARGB32() == selected.toARGB32(),
                        onTap: () => ThemeController.setAccent(entry.key),
                      ),
                    _CustomSwatch(
                      selected: selectedName == 'Custom',
                      color: selected,
                      onTap: () => _openCustomPicker(context, selected),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _PalettePreview(color: selected),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCustomPicker(BuildContext context, Color current) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (_) => _CustomColorDialog(initial: current),
    );
    if (picked != null) await ThemeController.setCustomAccent(picked);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$name colour',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 64,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? scheme.onSurface : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: selected ? 1 : 0,
                    child: const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomSwatch extends StatelessWidget {
  const _CustomSwatch({
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Choose a custom colour',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 64,
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? scheme.onSurface : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? color : null,
                    gradient: selected
                        ? null
                        : const SweepGradient(
                            colors: [
                              Color(0xFFB4325A),
                              Color(0xFFB4501C),
                              Color(0xFF8A6116),
                              Color(0xFF13795B),
                              Color(0xFF1D5FA8),
                              Color(0xFF7A3E8E),
                              Color(0xFFB4325A),
                            ],
                          ),
                  ),
                  child: Icon(
                    selected ? Icons.check_rounded : Icons.add_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Custom',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small sample of the app in the chosen colour, so people see the
/// result before leaving Settings.
class _PalettePreview extends StatelessWidget {
  const _PalettePreview({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Color.lerp(color, Colors.black, .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total receivable',
                    style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 12),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '₹2,23,150',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Save',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initial});

  final Color initial;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late double _hue;
  late double _saturation;
  late double _shade;

  @override
  void initState() {
    super.initState();
    final hsl = HSLColor.fromColor(widget.initial);
    _hue = hsl.hue;
    _saturation = hsl.saturation.clamp(.25, 1.0);
    _shade = hsl.lightness.clamp(.15, .45);
  }

  Color get _color => ThemeController.readableAccent(
    HSLColor.fromAHSL(1, _hue, _saturation, _shade).toColor(),
  );

  Widget _track(List<Color> colors) => Container(
    height: 10,
    margin: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      gradient: LinearGradient(colors: colors),
    ),
  );

  Widget _slider({
    required String label,
    required double value,
    required double min,
    required double max,
    required List<Color> track,
    required ValueChanged<double> onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      Stack(
        alignment: Alignment.center,
        children: [
          _track(track),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 0,
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
              thumbColor: Colors.white,
              overlayColor: _color.withValues(alpha: .15),
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 11,
                elevation: 2,
              ),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              label: label,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final hues = [
      for (var h = 0; h <= 360; h += 60)
        HSLColor.fromAHSL(1, h.toDouble(), _saturation, _shade).toColor(),
    ];
    return AlertDialog(
      title: const Text('Custom colour'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 72,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _color,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text(
                'Sample button',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(height: 20),
            _slider(
              label: 'Colour',
              value: _hue,
              min: 0,
              max: 359,
              track: hues,
              onChanged: (v) => setState(() => _hue = v),
            ),
            const SizedBox(height: 12),
            _slider(
              label: 'Strength',
              value: _saturation,
              min: .25,
              max: 1,
              track: [
                HSLColor.fromAHSL(1, _hue, .25, _shade).toColor(),
                HSLColor.fromAHSL(1, _hue, 1, _shade).toColor(),
              ],
              onChanged: (v) => setState(() => _saturation = v),
            ),
            const SizedBox(height: 12),
            _slider(
              label: 'Shade',
              value: _shade,
              min: .15,
              max: .45,
              track: [
                HSLColor.fromAHSL(1, _hue, _saturation, .15).toColor(),
                HSLColor.fromAHSL(1, _hue, _saturation, .45).toColor(),
              ],
              onChanged: (v) => setState(() => _shade = v),
            ),
            const SizedBox(height: 8),
            Text(
              'Very light colours are darkened slightly so text on buttons stays readable.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _color),
          child: const Text('Use this colour'),
        ),
      ],
    );
  }
}

/// Text size and contrast, for people who find small grey text hard to read.
class _ReadabilityControls extends StatelessWidget {
  const _ReadabilityControls();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ThemeController.textScale,
        ThemeController.highContrast,
      ]),
      builder: (context, _) {
        final current = ThemeController.textScale.value;
        final nearest = ThemeController.textScaleChoices.values.reduce(
          (a, b) => (a - current).abs() <= (b - current).abs() ? a : b,
        );
        final label = ThemeController.textScaleChoices.entries
            .firstWhere((e) => e.value == nearest)
            .key;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Text size',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [
                  for (final entry in ThemeController.textScaleChoices.entries)
                    ButtonSegment(
                      value: entry.value,
                      tooltip: entry.key,
                      label: Text(
                        'Aa',
                        semanticsLabel: entry.key,
                        style: TextStyle(
                          fontSize: 13 * entry.value,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
                selected: {nearest},
                onSelectionChanged: (value) =>
                    ThemeController.setTextScale(value.first),
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: ThemeController.highContrast.value,
              onChanged: ThemeController.setHighContrast,
              title: const Text('High contrast text'),
              subtitle: const Text(
                'Makes grey text and outlines darker and easier to read',
              ),
            ),
          ],
        );
      },
    );
  }
}
