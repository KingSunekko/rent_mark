import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rent_mark/screens/search_screen.dart';
import 'package:rent_mark/state/auth_state.dart';
import 'package:rent_mark/state/reviews_state.dart';
import 'package:rent_mark/theme/app_theme.dart';

void main() {
  testWidgets('Submitted searches appear in history and can be reused', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthState()),
          ChangeNotifierProvider(create: (_) => ReviewsState()),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Camera');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Camera',
    );
    await tester.enterText(find.byType(TextField), 'Unsubmitted');
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Unsubmitted'), findsNothing);
    expect(find.text('Camera'), findsOneWidget);
  });
}
