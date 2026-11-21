import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_failure.dart';
import '../domain/notification.dart';
import 'notification_repository.dart';

/// Implementación Supabase de los avisos.
///
/// Solo lectura y RPC: el cliente no puede insertar ni borrar notificaciones.
class SupabaseNotificationRepository implements NotificationRepository {
  const SupabaseNotificationRepository([this._client]);

  final SupabaseClient? _client;

  static const String _columns =
      'id, user_id, type, match_id, title, body, data, read_at, created_at';

  SupabaseClient get _supabase {
    final SupabaseClient? client = _client;
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      throw const AppFailure(
        'Supabase no está configurado. Revisa el archivo .env.',
        code: 'supabase_not_configured',
      );
    }
  }

  @override
  Future<List<AppNotification>> fetchNotifications() async {
    try {
      final List<dynamic> rows = await _supabase
          .from('notifications')
          .select(_columns)
          .order('created_at', ascending: false)
          .limit(100);
      return rows
          .whereType<Map<String, dynamic>>()
          .map(_notificationFromRow)
          .toList();
    } on PostgrestException catch (error) {
      throw _failureFor(error);
    }
  }

  @override
  Future<void> markRead(String id) async {
    try {
      await _supabase.rpc(
        'mark_notification_read',
        params: <String, dynamic>{'p_notification_id': id},
      );
    } on PostgrestException catch (error) {
      throw _failureFor(error);
    }
  }

  @override
  Future<void> markAllRead() async {
    try {
      await _supabase.rpc('mark_all_notifications_read');
    } on PostgrestException catch (error) {
      throw _failureFor(error);
    }
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {
    try {
      await _supabase.rpc(
        'register_device_token',
        params: <String, dynamic>{'p_token': token, 'p_platform': platform},
      );
    } on PostgrestException catch (error) {
      throw _failureFor(error);
    }
  }

  AppNotification _notificationFromRow(Map<String, dynamic> row) {
    final Object? data = row['data'];
    return AppNotification(
      id: row['id'] as String,
      userId: row['user_id'] as String,
      type: NotificationType.fromValue(row['type'] as String?),
      matchId: row['match_id'] as String?,
      title: (row['title'] as String?) ?? '',
      body: (row['body'] as String?) ?? '',
      data: data is Map
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{},
      readAt: _parseDate(row['read_at']),
      createdAt: _parseDate(row['created_at']) ?? DateTime.now(),
    );
  }

  DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  AppFailure _failureFor(PostgrestException error) {
    developer.log(
      'Notification error: ${error.code} ${error.message}',
      name: 'notifications',
    );
    final String code = error.code ?? '';
    final String message = error.message.toLowerCase();
    if (code == '42P01') {
      return const AppFailure(
        'Falta la migración de notificaciones en Supabase.',
        code: 'notifications_table_missing',
      );
    }
    if (code == '42883' || code == 'PGRST202') {
      return const AppFailure(
        'Falta alguna función de notificaciones en Supabase.',
        code: 'notifications_function_missing',
      );
    }
    if (code == '42501') {
      return const AppFailure(
        'No tienes permiso para acceder a los avisos.',
        code: 'notifications_permission_denied',
      );
    }
    if (message.contains('not_authenticated')) {
      return const AppFailure(
        'No hay una sesión activa.',
        code: 'notifications_not_authenticated',
      );
    }
    if (message.contains('invalid_token')) {
      return const AppFailure(
        'El token de dispositivo no es válido.',
        code: 'notifications_invalid_token',
      );
    }
    if (message.contains('invalid_platform')) {
      return const AppFailure(
        'La plataforma del dispositivo no es válida.',
        code: 'notifications_invalid_platform',
      );
    }
    return const AppFailure(
      'No pudimos procesar los avisos.',
      code: 'notifications_error',
    );
  }
}
