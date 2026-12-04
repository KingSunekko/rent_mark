import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/models/owner_listing.dart';
import 'package:rent_mark/models/rental_item.dart';
import 'package:rent_mark/screens/add_edit_item_screen.dart';
import 'package:rent_mark/theme/app_theme.dart';

OwnerListing _listing() => OwnerListing(
  id: 'item-1',
  name: 'Camera',
  category: ItemCategory.electronics,
  pricePerDay: 500,
  description: 'Camera for community events.',
  condition: 'Good',
  availability: AvailabilityStatus.available,
  imageUrl: '',
  community: 'Davao Community',
  city: 'Davao City',
  barangay: 'Matina',
  meetingPoint: 'Barangay hall',
  pickupInstructions: 'Meet at the main entrance.',
);

const _locationLabels = [
  'City / Municipality',
  'Barangay',
  'Public meeting point',
  'Pickup instructions',
];

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _showField(WidgetTester tester, String label) async {
  final scrollable = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(_field(label), 200, scrollable: scrollable);
  await tester.ensureVisible(_field(label));
  await tester.pumpAndSettle();
}

Widget _app({OwnerListing? item, double textScale = 1}) => MaterialApp(
  theme: AppTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
      disableAnimations: true,
    ),
    child: child!,
  ),
  home: AddEditItemScreen(item: item, community: 'Davao Community'),
);

void main() {
  testWidgets('editing loads the saved location into editable fields', (
    tester,
  ) async {
    await tester.pumpWidget(_app(item: _listing()));

    const expectedValues = [
      'Davao City',
      'Matina',
      'Barangay hall',
      'Meet at the main entrance.',
    ];
    for (var index = 0; index < _locationLabels.length; index++) {
      final label = _locationLabels[index];
      await _showField(tester, label);
      expect(
        tester.widget<TextFormField>(_field(label)).controller!.text,
        expectedValues[index],
      );
      await tester.enterText(_field(label), 'Updated ${expectedValues[index]}');
    }
    await _showField(tester, 'City / Municipality');
    expect(
      tester
          .widget<TextFormField>(_field('City / Municipality'))
          .controller!
          .text,
      'Updated Davao City',
    );
  });

  testWidgets('new listing location fields are blank and optional', (
    tester,
  ) async {
    await tester.pumpWidget(_app());

    for (final label in _locationLabels) {
      await _showField(tester, label);
      expect(tester.widget<TextFormField>(_field(label)).controller!.text, '');
      expect(
        tester.state<FormFieldState<String>>(_field(label)).validate(),
        isTrue,
      );
    }
  });

  testWidgets('location inputs reject values longer than the API allows', (
    tester,
  ) async {
    await tester.pumpWidget(_app(item: _listing()));

    const limits = [120, 120, 200, 1000];
    for (var index = 0; index < _locationLabels.length; index++) {
      final label = _locationLabels[index];
      await _showField(tester, label);
      final controller = tester
          .widget<TextFormField>(_field(label))
          .controller!;
      controller.text = 'x' * (limits[index] + 1);
      await tester.pump();
      expect(
        tester.state<FormFieldState<String>>(_field(label)).validate(),
        isFalse,
      );
      controller.text = 'x' * limits[index];
      await tester.pump();
      expect(
        tester.state<FormFieldState<String>>(_field(label)).validate(),
        isTrue,
      );
    }
  });

  for (final size in [const Size(375, 667), const Size(667, 375)]) {
    testWidgets('location fields fit at $size with enlarged text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app(item: _listing(), textScale: 2));

      for (final label in _locationLabels) {
        await _showField(tester, label);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
