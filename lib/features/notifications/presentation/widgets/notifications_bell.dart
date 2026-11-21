import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../notifications_providers.dart';

/// Campana con contador de avisos sin leer, para el AppBar de Inicio.
class NotificationsBell extends ConsumerWidget {
  const NotificationsBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int unread = ref.watch(unreadNotificationsCountProvider);
    return IconButton(
      key: const Key('notifications-bell'),
      tooltip: 'Avisos',
      onPressed: () => context.push('/avisos'),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text('$unread'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}
