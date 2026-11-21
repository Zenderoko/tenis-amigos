/// Suscripción a los cambios de notificaciones.
abstract interface class NotificationsRealtime {
  void start(void Function() onChanged);
  void stop();
}
