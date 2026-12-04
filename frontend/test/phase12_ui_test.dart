import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rent_mark/models/rental_item.dart';
import 'package:rent_mark/models/rental_request.dart';
import 'package:rent_mark/screens/owner_request_details_screen.dart';
import 'package:rent_mark/screens/review_form_screen.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/state/notifications_state.dart';
import 'package:rent_mark/state/rental_requests_state.dart';
import 'package:rent_mark/theme/app_theme.dart';
import 'package:rent_mark/widgets/owner_preview.dart';
import 'package:rent_mark/widgets/primary_button.dart';
import 'package:rent_mark/widgets/rental_request_card.dart';

RentalRequest _request(RentalRequestStatus status) => RentalRequest(
  id: 'request-1',
  item: const RentalItem(
    id: 'item-1',
    name: 'Community camera kit',
    icon: Icons.camera_alt,
    category: ItemCategory.electronics,
    pricePerDay: 1000000,
    rating: 4,
    availability: AvailabilityStatus.available,
    distanceKm: 0,
    community: 'Digos City',
    ownerName: 'Community Member With A Long Name',
  ),
  isRemote: true,
  renterName: 'Alex',
  startDate: DateTime(2026, 10, 5),
  endDate: DateTime(2026, 10, 7),
  requestedAt: DateTime(2026, 10, 2),
  message: '',
  status: status,
);

class _PendingRequests extends RentalRequestsState {
  final pending = Completer<void>();
  int calls = 0;
  String? reason;

  Future<void> _update(
    RentalRequest request,
    RentalRequestStatus status,
  ) async {
    calls++;
    await pending.future;
    request.status = status;
    notifyListeners();
  }

  @override
  Future<void> approve(RentalRequest request) =>
      _update(request, RentalRequestStatus.approved);

  @override
  Future<void> reject(RentalRequest request, {String reason = ''}) {
    this.reason = reason;
    return _update(request, RentalRequestStatus.rejected);
  }

  @override
  Future<void> startRental(RentalRequest request) =>
      _update(request, RentalRequestStatus.active);

  @override
  Future<void> confirmReturn(RentalRequest request) =>
      _update(request, RentalRequestStatus.completed);
}

void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
  theme: AppTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: child,
);

void main() {
  testWidgets('primary action wraps large text on a small phone', (
    tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: PrimaryButton(label: 'CREATE ACCOUNT', onPressed: () {}),
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner preview fits long names and enlarged text', (
    tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: OwnerPreview(
              ownerName: 'Community Member With A Long Name',
              ownerRating: 4.5,
              onTap: () {},
            ),
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Verified'), findsNothing);
  });

  testWidgets('five rating controls fit and have accessible labels', (
    tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(
      _app(ReviewFormScreen(request: _request(RentalRequestStatus.completed))),
    );
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Rate 5 stars'), findsOneWidget);
    await tester.tap(find.byTooltip('Rate 5 stars'));
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(5));
  });

  testWidgets('rental price and long status wrap with large text', (
    tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: RentalRequestCard(
              request: _request(RentalRequestStatus.returnRequested),
              onTap: () {},
            ),
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  for (final action in [
    (RentalRequestStatus.pending, 'APPROVE REQUEST', 'APPROVE'),
    (RentalRequestStatus.pending, 'REJECT REQUEST', 'REJECT'),
    (RentalRequestStatus.approved, 'START RENTAL', 'START RENTAL'),
    (
      RentalRequestStatus.returnRequested,
      'CONFIRM ITEM RETURN',
      'CONFIRM RETURN',
    ),
  ]) {
    testWidgets('${action.$3} waits for the server and can retry a failure', (
      tester,
    ) async {
      final requests = _PendingRequests();
      final request = _request(action.$1);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<RentalRequestsState>.value(value: requests),
            ChangeNotifierProvider(create: (_) => NotificationsState()),
          ],
          child: _app(OwnerRequestDetailsScreen(request: request)),
        ),
      );
      await tester.tap(find.text(action.$2));
      await tester.pumpAndSettle();
      if (action.$3 == 'REJECT') {
        await tester.enterText(find.byType(TextField), 'Unavailable that day');
      }
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(action.$3),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(requests.calls, 1);
      expect(find.byType(SnackBar), findsNothing);
      expect(request.status, action.$1);
      expect(tester.takeException(), isNull);
      final button = tester.widget<ButtonStyleButton>(
        find
            .ancestor(
              of: find.text(action.$2),
              matching: find.bySubtype<ButtonStyleButton>(),
            )
            .first,
      );
      expect(button.onPressed, isNull);

      requests.pending.completeError(const ApiException('Please try again.'));
      await tester.pumpAndSettle();
      expect(find.text('Please try again.'), findsOneWidget);
      expect(request.status, action.$1);
      expect(tester.takeException(), isNull);
      final retry = tester.widget<ButtonStyleButton>(
        find
            .ancestor(
              of: find.text(action.$2),
              matching: find.bySubtype<ButtonStyleButton>(),
            )
            .first,
      );
      expect(retry.onPressed, isNotNull);
    });
  }

  testWidgets(
    'owner success is shown only after the server accepts the action',
    (tester) async {
      final requests = _PendingRequests();
      final request = _request(RentalRequestStatus.pending);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<RentalRequestsState>.value(value: requests),
            ChangeNotifierProvider(create: (_) => NotificationsState()),
          ],
          child: _app(OwnerRequestDetailsScreen(request: request)),
        ),
      );
      await tester.tap(find.text('APPROVE REQUEST'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('APPROVE'));
      await tester.pump();
      expect(find.text('Rental request approved.'), findsNothing);
      requests.pending.complete();
      await tester.pumpAndSettle();
      expect(request.status, RentalRequestStatus.approved);
      expect(find.text('Rental request approved.'), findsOneWidget);
      expect(find.text('START RENTAL'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
