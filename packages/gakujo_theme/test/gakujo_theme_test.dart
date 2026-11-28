import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';

void main() {
  test('shares the neutral scheme, toolbar border and caller typography', () {
    final theme = gakujoTheme(
      platform: TargetPlatform.windows,
      fontFamily: 'Preview',
      fontFamilyFallback: const ['Fallback'],
    );
    expect(theme.colorScheme.primary, const Color(0xff276749));
    expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
    expect(
      theme.appBarTheme.shape,
      Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
    );
    expect(theme.visualDensity, VisualDensity.compact);
    expect(
      theme.dialogTheme.constraints,
      const BoxConstraints(minWidth: 280, maxWidth: 560),
    );
    expect(
      theme.chipTheme.selectedColor,
      theme.colorScheme.surfaceContainerHigh,
    );
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Preview');
    expect(theme.textTheme.bodyMedium!.fontFamilyFallback, ['Fallback']);
    expect(
      gakujoTheme(platform: TargetPlatform.android).visualDensity,
      ThemeData().visualDensity,
    );
  });
}
