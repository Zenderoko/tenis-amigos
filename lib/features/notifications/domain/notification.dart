/// Tipos de aviso generados por el backend.
enum NotificationType {
  invitationReceived('invitation_received'),
  invitationAccepted('invitation_accepted'),
  invitationDeclined('invitation_declined'),
  playerWithdrawn('player_withdrawn'),
  playerRemoved('player_removed'),
  rescheduleProposed('reschedule_proposed'),
  rescheduleAccepted('reschedule_accepted'),
  rescheduleRejected('reschedule_rejected'),
  matchCancelled('match_cancelled'),
  matchReminder('match_reminder'),
  unknown('unknown');

  const NotificationType(this.dbValue);

  final String dbValue;

  static NotificationType fromValue(String? value) {
    for (final NotificationType type in NotificationType.values) {
      if (type.dbValue == value) return type;
    }
    return NotificationType.unknown;
  }
}

/// Aviso in-app de un partido.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.matchId,
    this.data = const <String, dynamic>{},
    this.readAt,
  });

  final String id;
  final String userId;
  final NotificationType type;
  final String? matchId;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isUnread => readAt == null;

  AppNotification copyWith({DateTime? readAt}) {
    return AppNotification(
      id: id,
      userId: userId,
      type: type,
      matchId: matchId,
      title: title,
      body: body,
      data: data,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt,
    );
  }
}
