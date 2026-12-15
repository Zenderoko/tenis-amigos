import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tenis_amigos/app/router.dart';
import 'package:tenis_amigos/features/auth/domain/auth_user.dart';
import 'package:tenis_amigos/features/auth/presentation/auth_controller.dart';
import 'package:tenis_amigos/features/notifications/data/notification_repository.dart';
import 'package:tenis_amigos/features/notifications/data/notification_service.dart';
import 'package:tenis_amigos/features/notifications/data/notifications_realtime.dart';
import 'package:tenis_amigos/features/notifications/domain/notification.dart';
import 'package:tenis_amigos/features/notifications/presentation/notifications_providers.dart';
import 'package:tenis_amigos/features/notifications/presentation/notifications_screen.dart';
import 'package:tenis_amigos/features/notifications/presentation/widgets/notifications_bell.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  final DateTime now = DateTime(2026, 11, 21, 10, 30);

  AppNotification buildNotification(String id, {DateTime? readAt}) {
    return AppNotification(
      id: id,
      userId: 'current-user',
      type: NotificationType.invitationReceived,
      matchId: 'match-1',
      title: 'Aviso $id',
      body: 'Cuerpo del aviso $id',
      readAt: readAt,
      createdAt: now,
    );
  }

  GoRouter buildRouter() {
    return GoRouter(
      initialLocation: AppRoutes.notifications,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.notifications,
          builder: (BuildContext context, GoRouterState state) =>
              const NotificationsScreen(),
        ),
        GoRoute(
          path: '${AppRoutes.matchDetail}/:id',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            body: Text('Detalle ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
  }

  Future<void> pumpAvisos(
    WidgetTester tester,
    _FakeNotificationRepository repository, {
    Widget? home,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
          notificationRepositoryProvider.overrideWithValue(repository),
          notificationsRealtimeProvider.overrideWithValue(
            _FakeNotificationsRealtime(),
          ),
          notificationServiceProvider.overrideWithValue(
            const NoOpNotificationService(),
          ),
        ],
        child: home ?? MaterialApp.router(routerConfig: buildRouter()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('muestra el estado vacío', (WidgetTester tester) async {
    await pumpAvisos(tester, _FakeNotificationRepository(<AppNotification>[]));

    expect(find.text('Avisos'), findsWidgets);
    expect(find.text('Sin avisos'), findsOneWidget);
    expect(find.text('Marcar todo leído'), findsNothing);
  });

  testWidgets('abre el partido y marca el aviso como leído', (
    WidgetTester tester,
  ) async {
    final _FakeNotificationRepository repository = _FakeNotificationRepository(
      <AppNotification>[buildNotification('n1')],
    );

    await pumpAvisos(tester, repository);

    expect(find.text('Aviso n1'), findsOneWidget);
    expect(find.text('Marcar todo leído'), findsOneWidget);

    await tester.tap(find.text('Aviso n1'));
    await tester.pumpAndSettle();

    expect(repository.readIds, <String>['n1']);
    expect(find.text('Detalle match-1'), findsOneWidget);
  });

  testWidgets('un aviso sin partido no navega y solo se marca leído', (
    WidgetTester tester,
  ) async {
    final _FakeNotificationRepository repository = _FakeNotificationRepository(
      <AppNotification>[
        AppNotification(
          id: 'n-sin-partido',
          userId: 'current-user',
          type: NotificationType.matchReminder,
          title: 'Recordatorio',
          body: 'Tu partido empieza pronto.',
          createdAt: now,
        ),
      ],
    );

    await pumpAvisos(tester, repository);

    await tester.tap(find.text('Recordatorio'));
    await tester.pumpAndSettle();

    expect(repository.readIds, <String>['n-sin-partido']);
    expect(find.text('Detalle match-1'), findsNothing);
    expect(find.text('Avisos'), findsWidgets);
  });

  testWidgets('marca todos los avisos como leídos', (
    WidgetTester tester,
  ) async {
    final _FakeNotificationRepository repository = _FakeNotificationRepository(
      <AppNotification>[
        buildNotification('n1'),
        buildNotification('n2'),
      ],
    );

    await pumpAvisos(tester, repository);
    await tester.tap(find.text('Marcar todo leído'));
    await tester.pumpAndSettle();

    expect(repository.markAllCalls, 1);
  });

  testWidgets('la campana muestra los avisos sin leer', (
    WidgetTester tester,
  ) async {
    final _FakeNotificationRepository repository = _FakeNotificationRepository(
      <AppNotification>[
        buildNotification('n1'),
        buildNotification('n2', readAt: now),
      ],
    );

    await pumpAvisos(
      tester,
      repository,
      home: MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: const <Widget>[NotificationsBell()],
          ),
        ),
      ),
    );

    expect(find.byTooltip('Avisos'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });
}

class _FakeAuthController extends AuthController {
  @override
  Future<AuthUser?> build() async {
    return const AuthUser(id: 'current-user', email: 'me@example.com');
  }
}

class _FakeNotificationsRealtime implements NotificationsRealtime {
  @override
  void start(void Function() onChanged) {}

  @override
  void stop() {}
}

class _FakeNotificationRepository implements NotificationRepository {
  _FakeNotificationRepository(this.notifications);

  List<AppNotification> notifications;
  final List<String> readIds = <String>[];
  int markAllCalls = 0;

  @override
  Future<List<AppNotification>> fetchNotifications() async => notifications;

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
