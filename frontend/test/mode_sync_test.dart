import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/models/rental_request.dart';
import 'package:rent_mark/models/app_notification.dart';
import 'package:rent_mark/services/rental_request_api_service.dart';
import 'package:rent_mark/services/notification_api_service.dart';
import 'package:rent_mark/services/item_api_service.dart';
import 'package:rent_mark/state/rental_requests_state.dart';
import 'package:rent_mark/state/notifications_state.dart';

import 'rental_request_backend_test.dart' show record;

class ModeRequests extends RentalRequestApiService {
  final loads = <UserRole?, Completer<List<RentalRequest>>>{};
  final write = Completer<RentalRequest>();
  @override
  Future<List<RentalRequest>> list(String token, {UserRole? mode}) =>
      (loads[mode] = Completer<List<RentalRequest>>()).future;
  @override
  Future<RentalRequest> create(String token, RentalRequest draft, String key) =>
      write.future;
}

class ModeNotifications extends NotificationApiService {
  final loads = <UserRole, Completer<List<AppNotification>>>{};
  final write = Completer<void>();
  @override
  Future<List<AppNotification>> list(String token, UserRole mode) =>
      (loads[mode] = Completer<List<AppNotification>>()).future;
  @override
  Future<void> update(
    String token,
    String id, {
    bool? isRead,
    bool? isDeleted,
  }) => write.future;
}

AppNotification note(String id, UserRole audience) => AppNotification(
  id: id,
  audience: audience,
  title: 'Notice',
  message: 'Message',
  kind: NotificationKind.status,
  createdAt: DateTime(2026),
  isRemote: true,
  userId: 'account',
);

class NotificationTransport extends ItemApiService {
  @override
  Future<dynamic> requestJson(
    String method,
    String path,
    String token, {
    Map<String, Object>? body,
  }) async => [
    for (final audience in ['renter', 'owner', null])
      {
        'id': audience ?? 'system',
        'audience': audience,
        'user_id': 'account',
        'title': 'Notice',
        'message': 'Message',
        'kind': 'system',
        'is_read': audience == 'owner',
        'created_at': '2026-10-02T00:00:00Z',
      },
  ];
}

void main() {
  test(
    'late notification load cannot replace the newly selected audience',
    () async {
      final api = ModeNotifications();
      final state = NotificationsState(api: api);
      state.configureSession('token', 'account', UserRole.renter);
      state.configureSession('token', 'account', UserRole.owner);
      api.loads[UserRole.owner]!.complete([note('new', UserRole.owner)]);
      await Future<void>.delayed(Duration.zero);
      api.loads[UserRole.renter]!.complete([note('old', UserRole.renter)]);
      await Future<void>.delayed(Duration.zero);
      expect(state.forRole(UserRole.owner).single.id, 'new');
      expect(state.forRole(UserRole.renter), isEmpty);
    },
  );
  test(
    'failed dismissal from previous mode cannot restore an old notification',
    () async {
      final api = ModeNotifications();
      final state = NotificationsState(api: api);
      state.configureSession('token', 'account', UserRole.renter);
      final original = note('old', UserRole.renter);
      api.loads[UserRole.renter]!.complete([original]);
      await Future<void>.delayed(Duration.zero);
      final dismissal = state.remove(original);
      state.configureSession('token', 'account', UserRole.owner);
      api.loads[UserRole.owner]!.complete([note('new', UserRole.owner)]);
      await Future<void>.delayed(Duration.zero);
      api.write.completeError(Exception('late failure'));
      await dismissal;
      expect(state.forRole(UserRole.renter), isEmpty);
      expect(state.error, isNull);
    },
  );
  test(
    'request lists explicitly send active mode and reject old loads and writes',
    () async {
      final api = ModeRequests();
      final state = RentalRequestsState(api: api);
      state.configureSession('token', 'account', UserRole.renter);
      final submit = state.submitRequest(
        RentalRequest.fromJson(record('write')),
        'key',
      );
      state.configureSession('token', 'account', UserRole.owner);
      api.loads[UserRole.owner]!.complete([
        RentalRequest.fromJson(record('owner-view')),
      ]);
      await Future<void>.delayed(Duration.zero);
      api.loads[UserRole.renter]!.complete([
        RentalRequest.fromJson(record('old-view')),
      ]);
      api.write.complete(RentalRequest.fromJson(record('write')));
      await submit;
      expect(state.requests.map((r) => r.id), ['owner-view']);
      expect(state.isLoading, false);
    },
  );
  test('notification audiences retain account read state and system appears in either mode', () async {
    final api = NotificationApiService(transport: NotificationTransport());
    for (final mode in [UserRole.renter, UserRole.owner]) {
      final state = NotificationsState(api: api);
      state.configureSession('token', 'account', mode);
      await Future<void>.delayed(Duration.zero);
      expect(
        state.forRole(mode).map((n) => n.id),
        containsAll([mode.name, 'system']),
      );
      expect(state.forRole(mode).length, 2);
      expect(state.unreadFor(mode), mode == UserRole.owner ? 1 : 2);
    }
  });
  test(
    'late notification loads and failed writes cannot affect the new mode',
    () async {
      final api = ModeNotifications();
      final state = NotificationsState(api: api);
      state.configureSession('token', 'account', UserRole.renter);
      final original = note('old', UserRole.renter);
      api.loads[UserRole.renter]!.complete([original]);
      await Future<void>.delayed(Duration.zero);
      final write = state.markRead(original);
      state.configureSession('token', 'account', UserRole.owner);
      api.loads[UserRole.owner]!.complete([note('new', UserRole.owner)]);
      await Future<void>.delayed(Duration.zero);
      api.write.completeError(Exception('late failure'));
      await write;
      expect(state.error, isNull);
      expect(state.forRole(UserRole.owner).single.id, 'new');
    },
  );
}
