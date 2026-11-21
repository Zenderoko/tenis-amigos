import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tenis_amigos/core/errors/app_failure.dart';
import 'package:tenis_amigos/features/auth/domain/auth_user.dart';
import 'package:tenis_amigos/features/auth/presentation/auth_controller.dart';
import 'package:tenis_amigos/features/notifications/data/notification_repository.dart';
import 'package:tenis_amigos/features/notifications/data/notification_service.dart';
import 'package:tenis_amigos/features/notifications/data/notifications_realtime.dart';
import 'package:tenis_amigos/features/notifications/domain/notification.dart';
import 'package:tenis_amigos/features/notifications/presentation/notifications_providers.dart';

void main() {
  final DateTime now = DateTime(2026, 11, 21, 10, 30);

  AppNotification buildNotification(
    String id, {
    NotificationType type = NotificationType.invitationReceived,
    DateTime? readAt,
  }) {
    return AppNotification(
      id: id,
      userId: 'current-user',
      type: type,
      matchId: 'match-1',
      title: 'Aviso $id',
      body: 'Cuerpo del aviso $id',
      readAt: readAt,
      createdAt: now,
    );
  }

  group('NotificationType', () {
    test('mapea los valores de la base de datos', () {
      expect(
        NotificationType.fromValue('invitation_received'),
        NotificationType.invitationReceived,
      );
      expect(
        NotificationType.fromValue('match_reminder'),
        NotificationType.matchReminder,
      );
    });

    test('un valor desconocido no se confunde con un aviso real', () {
      expect(NotificationType.fromValue('otro'), NotificationType.unknown);
    });
  });

  group('AppNotification', () {
    test('copyWith solo cambia la fecha de lectura', () {
      final AppNotification notification = buildNotification('n1');
      final AppNotification read = notification.copyWith(readAt: now);

      expect(notification.isUnread, isTrue);
      expect(read.isUnread, isFalse);
      expect(read.id, notification.id);
      expect(read.title, notification.title);
      expect(read.body, notification.body);
      expect(read.matchId, notification.matchId);
      expect(read.createdAt, notification.createdAt);
    });
  });

  group('NotificationsNotifier', () {
    late ProviderContainer container;
    late _FakeNotificationRepository repository;
    late _FakeNotificationsRealtime realtime;

    setUp(() {
      repository = _FakeNotificationRepository(<AppNotification>[
        buildNotification('n1'),
        buildNotification('n2', readAt: now),
      ]);
      realtime = _FakeNotificationsRealtime();
      container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
          notificationRepositoryProvider.overrideWithValue(repository),
          notificationsRealtimeProvider.overrideWithValue(realtime),
          notificationServiceProvider.overrideWithValue(
            const NoOpNotificationService(),
          ),
        ],
      );
    });

    tearDown(() => container.dispose());

    test('carga los avisos y cuenta los no leídos', () async {
      await container.read(notificationsProvider.future);
      final AsyncValue<List<AppNotification>> state =
          container.read(notificationsProvider);

      expect(state.value, hasLength(2));
      expect(container.read(unreadNotificationsCountProvider), 1);
    });

    test('marcar leído actualiza el estado de forma optimista', () async {
      await container.read(notificationsProvider.future);
      await container.read(notificationsProvider.notifier).markRead('n1');

      expect(repository.readIds, <String>['n1']);
      expect(container.read(unreadNotificationsCountProvider), 0);
    });

    test('marcar todo como leído llama a la RPC', () async {
      await container.read(notificationsProvider.future);
      await container.read(notificationsProvider.notifier).markAllRead();

      expect(repository.markAllCalls, 1);
      expect(container.read(unreadNotificationsCountProvider), 0);
    });

    test('Realtime vuelve a cargar los avisos', () async {
      await container.read(notificationsProvider.future);
      repository.notifications = <AppNotification>[
        buildNotification('n1'),
        buildNotification('n2'),
        buildNotification('n3'),
      ];

      realtime.emit();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(notificationsProvider).value, hasLength(3));
      expect(container.read(unreadNotificationsCountProvider), 3);
    });

    test('un error de carga se expone como AsyncError', () async {
      repository.fetchFailure = const AppFailure('Sin avisos', code: 'test');

      container.read(notificationsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(notificationsProvider).hasError, isTrue);
    });
  });
}

class _FakeAuthController extends AuthController {
  @override
  Future<AuthUser?> build() async {
    return const AuthUser(id: 'current-user', email: 'me@example.com');
  }
}

class _FakeNotificationsRealtime implements NotificationsRealtime {
  void Function()? _onChanged;

  @override
  void start(void Function() onChanged) {
    _onChanged = onChanged;
  }

  @override
  void stop() {
    _onChanged = null;
  }

  void emit() => _onChanged?.call();
}

class _FakeNotificationRepository implements NotificationRepository {
  _FakeNotificationRepository(this.notifications);

  List<AppNotification> notifications;
  AppFailure? fetchFailure;
  final List<String> readIds = <String>[];
  int markAllCalls = 0;

  @override
  Future<List<AppNotification>> fetchNotifications() async {
    final AppFailure? failure = fetchFailure;
    if (failure != null) throw failure;
    return notifications;
  }

  @override
  Future<void> markRead(String id) async {
    readIds.add(id);
  }

  @override
  Future<void> markAllRead() async {
    markAllCalls++;
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {}
}
