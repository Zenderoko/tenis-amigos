import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/notification_repository.dart';
import '../data/notification_service.dart';
import '../data/notifications_realtime.dart';
import '../data/supabase_notification_repository.dart';
import '../data/supabase_notifications_realtime.dart';
import '../domain/notification.dart';

final Provider<NotificationRepository> notificationRepositoryProvider =
    Provider<NotificationRepository>(
  (Ref ref) => const SupabaseNotificationRepository(),
);

final Provider<NotificationsRealtime> notificationsRealtimeProvider =
    Provider<NotificationsRealtime>(
  (Ref ref) => SupabaseNotificationsRealtime(),
);

final Provider<bool> pushNotificationsEnabledProvider = Provider<bool>((Ref ref) {
  return AppConfig.current.pushNotificationsEnabled;
});

/// FCM no está integrado: el servicio no-op no devuelve token.
final Provider<NotificationService> notificationServiceProvider =
    Provider<NotificationService>((Ref ref) {
  return NoOpNotificationService(
    configured: ref.watch(pushNotificationsEnabledProvider),
  );
});

final AsyncNotifierProvider<NotificationsNotifier, List<AppNotification>>
    notificationsProvider =
    AsyncNotifierProvider<NotificationsNotifier, List<AppNotification>>(
  NotificationsNotifier.new,
);

final Provider<int> unreadNotificationsCountProvider = Provider<int>((Ref ref) {
  return ref
      .watch(notificationsProvider)
      .value
      ?.where((AppNotification notification) => notification.isUnread)
      .length ?? 0;
});

class NotificationsNotifier extends AsyncNotifier<List<AppNotification>> {
  NotificationRepository get _repository => ref.read(notificationRepositoryProvider);

  @override
  Future<List<AppNotification>> build() async {
    await ref.watch(authControllerProvider.future);
    final NotificationsRealtime realtime = ref.watch(notificationsRealtimeProvider);
    bool active = true;
    try {
      realtime.start(() {
        if (active) unawaited(_reload());
      });
    } catch (error, stackTrace) {
      developer.log(
        'No se pudo suscribir a notificaciones: $error',
        name: 'notifications',
        error: error,
        stackTrace: stackTrace,
      );
    }
    ref.onDispose(() {
      active = false;
      realtime.stop();
    });

    await _registerDeviceTokenIfAvailable();
    return _repository.fetchNotifications();
  }

  Future<void> _registerDeviceTokenIfAvailable() async {
    try {
      final NotificationService service = ref.read(notificationServiceProvider);
      final String? token = await service.getDeviceToken();
      if (token == null) return;
      await _repository.registerDeviceToken(
        token: token,
        platform: service.platform,
      );
    } catch (error) {
      developer.log(
        'No se pudo registrar el dispositivo: $error',
        name: 'notifications',
      );
    }
  }

  Future<void> markRead(String id) async {
    final List<AppNotification>? current = state.value;
    if (current != null) {
      state = AsyncData<List<AppNotification>>(
        current
            .map(
              (AppNotification notification) => notification.id == id
                  ? notification.copyWith(readAt: DateTime.now())
                  : notification,
            )
            .toList(),
      );
    }
    try {
      await _repository.markRead(id);
    } catch (_) {
      await _reload();
      rethrow;
    }
  }

  Future<void> markAllRead() async {
    final List<AppNotification>? current = state.value;
    if (current != null) {
      final DateTime now = DateTime.now();
      state = AsyncData<List<AppNotification>>(
        current
            .map(
              (AppNotification notification) =>
                  notification.copyWith(readAt: notification.readAt ?? now),
            )
            .toList(),
      );
    }
    try {
      await _repository.markAllRead();
    } catch (_) {
      await _reload();
      rethrow;
    }
  }

  Future<void> refresh() => _reload();

  Future<void> _reload() async {
    state = await AsyncValue.guard(_repository.fetchNotifications);
  }
}
