import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rent_mark/models/app_notification.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/screens/notifications_screen.dart';
import 'package:rent_mark/state/notifications_state.dart';
import 'package:rent_mark/theme/app_theme.dart';

void main() {
  Future<NotificationsState> open(WidgetTester tester) async {
    final state = NotificationsState()
      ..add(
        audience: UserRole.renter,
        title: 'Rental update',
        message: 'Your request was approved.',
        kind: NotificationKind.status,
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const NotificationsScreen(role: UserRole.renter),
        ),
      ),
    );
    await tester.tap(find.text('MARK ALL READ'));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('Mark-all confirmation fades away after four seconds', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('All notifications marked as read.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Undo restores unread notifications before the timeout', (
    tester,
  ) async {
    final state = await open(tester);
    expect(state.unreadFor(UserRole.renter), 0);
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(state.unreadFor(UserRole.renter), 1);
    expect(find.byType(SnackBar), findsNothing);
  });
}
