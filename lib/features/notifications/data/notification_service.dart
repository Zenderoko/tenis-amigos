/// Punto de extensión para notificaciones push.
///
/// Firebase Cloud Messaging todavía no está integrado: esta implementación no
/// simula un token ni afirma que el push funciona. Cuando se configure FCM,
/// basta con sustituir el provider [notificationServiceProvider].
abstract interface class NotificationService {
  /// Plataforma del dispositivo (`android` o `ios`).
  String get platform;

  /// Devuelve el token del proveedor push o `null` si no hay uno disponible.
  Future<String?> getDeviceToken();
}

/// Servicio inactivo. [configured] indica que el flag de push está activo, pero
/// sin FCM integrado el resultado sigue siendo `null`.
class NoOpNotificationService implements NotificationService {
  const NoOpNotificationService({this.configured = false});

  final bool configured;

  @override
  String get platform => 'android';

  @override
  Future<String?> getDeviceToken() async => null;
}
