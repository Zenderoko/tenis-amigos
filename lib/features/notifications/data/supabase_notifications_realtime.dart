import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'notifications_realtime.dart';

/// Realtime de Supabase sobre la tabla `notifications`.
class SupabaseNotificationsRealtime implements NotificationsRealtime {
  SupabaseNotificationsRealtime([this._client]);

  final SupabaseClient? _client;
  RealtimeChannel? _channel;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  @override
  void start(void Function() onChanged) {
    stop();
    _channel = _supabase
        .channel('notifications-${DateTime.now().microsecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          callback: (_) => onChanged(),
        )
        ..subscribe();
  }

  @override
  void stop() {
    final RealtimeChannel? channel = _channel;
    if (channel == null) return;
    _channel = null;
    unawaited(channel.unsubscribe());
  }
}
