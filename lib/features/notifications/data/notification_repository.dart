import '../domain/notification.dart';

/// Acceso a los avisos in-app. La UI nunca habla con Supabase directamente.
abstract interface class NotificationRepository {
  Future<List<AppNotification>> fetchNotifications();
  Future<void> markRead(String id);
  Future<void> markAllRead();
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  });
}
