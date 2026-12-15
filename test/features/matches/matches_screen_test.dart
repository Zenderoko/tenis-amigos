import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:tenis_amigos/features/auth/domain/auth_user.dart';
import 'package:tenis_amigos/features/auth/presentation/auth_controller.dart';
import 'package:tenis_amigos/features/matches/data/match_repository.dart';
import 'package:tenis_amigos/features/matches/data/matches_realtime.dart';
import 'package:tenis_amigos/features/matches/domain/match.dart';
import 'package:tenis_amigos/features/matches/presentation/matches_providers.dart';
import 'package:tenis_amigos/features/matches/presentation/matches_screen.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    tzdata.initializeTimeZones();
  });

  final DateTime now = DateTime.now().toUtc();

  Match buildMatch({
    required String location,
    required MatchStatus status,
    required DateTime startsAt,
  }) {
    return Match(
      id: 'match-${status.dbValue}-$location',
      organizerId: 'current-user',
      format: MatchFormat.singles,
      startsAt: startsAt,
      durationMinutes: 90,
      locationName: location,
      status: status,
      participants: <MatchParticipant>[
        const MatchParticipant(
          id: 'current-user',
          name: 'Alex',
          isOrganizer: true,
          response: ParticipantResponse.accepted,
        ),
      ],
    );
  }

  GoRouter buildRouter() {
    return GoRouter(
      initialLocation: '/partidos',
      routes: <RouteBase>[
        GoRoute(
          path: '/partidos',
          builder: (BuildContext context, GoRouterState state) =>
              const MatchesScreen(),
        ),
        GoRoute(
          path: '/partido/:id',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            body: Text('Detalle ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
  }

  Future<void> pumpPartidos(
    WidgetTester tester,
    List<Match> matches,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
          matchRepositoryProvider.overrideWithValue(
            _FakeMatchRepository(matches),
          ),
          matchesRealtimeProvider.overrideWithValue(
            _FakeMatchesRealtime(),
          ),
        ],
        child: MaterialApp.router(routerConfig: buildRouter()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('el partido activo se muestra en En curso, no en Historial', (
    WidgetTester tester,
  ) async {
    await pumpPartidos(
      tester,
      <Match>[
        buildMatch(
          location: 'Cancha Futuro',
          status: MatchStatus.confirmed,
          startsAt: now.add(const Duration(days: 2)),
        ),
        buildMatch(
          location: 'Cancha Jugada',
          status: MatchStatus.completed,
          startsAt: now.subtract(const Duration(days: 1)),
        ),
      ],
    );

    expect(find.text('Cancha Futuro'), findsOneWidget);
    expect(find.text('Cancha Jugada'), findsNothing);

    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();

    expect(find.text('Cancha Jugada'), findsOneWidget);
    expect(find.text('Finalizado'), findsOneWidget);
    expect(find.text('Cancha Futuro'), findsNothing);
  });

  testWidgets('el partido cancelado también queda en el Historial', (
    WidgetTester tester,
  ) async {
    await pumpPartidos(
      tester,
      <Match>[
        buildMatch(
          location: 'Cancha Cancelada',
          status: MatchStatus.cancelled,
          startsAt: now.subtract(const Duration(days: 3)),
        ),
      ],
    );

    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();

    expect(find.text('Cancha Cancelada'), findsOneWidget);
    expect(find.text('Cancelado'), findsOneWidget);
  });

  testWidgets('muestra el estado vacío de En curso sin partidos', (
    WidgetTester tester,
  ) async {
    await pumpPartidos(tester, <Match>[]);

    expect(find.text('No tienes partidos en curso'), findsOneWidget);
    expect(find.text('Historial'), findsOneWidget);

    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();

    expect(find.text('Sin historial todavía'), findsOneWidget);
  });
}

class _FakeAuthController extends AuthController {
  @override
  Future<AuthUser?> build() async {
    return const AuthUser(id: 'current-user', email: 'me@example.com');
  }
}

class _FakeMatchRepository implements MatchRepository {
  _FakeMatchRepository(this.matches);

  final List<Match> matches;

  @override
  Future<List<Match>> fetchMatches() async => matches;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeMatchesRealtime implements MatchesRealtime {
  @override
  void start(void Function() onChanged) {}

  @override
  void stop() {}
}
