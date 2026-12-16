import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'token_service.dart';

class CameraExceptionStatus {
  final bool enabled;
  final DateTime? validUntil;
  final String? reason;

  const CameraExceptionStatus({
    required this.enabled,
    this.validUntil,
    this.reason,
  });

  factory CameraExceptionStatus.fromJson(Map<String, dynamic> json) =>
      CameraExceptionStatus(
        enabled: json['enabled'] == true,
        validUntil: DateTime.tryParse(
          (json['validUntil'] ?? '').toString(),
        ),
        reason: json['reason']?.toString(),
      );
}

class CameraExceptionService {
  static Future<String> _currentUserId() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID') ?? '';
    if (userId.isEmpty) throw StateError('Sesi pengguna tidak ditemukan.');
    return userId;
  }

  static Future<Map<String, dynamic>> _post(
    String route,
    Map<String, dynamic> body,
  ) async {
    final response = await TokenService.authorizedPost(
      Uri.parse('$baseURL$route'),
      body: jsonEncode(body),
    );
    Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw StateError('Layanan absensi khusus belum tersedia. Hubungi HRD.');
    }
    if (response.statusCode != 200 || json['success'] != true) {
      throw StateError(
        (json['message'] ?? json['Message'] ??
                'Permintaan pengecualian kamera gagal.')
            .toString(),
      );
    }
    return json;
  }

  static Future<CameraExceptionStatus> getMyStatus() async {
    final userId = await _currentUserId();
    return CameraExceptionStatus.fromJson(await _post(
      '/api/asn/attendance/camera-exception-status',
      {'userId': userId},
    ));
  }

  static Future<Map<String, dynamic>> submit({
    required String attendanceType,
    required double latitude,
    required double longitude,
    double? accuracyMeters,
  }) async {
    final userId = await _currentUserId();
    return _post('/api/asn/attendance/camera-exception-submit', {
      'userId': userId,
      'attendanceType': attendanceType,
      'latitude': latitude,
      'longitude': longitude,
      'accuracyMeters': accuracyMeters,
    });
  }

  static Future<CameraExceptionStatus> getForEmployee(String userId) async {
    final hrdUserId = await _currentUserId();
    return CameraExceptionStatus.fromJson(await _post(
      '/api/hrd/attendance/camera-exception-status',
      {'hrdUserId': hrdUserId, 'userId': userId},
    ));
  }

  static Future<Map<String, DateTime>> getActiveEmployees() async {
    final hrdUserId = await _currentUserId();
    final json = await _post('/api/hrd/attendance/camera-exception-list', {
      'hrdUserId': hrdUserId,
    });
    final result = <String, DateTime>{};
    for (final item in (json['data'] as List<dynamic>? ?? [])) {
      final row = item as Map<String, dynamic>;
      final date = DateTime.tryParse(row['validUntil']?.toString() ?? '');
      if (date != null) result[row['userId'].toString()] = date;
    }
    return result;
  }

  static Future<void> setForEmployee({
    required String userId,
    required bool enabled,
    required String reason,
    DateTime? validUntil,
  }) async {
    final hrdUserId = await _currentUserId();
    await _post('/api/hrd/attendance/camera-exception-set', {
      'hrdUserId': hrdUserId,
      'userId': userId,
      'enabled': enabled,
      'reason': reason,
      'validUntil': validUntil?.toIso8601String().split('T').first,
    });
  }
}
