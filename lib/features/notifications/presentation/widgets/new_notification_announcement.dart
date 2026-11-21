import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/notification.dart';
import '../notifications_providers.dart';

/// Muestra un aviso corto cuando llega una notificación nueva.
///
/// Se coloca dentro del [Scaffold] principal para que funcione en cualquier
/// pestaña. La primera carga no genera aviso.
class NewNotificationAnnouncement extends ConsumerStatefulWidget {
  const NewNotificationAnnouncement({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NewNotificationAnnouncement> createState() =>
      _NewNotificationAnnouncementState();
}

class _NewNotificationAnnouncementState
    extends ConsumerState<NewNotificationAnnouncement> {
  int? _lastUnread;

  @override
  void initState() {
    super.initState();
    _lastUnread = ref.read(unreadNotificationsCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      unreadNotificationsCountProvider,
      (int? previous, int next) {
        final int? last = _lastUnread;
        _lastUnread = next;
        if (last == null || next <= last) return;

        final List<AppNotification>? current =
            ref.read(notificationsProvider).value;
        if (current == null || current.isEmpty) return;

        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text('${current.first.title}: ${current.first.body}'),
            action: SnackBarAction(
              label: 'Ver',
              onPressed: () => context.push('/avisos'),
            ),
          ),
        );
      },
    );
    return widget.child;
  }
}
