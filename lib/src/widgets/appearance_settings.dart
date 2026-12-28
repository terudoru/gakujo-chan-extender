import 'package:flutter/material.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../gakujo_local_prefs_store.dart';
import 'settings_picker_row.dart';
import 'settings_search.dart';
import 'settings_sections.dart';

String _hex(int rgb) =>
    (rgb & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();

class AppearanceSettingsSection extends StatelessWidget {
  const AppearanceSettingsSection({
    super.key,
    required this.appearance,
    required this.onChanged,
  });

  final GakujoAppearance appearance;
  final ValueChanged<GakujoAppearance Function(GakujoAppearance)> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = appearance.accent;
    return SettingsSearchColumn.rows(
      children: [
        SettingsRadioGroup<bool>(
          heading: 'テーマ',
          searchAlias: '外観 フォント Mochiy Pop One LINE Seed JP',
          groupValue: appearance.kawaii,
          values: const [false, true],
          labelFor: (value) => value ? 'kawaii' : '標準',
          onChanged: (value) {
            if (value != null) onChanged((old) => old.select(kawaii: value));
          },
        ),
        SettingsPickerRow(
          icon: LucideIcons.palette,
          label: 'テーマカラー',
          searchAlias: '色 配色 初期色に戻す リセット',
          value: accent == null ? '初期色' : '#${_hex(accent)}',
          onPressed: () async {
            final initial = accent == null
                ? Theme.of(context).colorScheme.primary
                : Color(0xff000000 | accent);
            final result = await showGakujoDialog<({int? rgb})>(
              context: context,
              builder: (_) => _ColorDialog(initial: initial),
            );
            if (result != null && context.mounted) {
              onChanged(
                (old) =>
                    old.withColor(result.rgb, forKawaii: appearance.kawaii),
              );
            }
          },
        ),
        SettingsSwitchTile(
          label: '学情サイトにもテーマを適用',
          subtitle: const SettingsSearchLabel('サイトの色とフォントをアプリに合わせる'),
          value: appearance.matchSite,
          onChanged: (value) =>
              onChanged((old) => old.select(matchSite: value)),
        ),
      ],
    );
  }
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({required this.initial});
  final Color initial;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hexInput = TextEditingController(
    text: _hex(widget.initial.toARGB32()),
  );
  bool _valid = true;
  int get _rgb => _hsv.toColor().toARGB32() & 0xffffff;

  @override
  void dispose() {
    _hexInput.dispose();
    super.dispose();
  }

  void _choose(HSVColor next) {
    setState(() {
      _hsv = next;
      _valid = true;
      _hexInput.text = _hex(_rgb);
    });
  }

  void _type(String value) {
    final digits = value.trim().replaceFirst(RegExp('^#'), '');
    setState(() {
      _valid = digits.length == 6 && !digits.contains(RegExp('[^0-9a-fA-F]'));
      if (_valid) {
        _hsv = HSVColor.fromColor(
          Color(0xff000000 | int.parse(digits, radix: 16)),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GakujoAlertDialog(
      title: const Text('テーマカラー'),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _colorField(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Semantics(
                label: '色相',
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    thumbColor: _hue(_hsv.hue),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        height: 12,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          gradient: LinearGradient(
                            colors: [
                              for (var i = 0; i <= 6; i++) _hue(i * 60.0),
                            ],
                          ),
                        ),
                      ),
                      Slider(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        value: _hsv.hue,
                        max: 360,
                        onChanged: (hue) => _choose(_hsv.withHue(hue)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TextField(
              controller: _hexInput,
              onChanged: _type,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'カラーコード',
                hintText: '例　#A43B66',
                errorText: _valid ? null : '6桁の16進数で入力してください',
                suffixIcon: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: _swatch(_hsv.toColor(), colors.outline),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '読みやすい明るさに自動調整します。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.pop(context, (rgb: null)),
                child: const Text('初期色に戻す'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: _valid ? () => Navigator.pop(context, (rgb: _rgb)) : null,
          child: const Text('適用'),
        ),
      ],
    );
  }

  Color _hue(double hue) => HSVColor.fromAHSV(1, hue, 1, 1).toColor();

  Widget _swatch(Color color, Color border) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      border: Border.all(color: border, width: 2),
      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 3)],
    ),
  );

  Widget _colorField() => SizedBox(
    height: 154,
    child: LayoutBuilder(
      builder: (context, constraints) {
        void pick(Offset p) => _choose(
          _hsv
              .withSaturation((p.dx / constraints.maxWidth).clamp(0.0, 1.0))
              .withValue((1 - p.dy / constraints.maxHeight).clamp(0.0, 1.0)),
        );
        return GestureDetector(
          onTapDown: (event) => pick(event.localPosition),
          onPanUpdate: (event) => pick(event.localPosition),
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.white, _hue(_hsv.hue)],
                    ),
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: constraints.maxWidth * _hsv.saturation - 11,
                top: constraints.maxHeight * (1 - _hsv.value) - 11,
                child: _swatch(_hsv.toColor(), Colors.white),
              ),
            ],
          ),
        );
      },
    ),
  );
}
