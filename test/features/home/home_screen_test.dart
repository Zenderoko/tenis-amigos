import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tenis_amigos/features/auth/domain/auth_user.dart';
import 'package:tenis_amigos/features/auth/presentation/auth_controller.dart';
import 'package:tenis_amigos/features/calendar/presentation/calendar_screen.dart';
import 'package:tenis_amigos/features/home/presentation/home_screen.dart';
import 'package:tenis_amigos/features/matches/data/match_repository.dart';
import 'package:tenis_amigos/features/matches/data/matches_realtime.dart';
import 'package:tenis_amigos/features/matches/domain/match.dart';
import 'package:tenis_amigos/features/matches/presentation/matches_providers.dart';
import 'package:tenis_amigos/features/notifications/data/notification_repository.dart';
import 'package:tenis_amigos/features/notifications/data/notification_service.dart';
import 'package:tenis_amigos/features/notifications/data/notifications_realtime.dart';
import 'package:tenis_amigos/features/notifications/domain/notification.dart';
import 'package:tenis_amigos/features/notifications/presentation/notifications_providers.dart';
import 'package:tenis_amigos/features/profile/data/profile_providers.dart';
import 'package:tenis_amigos/features/profile/data/supabase_profile_repository.dart';
import 'package:tenis_amigos/features/profile/domain/user_profile.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  GoRouter buildRouter() {
    return GoRouter(
      initialLocation: '/inicio',
      routes: <RouteBase>[
        GoRoute(
          path: '/inicio',
          builder: (BuildContext context, GoRouterState state) =>
              const HomeScreen(),
        ),
        GoRoute(
          path: '/calendario',
          builder: (BuildContext context, GoRouterState state) =>
              const CalendarScreen(),
        ),
      ],
    );
  }

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
          matchRepositoryProvider.overrideWithValue(_FakeMatchRepository()),
          matchesRealtimeProvider.overrideWithValue(_FakeMatchesRealtime()),
          profileRepositoryProvider.overrideWithValue(_FakeProfileRepository()),
          profileProvider.overrideWith(
            (Ref ref) async => UserProfile(
              id: 'current-user',
              displayName: 'Alex',
              email: 'me@example.com',
              memberSince: DateTime(2026, 10, 1),
            ),
          ),
          notificationRepositoryProvider.overrideWithValue(
            _FakeNotificationRepository(),
          ),
          notificationsRealtimeProvider.overrideWithValue(
            _FakeNotificationsRealtime(),
          ),
          notificationServiceProvider.overrideWithValue(
            const NoOpNotificationService(),
          ),
        ],
        child: MaterialApp.router(routerConfig: buildRouter()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('el botón de calendario abre la pantalla de calendario', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);

    expect(find.byTooltip('Calendario'), findsOneWidget);

    await tester.tap(find.byTooltip('Calendario'));
    await tester.pumpAndSettle();

    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.text('Semana'), findsOneWidget);
    expect(find.text('Mes'), findsOneWidget);
  });

  testWidgets('muestra el saludo con el perfil del usuario', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);

    expect(find.textContaining('Hola, Alex'), findsOneWidget);
  });
}

class _FakeAuthController extends AuthController {
  @override
  Future<AuthUser?> build() async {
    return const AuthUser(id: 'current-user', email: 'me@example.com');
  }
}

class _FakeMatchRepository implements MatchRepository {
  @override
  Future<List<Match>> fetchMatches() async => const <Match>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeMatchesRealtime implements MatchesRealtime {
  @override
  void start(void Function() onChanged) {}

  @override
  void stop() {}
}

class _FakeProfileRepository implements ProfileRepository {
  @override
  Future<UserProfile> fetchProfile({
    required String userId,
    required String email,
  }) async {
    return UserProfile(
      id: userId,
      displayName: 'Alex',
      email: email,
      memberSince: DateTime(2026, 10, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeNotificationRepository implements NotificationRepository {
  @override
  Future<List<AppNotification>> fetchNotifications() async =>
      const <AppNotification>[];

  @override
  Future<void> markRead(String id) async {}

  @override
  Future<void> markAllRead() async {}

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {}
}

class _FakeNotificationsRealtime implements NotificationsRealtime {
  @override
  void start(void Function() onChanged) {}

  @override
  void stop() {}
}
