import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tenis_amigos/features/notifications/data/supabase_notification_repository.dart';
import 'package:tenis_amigos/features/notifications/domain/notification.dart';

void main() {
  late SupabaseClient client;

  tearDown(() {
    client.dispose();
  });

  SupabaseNotificationRepository repositoryReturning(
    List<Map<String, dynamic>> rows,
  ) {
    final MockClient httpClient = MockClient(
      (http.Request request) async => http.Response(
        jsonEncode(rows),
        200,
        request: request,
        headers: <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      ),
    );

    client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      httpClient: httpClient,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    return SupabaseNotificationRepository(client);
  }

  Map<String, dynamic> notificationRow({
    required String id,
    String? matchId,
    String? readAt,
  }) {
    return <String, dynamic>{
      'id': id,
      'user_id': 'user-1',
      'type': 'invitation_received',
      'match_id': matchId,
      'title': 'Nueva invitación',
      'body': 'Te invitaron a un partido.',
      'data': <String, dynamic>{'matchId': matchId},
      'read_at': readAt,
      'created_at': '2026-11-21T10:30:00+00:00',
    };
  }

  test('conserva el match_id para abrir el partido desde el aviso', () async {
    final SupabaseNotificationRepository repository = repositoryReturning(
      <Map<String, dynamic>>[
        notificationRow(id: 'n1', matchId: 'match-1'),
      ],
    );

    final List<AppNotification> notifications =
        await repository.fetchNotifications();

    expect(notifications, hasLength(1));
    expect(notifications.single.matchId, 'match-1');
    expect(notifications.single.isUnread, isTrue);
    expect(notifications.single.type, NotificationType.invitationReceived);
  });

  test('un aviso sin partido queda sin matchId y sigue sin leer', () async {
    final SupabaseNotificationRepository repository = repositoryReturning(
      <Map<String, dynamic>>[notificationRow(id: 'n2')],
    );

    final List<AppNotification> notifications =
        await repository.fetchNotifications();

    expect(notifications.single.matchId, isNull);
    expect(notifications.single.isUnread, isTrue);
  });

  test('respeta la fecha de lectura devuelta por la base de datos', () async {
    final SupabaseNotificationRepository repository = repositoryReturning(
      <Map<String, dynamic>>[
        notificationRow(
          id: 'n3',
          matchId: 'match-1',
          readAt: '2026-11-21T12:00:00+00:00',
        ),
      ],
    );

    final List<AppNotification> notifications =
        await repository.fetchNotifications();

    expect(notifications.single.isUnread, isFalse);
    expect(notifications.single.readAt, isNotNull);
  });
}
