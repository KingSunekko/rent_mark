import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/theme/app_theme.dart';

void main() {
  testWidgets('Search filter labels remain readable on their chip surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Wrap(
            children: [
              for (final label in ['Search: Kalbo', 'available', 'Electronics'])
                InputChip(label: Text(label), onDeleted: () {}),
            ],
          ),
        ),
      ),
    );
    for (final label in ['Search: Kalbo', 'available', 'Electronics']) {
      final richText = find.descendant(
        of: find.text(label),
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(richText);
      // The text engine paints white when no color is supplied.
      final color = paragraph.text.style?.color ?? Colors.white;
      final luminance = color.computeLuminance();
      final background = AppColors.surface.computeLuminance();
      final contrast = (background + .05) / (luminance + .05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: label);
    }
  });
}
