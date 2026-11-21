import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/notification.dart';
import 'notifications_providers.dart';

/// Pantalla de avisos in-app.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<AppNotification>> notifications =
        ref.watch(notificationsProvider);
    final int unread = ref.watch(unreadNotificationsCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Avisos'),
        actions: <Widget>[
          if (unread > 0)
            TextButton(
              onPressed: () =>
                  ref.read(notificationsProvider.notifier).markAllRead(),
              child: const Text('Marcar todo leído'),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(notificationsProvider.notifier).refresh(),
        child: notifications.when(
          loading: () => const LoadingView(message: 'Cargando tus avisos…'),
          error: (Object error, StackTrace stack) => ListView(
            children: <Widget>[
              const SizedBox(height: 120),
              ErrorView(
                message: error is AppFailure
                    ? error.message
                    : 'No pudimos cargar tus avisos.',
                onRetry: () => ref.invalidate(notificationsProvider),
              ),
            ],
          ),
          data: (List<AppNotification> data) {
            if (data.isEmpty) {
              return ListView(
                children: const <Widget>[
                  SizedBox(height: 120),
                  EmptyView(
                    title: 'Sin avisos',
                    message: 'Aquí aparecerán invitaciones, cambios y '
                        'recordatorios de tus partidos.',
                    icon: Icons.notifications_none,
                  ),
                ],
              );
            }
            return ListView.separated(
              itemCount: data.length,
              separatorBuilder: (BuildContext context, int index) =>
                  const Divider(height: 1),
              itemBuilder: (BuildContext context, int index) =>
                  _NotificationTile(notification: data[index]),
            );
          },
        ),
      ),
    );
  }
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.notification});

  final AppNotification notification;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final String when =
        '${AppDateFormatters.dayMonthShort(notification.createdAt)} · '
        '${AppDateFormatters.time(notification.createdAt)}';

    return ListTile(
      key: ValueKey<String>('notification-${notification.id}'),
      leading: CircleAvatar(
        backgroundColor: notification.isUnread
            ? AppColors.courtGreen
            : theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          _iconFor(notification.type),
          color: notification.isUnread
              ? theme.colorScheme.onPrimary
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
      title: Text(
        notification.title,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight:
              notification.isUnread ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('${notification.body}\n$when'),
      ),
      isThreeLine: true,
      onTap: () async {
        if (notification.isUnread) {
          await ref
              .read(notificationsProvider.notifier)
              .markRead(notification.id);
        }
        final String? matchId = notification.matchId;
        if (matchId != null && context.mounted) {
          context.push('/partido/$matchId');
        }
      },
    );
  }

  IconData _iconFor(NotificationType type) {
    switch (type) {
      case NotificationType.invitationReceived:
        return Icons.mail_outline;
      case NotificationType.invitationAccepted:
        return Icons.check_circle_outline;
      case NotificationType.invitationDeclined:
        return Icons.cancel_outlined;
      case NotificationType.playerWithdrawn:
        return Icons.person_off_outlined;
      case NotificationType.playerRemoved:
        return Icons.person_remove_outlined;
      case NotificationType.rescheduleProposed:
        return Icons.event_note_outlined;
      case NotificationType.rescheduleAccepted:
        return Icons.event_available_outlined;
      case NotificationType.rescheduleRejected:
        return Icons.event_busy_outlined;
      case NotificationType.matchCancelled:
        return Icons.block;
      case NotificationType.matchReminder:
        return Icons.alarm_outlined;
      case NotificationType.unknown:
        return Icons.notifications_none;
    }
  }
}
