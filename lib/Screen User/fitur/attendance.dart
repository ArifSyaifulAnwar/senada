// ignore_for_file: use_build_context_synchronously, deprecated_member_use

import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'package:absensikaryawan/Services/attendance_reminder_service.dart';
import 'package:absensikaryawan/Services/camera_exception_service.dart';
import 'package:absensikaryawan/Services/config.dart';
import 'package:absensikaryawan/Services/face_recognition_service.dart';
import 'package:absensikaryawan/Services/token_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../Services/attendance_outside_radius_service.dart';

bool _isWideScreen(BuildContext context) =>
    MediaQuery.of(context).size.width >= 768;

// Toleransi maksimum akurasi GPS yang ditambahkan ke radius kantor —
// HARUS sama dengan @MaxAccuracyToleranceMeters di
// udp_verify_face_attendance_python supaya info di layar ini konsisten
// dengan keputusan server. Dibatasi (bukan toleransi tanpa batas) supaya
// tidak bisa disalahgunakan buat pura-pura di kantor padahal jauh.
const double _kMaxGpsAccuracyToleranceMeters = 50.0;

class AbsensiScreen extends StatefulWidget {
  final bool isCheckOut;
  final bool showBackButton;

  const AbsensiScreen({
    super.key,
    this.isCheckOut = false,
    this.showBackButton = true,
  });

  @override
  State<AbsensiScreen> createState() => _AbsensiScreenState();
}

class _AbsensiScreenState extends State<AbsensiScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // Camera
  CameraController? _cameraController;
  List<CameraDescription>? _cameras;
  bool _isCameraInitialized = false;
  String? _cameraError;
  File? _capturedImage;
  Uint8List? _capturedImageBytes;
  int _selectedCameraIndex = 0;
  FlashMode _flashMode = FlashMode.off;
  Offset? _focusPoint;
  Timer? _focusIndicatorTimer;

  // State
  String _locationInfo = "Memuat lokasi...";
  bool _isLoadingLocation = true;
  bool _isCheckOut = false;
  bool _isProcessingFace = false;
  bool _isFaceRegistered = false;
  String _faceVerificationMessage = "";
  bool _isAttendanceSubmitted = false;
  bool _isCompanyUser = false;
  bool _cameraExceptionEnabled = false;
  bool _cameraExceptionLoading = true;
  String? _cameraExceptionError;

  // Satu pengambilan foto per aksi pengguna. Jika server menolak foto karena
  // kondisi nyata (wajah tidak utuh, liveness, atau pencahayaan), pengguna
  // dapat memperbaiki posisi lalu menekan Ambil Foto lagi.
  static const int _maxAutoRetry = 0;
  int _autoRetryCount = 0;
  bool _isAutoRetrying = false;
  Timer? _autoRetryTimer;
  int _retryCountdown = 0;

  // Location
  List<Map<String, dynamic>> _officeLocations = [];
  Map<String, dynamic>? _nearestOfficeLocation;
  Position? _currentPosition;
  bool _isLocationKnown = false;
  Timer? _locationTimer;
  StreamSubscription<Position>? _positionStream;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // ── Company Calendar ──────────────────────────────────────────────
  bool _isWeekend = false;
  bool _isHariLibur = false;
  bool _isWfh = false;
  String _keteranganHari = '';
  bool _isLoadingCalendar = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isCheckOut = widget.isCheckOut;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(_pulseController);

    _checkHariIni();
    _startAttendanceScreen();
    _detectUserMode();
  }

  Future<void> _startAttendanceScreen() async {
    await _loadCameraExceptionStatus();
    if (mounted) await _initializeApp();
  }

  Future<void> _loadCameraExceptionStatus() async {
    if (mounted) {
      setState(() => _cameraExceptionLoading = true);
    }
    try {
      final status = await CameraExceptionService.getMyStatus();
      if (mounted) {
        setState(() {
          _cameraExceptionEnabled = status.enabled;
          _cameraExceptionLoading = false;
          _cameraExceptionError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _cameraExceptionLoading = false;
          _cameraExceptionError = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  Future<void> _refreshAttendanceScreen() async {
    await _loadCameraExceptionStatus();
    if (!mounted) return;
    if (_cameraExceptionEnabled && _cameraController != null) {
      await _cameraController!.dispose();
      _cameraController = null;
      if (mounted) setState(() => _isCameraInitialized = false);
    } else if (!_cameraExceptionEnabled && _cameraController == null &&
        _cameraExceptionError == null) {
      await _initializeCamera();
    }
    _refreshLocation();
  }

  Widget _buildCameraExceptionError() {
    if (_cameraExceptionError == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF6BF83)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Status pengecualian kamera belum dapat diperiksa',
          style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(_cameraExceptionError!),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _refreshAttendanceScreen,
          icon: const Icon(Icons.refresh),
          label: const Text('Periksa lagi'),
        ),
      ]),
    );
  }

  Future<void> _submitCameraException() async {
    if (_isProcessingFace || _isAttendanceSubmitted || !_isLocationKnown ||
        _currentPosition == null) {
      return;
    }
    setState(() {
      _isProcessingFace = true;
      _faceVerificationMessage = 'Mencatat absensi dan memeriksa lokasi...';
    });
    try {
      final result = await CameraExceptionService.submit(
        attendanceType: _isCheckOut ? 'checkout' : 'checkin',
        latitude: _currentPosition!.latitude,
        longitude: _currentPosition!.longitude,
        accuracyMeters: _currentPosition!.accuracy,
      ).timeout(const Duration(seconds: 45));
      if (!mounted) return;
      if (!_isCheckOut) AttendanceReminderService.cancel();
      setState(() {
        _isProcessingFace = false;
        _isAttendanceSubmitted = true;
        _faceVerificationMessage = result['message']?.toString() ?? 'Absensi berhasil';
      });
      _showSuccessDialog(result);
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (_isUncertainAttendanceFailure(message)) {
        final prefs = await SharedPreferences.getInstance();
        final userId = prefs.getString('UserID') ?? '';
        if (userId.isNotEmpty && mounted) {
          await _checkAttendanceAfterConnectionFailure(userId);
          return;
        }
      }
      setState(() {
        _isProcessingFace = false;
        _faceVerificationMessage = message;
      });
    }
  }

  // ── Cek hari ini dari company calendar ───────────────────────────
  Future<void> _checkHariIni() async {
    try {
      final today = DateTime.now();

      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('UserID') ?? '';
      if (userId.isEmpty) {
        if (mounted) setState(() => _isLoadingCalendar = false);
        return;
      }

      // Kalender selalu memakai token sesi user yang sedang login.
      if (await TokenService.getToken() == null) {
        if (mounted) setState(() => _isLoadingCalendar = false);
        return;
      }
      final tanggal =
          '${today.year}-${today.month.toString().padLeft(2, '0')}'
          '-${today.day.toString().padLeft(2, '0')}';

      final resp = await TokenService.authorizedPost(
        Uri.parse('$baseURL/api/calendar/check'),
        body: json.encode({'tanggal': tanggal, 'userId': userId}),
        timeout: const Duration(seconds: 10),
      );

      if (resp.statusCode == 200 && mounted) {
        final body = json.decode(resp.body);
        setState(() {
          _isWeekend = body['IsWeekend'] ?? body['is_weekend'] ?? false;
          _isHariLibur = body['IsHariLibur'] ?? body['is_hari_libur'] ?? false;
          _isWfh = body['IsWfh'] ?? body['is_wfh'] ?? false;
          _keteranganHari = body['Keterangan'] ?? body['keterangan'] ?? '';
          _isLoadingCalendar = false;
        });
      } else {
        if (mounted) setState(() => _isLoadingCalendar = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingCalendar = false);
    }
  }

  Future<void> _detectUserMode() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID') ?? '';
    final email = prefs.getString('Email') ?? '';
    _isCompanyUser = await isCompanyUser(userId, email);
    await prefs.setBool('isCompanyUser', _isCompanyUser);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _locationTimer?.cancel();
    _positionStream?.cancel();
    _cameraController?.dispose();
    _autoRetryTimer?.cancel();
    _focusIndicatorTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller.dispose();
      _cameraController = null;
      if (mounted) setState(() => _isCameraInitialized = false);
    } else if (state == AppLifecycleState.resumed) {
      if (!_cameraExceptionEnabled) {
        _initializeCamera(cameraIndex: _selectedCameraIndex);
      }
    }
  }

  Future<void> _initializeApp() async {
    try {
      await _loadOfficeLocations();
      await _checkPermissions();
      // Status ini hanya untuk informasi UI. Endpoint verify-attendance sudah
      // menangani registrasi pertama, jadi jangan menahan pembukaan kamera.
      if (!_cameraExceptionEnabled) {
        unawaited(_checkFaceRegistration());
        await _initializeCamera();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _locationInfo = "Error saat inisialisasi: $e";
          _isLoadingLocation = false;
        });
      }
    }
  }

  Future<void> _initializeCamera({int? cameraIndex}) async {
    try {
      if (mounted) setState(() => _cameraError = null);
      _cameras = await availableCameras();
      if (_cameras == null || _cameras!.isEmpty) {
        if (mounted) {
          setState(
            () => _cameraError = 'Kamera tidak ditemukan pada perangkat.',
          );
        }
        return;
      }

      if (cameraIndex == null) {
        _selectedCameraIndex = _cameras!.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
        );
        if (_selectedCameraIndex < 0) _selectedCameraIndex = 0;
      } else {
        _selectedCameraIndex = cameraIndex
            .clamp(0, _cameras!.length - 1)
            .toInt();
      }

      final oldController = _cameraController;
      _cameraController = null;
      await oldController?.dispose();

      final camera = _cameras![_selectedCameraIndex];

      _cameraController = CameraController(
        camera,
        // Detail wajah diprioritaskan agar pengambilan pertama lebih andal.
        // API sudah menyimpan waktu saat request diterima server.
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await _cameraController!.initialize();

      if (_cameraController!.value.isInitialized) {
        try {
          await _cameraController!.setFlashMode(FlashMode.off);
          await _cameraController!.setExposureMode(ExposureMode.auto);
          await _cameraController!.setFocusMode(FocusMode.auto);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _flashMode = FlashMode.off;
          _focusPoint = null;
          _isCameraInitialized = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isCameraInitialized = false;
          _cameraError = e is CameraException
              ? 'Kamera gagal dibuka (${e.code}). Periksa izin kamera.'
              : 'Kamera gagal dibuka. Coba tutup aplikasi kamera lain.';
        });
      }
    }
  }

  Future<void> _focusCamera(TapDownDetails details, Size previewSize) async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    final point = Offset(
      (details.localPosition.dx / previewSize.width).clamp(0.0, 1.0),
      (details.localPosition.dy / previewSize.height).clamp(0.0, 1.0),
    );

    setState(() => _focusPoint = details.localPosition);
    _focusIndicatorTimer?.cancel();
    _focusIndicatorTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _focusPoint = null);
    });

    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
      await controller.setFocusMode(FocusMode.auto);
    } catch (_) {
      // Sebagian browser tidak mendukung focus point. Preview tetap berfungsi.
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final next = _flashMode == FlashMode.off ? FlashMode.torch : FlashMode.off;
    try {
      await controller.setFlashMode(next);
      if (mounted) setState(() => _flashMode = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lampu tidak didukung kamera ini.')),
        );
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras == null || _cameras!.length < 2 || _isProcessingFace) return;
    if (mounted) setState(() => _isCameraInitialized = false);
    final next = (_selectedCameraIndex + 1) % _cameras!.length;
    await _initializeCamera(cameraIndex: next);
  }

  Future<void> _captureImageFromCamera({bool isAutoRetry = false}) async {
    if (_isProcessingFace ||
        _cameraController == null ||
        !_cameraController!.value.isInitialized) {
      return;
    }

    try {
      setState(() {
        _isProcessingFace = true;
        _isAutoRetrying = isAutoRetry;
        _faceVerificationMessage = isAutoRetry
            ? "🔄 Coba ulang ($_autoRetryCount/$_maxAutoRetry)..."
            : "📸 Mengambil foto...";
      });

      // Kamera kelas bawah sering mengunci fokus pada latar. Minta fokus dan
      // pencahayaan di tengah bidang foto sebelum mengambil gambar. Sebagian
      // kamera/browser tidak mendukung kontrol ini; tetap izinkan foto biasa.
      try {
        await _cameraController!.setFocusPoint(const Offset(0.5, 0.5));
        await _cameraController!.setExposurePoint(const Offset(0.5, 0.5));
        await _cameraController!.setFocusMode(FocusMode.auto);
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;

      final XFile imageFile = await _cameraController!.takePicture();
      if (!mounted) return;

      final Uint8List imageBytes = await imageFile.readAsBytes();
      setState(() {
        _capturedImageBytes = imageBytes;
        if (!kIsWeb) _capturedImage = File(imageFile.path);
        _isAttendanceSubmitted = false;
        _faceVerificationMessage = "🔍 Memverifikasi wajah...";
      });

      await _processFaceRecognition();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessingFace = false;
          _isAutoRetrying = false;
          _faceVerificationMessage = "❌ Error mengambil foto: ${e.toString()}";
        });
      }
    }
  }

  Future<void> _loadOfficeLocations() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('UserID') ?? '';
      if (userId.isEmpty) {
        throw Exception('User ID tidak ditemukan. Silakan login ulang.');
      }

      final token = await TokenService.getToken();
      if (token != null && token.isNotEmpty) {
        final resp = await http
            .get(
              Uri.parse(
                '$baseURL/api/asn/office/locations',
              ).replace(queryParameters: {'userId': userId}),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));

        if (resp.statusCode == 200) {
          final data = (json.decode(resp.body)['data'] ?? []) as List<dynamic>;
          if (mounted) {
            setState(() {
              _officeLocations = data
                  .map<Map<String, dynamic>>(
                    (item) => {
                      'id': item['id'],
                      'office_name':
                          item['officeName'] ??
                          item['office_name'] ??
                          'Unknown Office',
                      'latitude': (item['latitude'] as num).toDouble(),
                      'longitude': (item['longitude'] as num).toDouble(),
                      'radius_meters':
                          (item['radiusMeters'] ?? item['radius_meters'] ?? 100)
                              .toDouble(),
                      'is_active':
                          item['isActive'] ?? item['is_active'] ?? true,
                    },
                  )
                  .toList();
            });
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _locationInfo = "Gagal memuat data kantor: ${e.toString()}";
          _isLoadingLocation = false;
        });
      }
    }
  }

  Future<void> _checkFaceRegistration() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('UserID') ?? '';
      if (userId.isNotEmpty) {
        final result = await FaceRecognitionService.checkFaceRegistration(
          userId: userId,
        ).timeout(const Duration(seconds: 10));
        if (mounted) {
          setState(() => _isFaceRegistered = result['isRegistered'] ?? false);
        }
      }
    } catch (_) {}
  }

  Future<bool> isCompanyUser(String userId, String email) async {
    try {
      final token = await TokenService.getToken();
      if (token == null || token.isEmpty) return false;

      final resp = await http
          .post(
            Uri.parse('$baseURL/api/asn/getCompanyInfo'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: json.encode({"UserId": userId, "Mail": email}),
          )
          .timeout(const Duration(seconds: 10));

      return resp.statusCode == 200 && json.decode(resp.body) != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> _processFaceRecognition() async {
    if ((_capturedImage == null && _capturedImageBytes == null) || !mounted) {
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('UserID') ?? '';

      if (userId.isEmpty) {
        setState(() {
          _isProcessingFace = false;
          _isAutoRetrying = false;
          _faceVerificationMessage = "User ID tidak ditemukan";
        });
        return;
      }

      // Foto sudah dibaca sesaat setelah kamera mengambil gambar. Gunakan
      // bytes yang sama, tanpa membaca file sinkron kedua kali di UI thread.
      final imageBase64 = base64Encode(_capturedImageBytes!);

      if (!FaceRecognitionService.isImageQualityGood(imageBase64)) {
        _scheduleAutoRetry("Foto kurang jelas.");
        return;
      }

      // Satu foto dan satu request. API menangani akun yang sudah terdaftar
      // maupun registrasi pertama; dua request berurutan memperlambat absen.
      await _submitAttendance(userId, imageBase64);
    } catch (e) {
      if (mounted) _scheduleAutoRetry("Error: ${e.toString()}");
    } finally {
      if (mounted && !_isAutoRetrying) {
        setState(() => _isProcessingFace = false);
      }
    }
  }

  void _scheduleAutoRetry(String failReason) {
    if (!mounted) return;
    if (_autoRetryCount < _maxAutoRetry) {
      _autoRetryCount++;
      _retryCountdown = 2;
      setState(() {
        _isAutoRetrying = true;
        _faceVerificationMessage =
            "⚠️ $failReason\n🔄 Coba ulang "
            "$_autoRetryCount/$_maxAutoRetry "
            "dalam $_retryCountdown detik...";
        _capturedImage = null;
        _capturedImageBytes = null;
      });

      _autoRetryTimer?.cancel();
      _autoRetryTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() {
          _retryCountdown--;
          _faceVerificationMessage =
              "⚠️ $failReason\n🔄 Coba ulang "
              "$_autoRetryCount/$_maxAutoRetry "
              "dalam $_retryCountdown detik...";
        });
        if (_retryCountdown <= 0) {
          t.cancel();
          _captureImageFromCamera(isAutoRetry: true);
        }
      });
    } else {
      _autoRetryCount = 0;
      setState(() {
        _isProcessingFace = false;
        _isAutoRetrying = false;
        _faceVerificationMessage =
            "❌ $failReason\n\nCoba perbaiki: posisi wajah di tengah, "
            "pastikan cahaya cukup, bersihkan lensa kamera, dan ketuk wajah "
            "di layar untuk fokus sebelum mengambil foto lagi.";
      });
    }
  }

  Future<void> _submitAttendance(String userId, String imageBase64) async {
    try {
      if (mounted) {
        setState(
          () => _faceVerificationMessage =
              "Memverifikasi wajah dan mengirim absensi...",
        );
      }

      final verifyResult = await FaceRecognitionService.verifyFaceForAttendance(
        userId: userId,
        faceImageBase64: imageBase64,
        latitude: _currentPosition?.latitude ?? 0,
        longitude: _currentPosition?.longitude ?? 0,
        attendanceType: _isCheckOut ? 'checkout' : 'checkin',
        accuracyMeters: _currentPosition?.accuracy,
      ).timeout(const Duration(seconds: 45));

      if (mounted) {
        if (verifyResult['success']) {
          _autoRetryCount = 0;
          if (!_isCheckOut) AttendanceReminderService.cancel();
          setState(() {
            _isAttendanceSubmitted = true;
            _isAutoRetrying = false;
            _isProcessingFace = false;
            _faceVerificationMessage =
                verifyResult['message'] ?? "Absensi berhasil";
          });
          _showSuccessDialog(verifyResult);
        } else {
          final reason = verifyResult['message'] ?? "Verifikasi gagal";
          final lowerReason = reason.toLowerCase();
          if (lowerReason.contains('radius') ||
              lowerReason.contains('tidak ada kantor aktif') ||
              lowerReason.contains('lokasi kantor')) {
            _handleOutsideRadius(userId, imageBase64);
          } else if (_isUncertainAttendanceFailure(reason)) {
            await _checkAttendanceAfterConnectionFailure(userId);
          } else if (_isRetryableAttendanceFailure(reason)) {
            _scheduleAutoRetry(reason);
          } else {
            // Kesalahan bisnis (mis. belum check-in atau sudah checkout)
            // tidak akan membaik dengan foto yang sama. Jangan putar retry
            // otomatis sampai tiga kali karena justru menyulitkan pengguna.
            setState(() {
              _isProcessingFace = false;
              _isAutoRetrying = false;
              _faceVerificationMessage = '❌ $reason';
            });
          }
        }
      }
    } catch (e) {
      if (mounted) await _checkAttendanceAfterConnectionFailure(userId);
    }
  }

  bool _isUncertainAttendanceFailure(String message) {
    final lower = message.toLowerCase();
    return lower.contains('timeout') ||
        lower.contains('koneksi') ||
        lower.contains('connection') ||
        lower.contains('network');
  }

  Future<void> _checkAttendanceAfterConnectionFailure(String userId) async {
    if (!mounted) return;
    setState(
      () => _faceVerificationMessage =
          'Respons terputus. Memastikan apakah absensi sudah tercatat...',
    );

    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) await Future.delayed(const Duration(seconds: 2));
      final today = await FaceRecognitionService.getTodayAttendance(
        userId: userId,
      );
      if (!mounted) return;
      final raw = today['data'];
      if (today['success'] == true && raw is Map) {
        final data = Map<String, dynamic>.from(raw);
        final time = _isCheckOut
            ? (data['checkOutTime'] ?? data['CheckOutTime'])
            : (data['checkInTime'] ?? data['CheckInTime']);
        if (time != null && time.toString().isNotEmpty) {
          final office = _isCheckOut
              ? (data['checkOutOfficeName'] ?? data['CheckOutOfficeName'])
              : (data['checkInOfficeName'] ?? data['CheckInOfficeName']);
          if (!_isCheckOut) AttendanceReminderService.cancel();
          setState(() {
            _autoRetryCount = 0;
            _isAttendanceSubmitted = true;
            _isAutoRetrying = false;
            _isProcessingFace = false;
            _faceVerificationMessage = 'Absensi sudah tercatat.';
          });
          _showSuccessDialog({
            'message': 'Absensi sudah tercatat. Respons sebelumnya terlambat.',
            'timestamp': time.toString(),
            'office_name': office,
          });
          return;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _isProcessingFace = false;
      _isAutoRetrying = false;
      _faceVerificationMessage =
          'Status absensi belum dapat dipastikan karena koneksi. '
          'Periksa riwayat absensi sebelum mencoba lagi.';
    });
  }

  bool _isRetryableAttendanceFailure(String message) {
    final lower = message.toLowerCase();
    return lower.contains('koneksi') ||
        lower.contains('timeout') ||
        lower.contains('server') ||
        lower.contains('wajah') ||
        lower.contains('pencahayaan') ||
        lower.contains('posisi') ||
        lower.contains('keaslian') ||
        lower.contains('coba lagi');
  }

  void _handleOutsideRadius(String userId, String imageBase64) {
    if (!mounted) return;
    setState(() {
      _isProcessingFace = false;
      _isAutoRetrying = false;
    });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.location_off, color: Colors.orange[700], size: 26),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Di Luar Radius Kantor',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Anda berada di luar radius kantor terdekat.\n\n'
              'Absensi Anda akan diajukan ke Head HRD untuk disetujui '
              'terlebih dahulu sebelum tercatat resmi.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange[200]!),
              ),
              child: const Text(
                '⚠️ Jika ditolak, Anda harus melakukan absen ulang.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _retakePhoto();
            },
            child: Text('Batal', style: TextStyle(color: Colors.grey[600])),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _submitOutsideRadiusApproval(userId, imageBase64);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange[700],
              foregroundColor: Colors.white,
            ),
            child: const Text('Ajukan ke Head HRD'),
          ),
        ],
      ),
    );
  }

  Future<void> _submitOutsideRadiusApproval(
    String userId,
    String imageBase64,
  ) async {
    setState(() {
      _isProcessingFace = true;
      _faceVerificationMessage = '📋 Mengirim pengajuan ke Head HRD...';
    });

    final result = await AttendanceOutsideRadiusService.submit(
      userId: userId,
      attendanceType: _isCheckOut ? 'checkout' : 'checkin',
      latitude: _currentPosition?.latitude ?? 0,
      longitude: _currentPosition?.longitude ?? 0,
      distanceFromOffice: _nearestOfficeLocation?['distance'],
      nearestOfficeId: _nearestOfficeLocation?['id'],
      faceImageBase64: imageBase64,
      accuracyMeters: _currentPosition?.accuracy,
    );

    if (!mounted) return;
    setState(() {
      _isProcessingFace = false;
      _isAttendanceSubmitted = result['success'] ?? false;
      _faceVerificationMessage = result['success'] == true
          ? '✅ Pengajuan terkirim!\nMenunggu persetujuan Head HRD.'
          : '❌ ${result['message']}';
    });

    if (result['success'] == true) {
      _showOutsideRadiusSuccessDialog(result['request_id']);
    }
  }

  void _showOutsideRadiusSuccessDialog(int? requestId) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.pending_actions, color: Colors.orange, size: 28),
            SizedBox(width: 8),
            Text('Menunggu Persetujuan', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pengajuan absen luar radius Anda berhasil dikirim.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (requestId != null)
              Text(
                'No. Referensi: #$requestId',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            const SizedBox(height: 12),
            _stepInfo('1', 'Menunggu persetujuan Head HRD', Colors.orange),
            const SizedBox(height: 6),
            _stepInfo(
              '2',
              'Setelah disetujui, absensi tercatat otomatis',
              Colors.green,
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _goBackToHome(attendanceSuccess: true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange[700],
            ),
            child: const Text('OK', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _stepInfo(String num, String text, Color color) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            num,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
    ],
  );

  void _showSuccessDialog(Map<String, dynamic> result) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 28),
            const SizedBox(width: 8),
            Text(_isCheckOut ? "Check Out Berhasil" : "Check In Berhasil"),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(result['message'] ?? ''),
            if (result['timestamp'] != null) ...[
              const SizedBox(height: 8),
              Text(
                'Waktu: ${result['timestamp']}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
            if (result['office_name'] != null) ...[
              const SizedBox(height: 8),
              Text(
                'Lokasi: ${result['office_name']}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
            if (result['note'] != null) ...[
              const SizedBox(height: 8),
              Text(
                result['note'].toString(),
                style: TextStyle(fontSize: 11, color: Colors.grey[500]),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  Future<void> _getCurrentLocation() async {
    if (!mounted) return;
    setState(() {
      _isLoadingLocation = true;
      _isLocationKnown = false; // ← BARU: reset saat mulai load ulang
    });
    _locationTimer?.cancel();

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Layanan lokasi tidak aktif. Silakan aktifkan GPS.');
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          throw Exception('Izin lokasi ditolak.');
        }
      }
      if (permission == LocationPermission.deniedForever) {
        throw Exception('Izin lokasi ditolak secara permanen.');
      }

      _locationTimer = Timer(const Duration(seconds: 15), () {
        if (mounted && _isLoadingLocation) {
          setState(() {
            _locationInfo = "Timeout mendapatkan lokasi. Silakan coba lagi.";
            _isLoadingLocation = false;
          });
        }
      });

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );

      _locationTimer?.cancel();
      if (!mounted) return;

      _currentPosition = position;
      _nearestOfficeLocation = _findNearestOffice(position);

      if (_nearestOfficeLocation != null) {
        double distance = _nearestOfficeLocation!['distance'];
        double allowedRadius = (_nearestOfficeLocation!['radius_meters'] as num)
            .toDouble();
        // Cuma untuk tampilan — cermin dari toleransi akurasi GPS yang
        // sekarang juga diterapkan di server (lihat _kMaxGpsAccuracyToleranceMeters).
        // Server tetap yang memutuskan sesungguhnya, ini supaya user tidak
        // panik lihat "di luar radius" padahal nanti diterima server karena
        // GPS-nya memang kurang presisi (umum terjadi di web/laptop).
        final effectiveRadius =
            allowedRadius +
            (position.accuracy.isFinite
                ? position.accuracy.clamp(0, _kMaxGpsAccuracyToleranceMeters)
                : 0);
        setState(() {
          _locationInfo = distance <= effectiveRadius
              ? "✅ Dalam radius ${_nearestOfficeLocation!['office_name']}"
              : "❌ Di luar radius ${_nearestOfficeLocation!['office_name']} "
                    "(${distance.toStringAsFixed(0)}m dari batas "
                    "${allowedRadius.toStringAsFixed(0)}m, akurasi GPS "
                    "±${position.accuracy.toStringAsFixed(0)}m)";
          _isLoadingLocation = false;
          // Lokasi sudah didapat, WALAUPUN di luar radius.
          // Tombol tetap aktif — server yang akan memutuskan apakah
          // ini butuh persetujuan Head HRD atau tidak.
          _isLocationKnown = true; // ← BARU
        });
      } else {
        setState(() {
          _locationInfo =
              "❌ Di luar radius kantor perusahaan — persetujuan Head HRD diperlukan";
          _isLoadingLocation = false;
          _isLocationKnown =
              true; // ← BARU: tetap izinkan absen, server yang validasi
        });
      }
    } catch (e) {
      _locationTimer?.cancel();
      if (mounted) {
        setState(() {
          _locationInfo = "Error: ${e.toString()}";
          _isLoadingLocation = false;
          _isLocationKnown =
              false; // ← BARU: kalau GPS error/permission ditolak, tetap block
        });
      }
    }
  }

  Map<String, dynamic>? _findNearestOffice(Position userPosition) {
    if (_officeLocations.isEmpty) return null;
    Map<String, dynamic>? nearestOffice;
    double minDistance = double.infinity;

    for (var office in _officeLocations) {
      try {
        final double distance = Geolocator.distanceBetween(
          userPosition.latitude,
          userPosition.longitude,
          (office['latitude'] as num).toDouble(),
          (office['longitude'] as num).toDouble(),
        );
        if (distance < minDistance) {
          minDistance = distance;
          nearestOffice = Map<String, dynamic>.from(office);
          nearestOffice['distance'] = distance;
        }
      } catch (_) {
        continue;
      }
    }
    return nearestOffice;
  }

  Future<void> _checkPermissions() async {
    try {
      var locationStatus = await Permission.location.status;
      if (!locationStatus.isGranted) {
        locationStatus = await Permission.location.request();
      }

      var cameraStatus = PermissionStatus.granted;
      if (!_cameraExceptionEnabled) {
        cameraStatus = await Permission.camera.status;
        if (!cameraStatus.isGranted) {
          cameraStatus = await Permission.camera.request();
        }
      }

      if (locationStatus.isGranted && cameraStatus.isGranted) {
        await _getCurrentLocation();
      } else {
        if (mounted) {
          setState(() {
            _locationInfo = _cameraExceptionEnabled
                ? 'Izin lokasi diperlukan untuk absensi'
                : 'Izin diperlukan untuk akses lokasi dan kamera';
            _isLoadingLocation = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _locationInfo = "Error memeriksa izin: ${e.toString()}";
          _isLoadingLocation = false;
        });
      }
    }
  }

  void _retakePhoto() {
    _autoRetryTimer?.cancel();
    setState(() {
      _capturedImage = null;
      _capturedImageBytes = null;
      _isAttendanceSubmitted = false;
      _isAutoRetrying = false;
      _autoRetryCount = 0;
      _faceVerificationMessage = "";
      _isProcessingFace = false;
    });
  }

  void _refreshLocation() {
    _autoRetryTimer?.cancel();
    setState(() {
      _locationInfo = "Memuat lokasi...";
      _isLoadingLocation = true;
      _isLocationKnown = false; // ← BARU
      _capturedImage = null;
      _capturedImageBytes = null;
      _isAttendanceSubmitted = false;
      _isAutoRetrying = false;
      _autoRetryCount = 0;
      _faceVerificationMessage = "";
      _isProcessingFace = false;
    });
    _getCurrentLocation();
  }

  void _goBackToHome({bool? attendanceSuccess}) {
    if (widget.showBackButton) Navigator.pop(context, attendanceSuccess);
  }

  // ── Banner hari libur / WFH ───────────────────────────────────────
  Widget _buildHariBanner() {
    if (_isLoadingCalendar) return const SizedBox.shrink();
    if (!_isHariLibur && !_isWfh) return const SizedBox.shrink();

    Color bgColor, borderColor, textColor;
    IconData icon;
    String title, subtitle;

    if (_isWeekend) {
      bgColor = Colors.red[50]!;
      borderColor = Colors.red[300]!;
      textColor = Colors.red[800]!;
      icon = Icons.weekend_rounded;
      title = _keteranganHari;
      subtitle =
          'Tombol absensi dinonaktifkan. '
          'Jika lembur, ajukan melalui fitur Lembur.';
    } else if (_isHariLibur) {
      bgColor = Colors.orange[50]!;
      borderColor = Colors.orange[300]!;
      textColor = Colors.orange[800]!;
      icon = Icons.beach_access_rounded;
      title = 'Hari Libur: $_keteranganHari';
      subtitle = 'Hari ini libur. Absensi tetap bisa dilakukan jika lembur.';
    } else {
      bgColor = const Color(0xFFE8F8F2);
      borderColor = const Color(0xFF10B981);
      textColor = const Color(0xFF065F46);
      icon = Icons.home_work_rounded;
      title = 'Work From Home (WFH)';
      subtitle = _keteranganHari.isNotEmpty
          ? _keteranganHari
          : 'Hari ini jadwal WFH. Absensi tetap dilakukan dari rumah.';
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: textColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withOpacity(0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  // BUILD UTAMA
  // ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isWeb = _isWideScreen(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF5F9FF),
      appBar: _buildAppBar(),
      body: SafeArea(child: isWeb ? _buildWebLayout() : _buildMobileLayout()),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text(
        _cameraExceptionEnabled
            ? (_isCheckOut ? 'Check Out Khusus' : 'Check In Khusus')
            : (_isCheckOut ? 'Check Out Face ID' : 'Check In Face ID'),
        style: const TextStyle(
          color: Color(0xFF142A44),
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
      backgroundColor: Colors.white,
      elevation: 0,
      centerTitle: true,
      leading: widget.showBackButton
          ? IconButton(
              icon: Icon(Icons.arrow_back, color: Colors.grey[800]),
              onPressed: _isAutoRetrying
                  ? null
                  : () => _goBackToHome(
                      attendanceSuccess: _isAttendanceSubmitted,
                    ),
            )
          : null,
      actions: [
        IconButton(
          icon: Icon(Icons.refresh, color: const Color(0xFF1769AA)),
          onPressed: (_isLoadingLocation || _isAutoRetrying ||
                  _cameraExceptionLoading)
              ? null
              : _refreshAttendanceScreen,
        ),
      ],
    );
  }

  // ── Mobile Layout ─────────────────────────────────────────────────
  Widget _buildMobileLayout() {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Column(
        children: [
          _buildCheckInIntro(),
          _buildHariBanner(), // ← banner libur/WFH
          _buildLocationInfo(),
          _buildCameraExceptionError(),
          _buildCameraPreview(),
          _buildRetryIndicator(),
          _buildActionButton(),
          _buildTips(),
        ],
      ),
    );
  }

  // ── Web Layout ────────────────────────────────────────────────────
  Widget _buildCheckInIntro() => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFEAF4FF),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFD8E9FA)),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.face_retouching_natural_rounded,
          color: Color(0xFF1769AA),
          size: 26,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isCheckOut ? 'Check Out' : 'Check In',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF142A44),
                ),
              ),
              const SizedBox(height: 3),
              const Text(
                'Pastikan wajah terlihat jelas dan lokasi aktif.',
                style: TextStyle(fontSize: 12, color: Color(0xFF52657A)),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildWebLayout() {
    final accentColor = _isCheckOut ? Colors.red[600]! : Colors.blue[700]!;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Container(
            color: Colors.black,
            child: Column(
              children: [
                Expanded(child: _buildWebCameraArea()),
                if (_autoRetryCount > 0 || _isAutoRetrying)
                  _buildRetryIndicatorWeb(accentColor),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 320,
          child: Container(
            height: double.infinity,
            color: Colors.white,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHariBanner(), // ← banner di web
                  if (_isHariLibur || _isWfh) const SizedBox(height: 12),
                  // Header mode
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: accentColor.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accentColor.withOpacity(0.2)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _isCheckOut ? Icons.logout : Icons.login,
                          color: accentColor,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _isCheckOut ? 'Mode Check Out' : 'Mode Check In',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: accentColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildLocationInfoWeb(),
                  _buildCameraExceptionError(),
                  const SizedBox(height: 16),
                  if (_faceVerificationMessage.isNotEmpty) ...[
                    _buildVerificationStatusWeb(),
                    const SizedBox(height: 16),
                  ],
                  _buildActionButtonWeb(accentColor),
                  const SizedBox(height: 16),
                  if (!_isAttendanceSubmitted && !_isProcessingFace)
                    _buildTipsWeb(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWebCameraArea() =>
      _cameraExceptionEnabled ? _buildCameraExceptionPanel() :
      (_capturedImage != null || _capturedImageBytes != null)
      ? _buildWebCapturedView()
      : _buildWebLiveCameraView();

  Widget _buildCameraExceptionPanel() => Container(
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 220),
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: const Color(0xFFEAF4FF),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFB9D8F5)),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.verified_user_outlined, size: 54, color: Color(0xFF1769AA)),
        const SizedBox(height: 14),
        const Text('Absensi khusus aktif',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('HRD mengaktifkan absensi tanpa verifikasi kamera untuk akun ini. Lokasi, jam kerja, dan status absensi tetap diperiksa.',
          textAlign: TextAlign.center),
      ],
    ),
  );

  Widget _buildCameraExceptionButton() => SizedBox(
    width: double.infinity,
    child: ElevatedButton.icon(
      onPressed: _cameraExceptionLoading || !_isLocationKnown ||
              _isProcessingFace || _isAttendanceSubmitted
          ? null : _submitCameraException,
      icon: Icon(_isProcessingFace ? Icons.hourglass_top : Icons.touch_app),
      label: Text(_isProcessingFace ? 'Memproses...' :
          _isAttendanceSubmitted ? 'Absensi tercatat' :
          _isCheckOut ? 'Catat Check Out' : 'Catat Check In'),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1769AA),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );

  Widget _buildWebCapturedView() {
    return Stack(
      fit: StackFit.expand,
      children: [
        kIsWeb
            ? Image.memory(_capturedImageBytes!, fit: BoxFit.contain)
            : Image.file(_capturedImage!, fit: BoxFit.contain),
        if (_isProcessingFace)
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (_, __) => Container(
              color: Colors.black.withOpacity(0.55),
              child: Center(
                child: Transform.scale(
                  scale: _pulseAnimation.value,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 3,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _isAutoRetrying
                            ? "🔄 Mencoba ulang..."
                            : "🔍 Memverifikasi wajah...",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWebLiveCameraView() {
    if (_isCameraInitialized && _cameraController != null) {
      return _buildInteractiveCamera();
    }
    return _buildCameraUnavailableView();
  }

  Widget _buildCameraUnavailableView() {
    return Container(
      color: Colors.black87,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_cameraError == null)
              const CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 3,
              )
            else
              const Icon(Icons.videocam_off, color: Colors.white, size: 42),
            const SizedBox(height: 16),
            Text(
              _cameraError ?? 'Mempersiapkan kamera...',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            if (_cameraError != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () =>
                    _initializeCamera(cameraIndex: _selectedCameraIndex),
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  'Coba lagi',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocationInfoWeb() {
    final isInside =
        _locationInfo.contains("Dalam") || _locationInfo.contains("✅");
    final isError =
        _locationInfo.contains("Error") ||
        _locationInfo.contains("Timeout") ||
        _locationInfo.contains("❌");
    final color = isInside
        ? Colors.green
        : isError
        ? Colors.red
        : Colors.orange;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isInside
                    ? Icons.location_on
                    : isError
                    ? Icons.location_off
                    : Icons.location_searching,
                color: color,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Lokasi',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: (_isLoadingLocation || _isAutoRetrying)
                    ? null
                    : _refreshLocation,
                child: Icon(
                  Icons.refresh,
                  size: 16,
                  color: (_isLoadingLocation || _isAutoRetrying)
                      ? Colors.grey
                      : color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _locationInfo,
            style: TextStyle(
              fontSize: 12,
              color: _isLoadingLocation ? Colors.grey[500] : Colors.black87,
            ),
          ),
          if (_isLoadingLocation) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(color: color),
          ],
        ],
      ),
    );
  }

  Widget _buildVerificationStatusWeb() {
    final color = _isProcessingFace
        ? Colors.blue
        : _isAttendanceSubmitted
        ? Colors.green
        : _isAutoRetrying
        ? Colors.orange
        : Colors.red;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            _isProcessingFace
                ? Icons.hourglass_top
                : _isAttendanceSubmitted
                ? Icons.check_circle
                : Icons.info_outline,
            color: color,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _faceVerificationMessage,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black87,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtonWeb(Color accentColor) {
    if (_cameraExceptionEnabled) return _buildCameraExceptionButton();
    final bool isInside =
        _locationInfo.contains("Dalam") || _locationInfo.contains("✅");
    // Hari libur (termasuk weekend, _isHariLibur juga true untuk Sabtu/Minggu
    // — lihat _checkHariIni) tetap boleh absen, backend yang mencatatnya
    // sebagai status Lembur. Dulu weekend diblokir total di sini padahal
    // backend sudah mendukungnya.
    final bool canTakePhoto =
        !_isProcessingFace && !_isAutoRetrying && _isLocationKnown;

    final String label = _isProcessingFace
        ? "Memproses..."
        : _isAutoRetrying
        ? "Mencoba ulang..."
        : (_capturedImage == null && _capturedImageBytes == null)
        ? _isHariLibur
              ? "Absen (Lembur)"
              : _isWfh
              ? "Absen WFH"
              : !isInside
              ? "Ambil Foto (Luar Radius)"
              : "Ambil Foto"
        : _isAttendanceSubmitted
        ? "Foto Ulang"
        : "Coba Lagi";

    final Color btnColor = !canTakePhoto
        ? Colors.grey
        : _isWfh
        ? const Color(0xFF10B981)
        : _isHariLibur
        ? Colors.orange[700]!
        : !isInside
        ? Colors.orange[700]!
        : accentColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton.icon(
          onPressed: !canTakePhoto ? null : () => _captureImageFromCamera(),
          icon: Icon(
            _isProcessingFace ? Icons.hourglass_empty : Icons.camera_alt,
            color: Colors.white,
            size: 18,
          ),
          label: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: btnColor,
            disabledBackgroundColor: Colors.grey[400],
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        if (widget.showBackButton) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _isAutoRetrying
                ? null
                : () =>
                      _goBackToHome(attendanceSuccess: _isAttendanceSubmitted),
            icon: Icon(Icons.arrow_back, size: 16, color: Colors.grey[700]),
            label: Text('Kembali', style: TextStyle(color: Colors.grey[700])),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              side: BorderSide(color: Colors.grey.shade300),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTipsWeb() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.blue[50],
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.blue[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "💡 Tips agar berhasil:",
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.blue[800],
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          for (var tip in [
            "Posisikan wajah tepat di tengah oval",
            "Pastikan wajah terang, hindari cahaya belakang",
            "Lepaskan kacamata hitam atau masker",
            "Jaga jarak 30–50 cm dari kamera",
            "Tatap langsung ke kamera",
          ])
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                "• $tip",
                style: TextStyle(fontSize: 12, color: Colors.blue[700]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRetryIndicatorWeb(Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Colors.black87,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Percobaan otomatis: $_autoRetryCount / $_maxAutoRetry",
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              if (_retryCountdown > 0)
                Text(
                  "Dalam ${_retryCountdown}s...",
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: _autoRetryCount / _maxAutoRetry,
            backgroundColor: Colors.white24,
            color: color,
          ),
        ],
      ),
    );
  }

  // ── Mobile shared widgets ─────────────────────────────────────────
  Widget _buildLocationInfo() {
    final screenWidth = MediaQuery.of(context).size.width;
    final isInside =
        _locationInfo.contains("Dalam") || _locationInfo.contains("✅");
    final isError =
        _locationInfo.contains("Error") ||
        _locationInfo.contains("Timeout") ||
        _locationInfo.contains("❌");

    return Container(
      padding: EdgeInsets.all(screenWidth * 0.04),
      margin: EdgeInsets.all(screenWidth * 0.04),
      decoration: BoxDecoration(
        color: isInside
            ? Colors.green[50]
            : isError
            ? Colors.red[50]
            : Colors.orange[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isInside
              ? Colors.green[300]!
              : isError
              ? Colors.red[300]!
              : Colors.orange[300]!,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                isInside
                    ? Icons.location_on
                    : isError
                    ? Icons.location_off
                    : Icons.location_searching,
                color: isInside
                    ? Colors.green
                    : isError
                    ? Colors.red
                    : Colors.orange,
                size: screenWidth * 0.06,
              ),
              SizedBox(width: screenWidth * 0.02),
              Expanded(
                child: Text(
                  _locationInfo,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: _isLoadingLocation ? Colors.grey : Colors.black87,
                    fontSize: screenWidth * 0.035,
                  ),
                ),
              ),
            ],
          ),
          if (_isLoadingLocation)
            Padding(
              padding: EdgeInsets.only(top: screenWidth * 0.02),
              child: const LinearProgressIndicator(),
            ),
        ],
      ),
    );
  }

  Widget _buildCameraPreview() {
    if (_cameraExceptionEnabled) return _buildCameraExceptionPanel();
    final screenWidth = MediaQuery.of(context).size.width;
    return Container(
      width: screenWidth,
      height: screenWidth * 1.33,
      margin: EdgeInsets.symmetric(horizontal: screenWidth * 0.04),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.black,
        boxShadow: [
          BoxShadow(
            color: (_isCheckOut ? Colors.red : Colors.blue).withOpacity(0.3),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: (_capturedImage != null || _capturedImageBytes != null)
            ? _buildCapturedImageView()
            : _buildLiveCameraView(),
      ),
    );
  }

  Widget _buildCapturedImageView() {
    return Stack(
      children: [
        SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: kIsWeb
              ? Image.memory(_capturedImageBytes!, fit: BoxFit.contain)
              : Image.file(_capturedImage!, fit: BoxFit.contain),
        ),
        if (_isProcessingFace)
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (_, __) => Container(
              color: Colors.black.withOpacity(0.55),
              child: Center(
                child: Transform.scale(
                  scale: _pulseAnimation.value,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 3,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _isAutoRetrying
                            ? "🔄 Mencoba ulang..."
                            : "🔍 Memverifikasi wajah...",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        _buildStatusOverlay(),
      ],
    );
  }

  Widget _buildLiveCameraView() {
    if (_isCameraInitialized && _cameraController != null) {
      return _buildInteractiveCamera();
    }
    return _buildCameraUnavailableView();
  }

  Widget _buildInteractiveCamera() {
    final controller = _cameraController!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final previewSize = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _isProcessingFace
              ? null
              : (details) => _focusCamera(details, previewSize),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Jangan gunakan BoxFit.cover di sini. Pada browser ponsel,
              // rasio layar dan sensor kamera hampir selalu berbeda sehingga
              // cover memangkas sisi gambar dan terasa seperti kamera zoom.
              // Contain mempertahankan bidang pandang asli seperti aplikasi
              // kamera; ruang kosong diisi latar hitam tanpa meregangkan foto.
              ColoredBox(
                color: Colors.black,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: controller.value.previewSize?.height ?? 720.0,
                      height: controller.value.previewSize?.width ?? 1280.0,
                      child: CameraPreview(controller),
                    ),
                  ),
                ),
              ),
              RealtimeFaceGuide(
                isProcessing: _isProcessingFace,
                showRegistrationInfo: !_isFaceRegistered,
                isCheckOut: _isCheckOut,
              ),
              if (_focusPoint != null)
                Positioned(
                  left: _focusPoint!.dx - 24,
                  top: _focusPoint!.dy - 24,
                  child: IgnorePointer(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.amber, width: 2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Center(
                        child: Icon(Icons.add, color: Colors.amber, size: 18),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 12,
                right: 12,
                child: Row(
                  children: [
                    _cameraControlButton(
                      icon: _flashMode == FlashMode.off
                          ? Icons.flash_off
                          : Icons.flash_on,
                      tooltip: 'Lampu kamera',
                      onPressed: _toggleFlash,
                    ),
                    if ((_cameras?.length ?? 0) > 1) ...[
                      const SizedBox(width: 8),
                      _cameraControlButton(
                        icon: Icons.cameraswitch,
                        tooltip: 'Ganti kamera',
                        onPressed: _switchCamera,
                      ),
                    ],
                  ],
                ),
              ),
              if (!_isProcessingFace)
                const Positioned(
                  left: 12,
                  bottom: 12,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Text(
                          'Ketuk wajah untuk fokus',
                          style: TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _cameraControlButton({
    required IconData icon,
    required String tooltip,
    required Future<void> Function() onPressed,
  }) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: _isProcessingFace ? null : onPressed,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }

  Widget _buildStatusOverlay() {
    if (_faceVerificationMessage.isEmpty) return const SizedBox.shrink();

    Color bgColor = _isProcessingFace
        ? Colors.blue
        : _isAttendanceSubmitted
        ? Colors.green
        : _isAutoRetrying
        ? Colors.orange
        : Colors.red;

    return Positioned(
      bottom: 16,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor.withOpacity(0.92),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          _faceVerificationMessage,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildRetryIndicator() {
    if (_autoRetryCount == 0 && !_isAutoRetrying) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Percobaan otomatis: $_autoRetryCount / $_maxAutoRetry",
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.orange[700],
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (_retryCountdown > 0)
                Text(
                  "Dalam ${_retryCountdown}s...",
                  style: TextStyle(fontSize: 12, color: Colors.orange[700]),
                ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: _autoRetryCount / _maxAutoRetry,
            backgroundColor: Colors.orange[100],
            color: Colors.orange,
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton() {
    if (_cameraExceptionEnabled) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _buildCameraExceptionButton(),
      );
    }
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isInside =
        _locationInfo.contains("Dalam") || _locationInfo.contains("✅");
    // canTakePhoto sekarang pakai _isLocationKnown, bukan isInside.
    // Artinya tombol tetap aktif walau di luar radius — server yang
    // memutuskan apakah butuh persetujuan Head HRD atau tidak.
    // Hari libur (termasuk weekend, _isHariLibur juga true untuk Sabtu/Minggu
    // — lihat _checkHariIni) tetap boleh absen, backend yang mencatatnya
    // sebagai status Lembur. Dulu weekend diblokir total di sini padahal
    // backend sudah mendukungnya.
    final bool canTakePhoto =
        !_isProcessingFace && !_isAutoRetrying && _isLocationKnown;

    final String label = _isProcessingFace
        ? "Memproses..."
        : _isAutoRetrying
        ? "Mencoba ulang..."
        : (_capturedImage == null && _capturedImageBytes == null)
        ? _isHariLibur
              ? "Absen (Lembur)"
              : _isWfh
              ? "Absen WFH"
              : !isInside
              ? "Ambil Foto (Luar Radius)"
              : "Ambil Foto"
        : _isAttendanceSubmitted
        ? "Foto Ulang"
        : "Coba Lagi";

    final Color btnColor = !canTakePhoto
        ? Colors.grey
        : _isWfh
        ? const Color(0xFF10B981)
        : _isHariLibur
        ? Colors.orange[700]!
        : !isInside
        ? Colors.orange[700]!
        : const Color(0xFF1769AA);

    return Container(
      width: double.infinity,
      margin: EdgeInsets.all(screenWidth * 0.04),
      child: Row(
        children: [
          if (widget.showBackButton) ...[
            Expanded(
              flex: 1,
              child: ElevatedButton(
                onPressed: _isAutoRetrying
                    ? null
                    : () => _goBackToHome(
                        attendanceSuccess: _isAttendanceSubmitted,
                      ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  backgroundColor: Colors.grey[300],
                ),
                child: Text(
                  "Kembali",
                  style: TextStyle(
                    color: Colors.grey[700],
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            flex: widget.showBackButton ? 2 : 1,
            child: ElevatedButton.icon(
              onPressed: !canTakePhoto
                  ? null
                  : (_capturedImage == null && _capturedImageBytes == null)
                  ? () => _captureImageFromCamera()
                  : _isAttendanceSubmitted
                  ? _retakePhoto
                  : () => _captureImageFromCamera(),
              icon: Icon(
                _isProcessingFace
                    ? Icons.hourglass_empty
                    : (_capturedImage == null && _capturedImageBytes == null) ||
                          !_isAttendanceSubmitted
                    ? Icons.camera_alt
                    : Icons.refresh,
                color: Colors.white,
              ),
              label: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                backgroundColor: btnColor,
                disabledBackgroundColor: Colors.grey[400],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTips() {
    if (_isAttendanceSubmitted || _isProcessingFace) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue[50],
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.blue[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "💡 Tips agar berhasil:",
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.blue[800],
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          for (var tip in [
            "Posisikan wajah tepat di tengah oval",
            "Pastikan wajah terang, hindari cahaya belakang",
            "Lepaskan kacamata hitam atau masker",
            "Jaga jarak 30–50 cm dari kamera",
            "Tatap langsung ke kamera",
          ])
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                "• $tip",
                style: TextStyle(fontSize: 12, color: Colors.blue[700]),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// REALTIME FACE GUIDE (tidak berubah)
// ─────────────────────────────────────────────────────────────────
class RealtimeFaceGuide extends StatelessWidget {
  final bool isProcessing;
  final bool showRegistrationInfo;
  final bool isCheckOut;

  const RealtimeFaceGuide({
    super.key,
    required this.isProcessing,
    required this.showRegistrationInfo,
    this.isCheckOut = false,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isWeb = size.width >= 768;
    final guideWidth = isWeb ? size.width * 0.25 : size.width * 0.6;
    final guideHeight = guideWidth * 1.2;
    final accentColor = isCheckOut ? Colors.red[300]! : Colors.blue[300]!;

    return Stack(
      children: [
        Container(color: Colors.black.withOpacity(0.35)),
        Center(
          child: Container(
            width: guideWidth,
            height: guideHeight,
            decoration: BoxDecoration(
              border: Border.all(
                color: isProcessing ? Colors.greenAccent : Colors.white,
                width: 3,
              ),
              borderRadius: BorderRadius.circular(guideWidth * 0.6),
            ),
          ),
        ),
        Center(
          child: SizedBox(
            width: guideWidth,
            height: guideHeight,
            child: Stack(
              children: [
                _corner(top: 0, left: 0, t: true, l: true),
                _corner(top: 0, right: 0, t: true, r: true),
                _corner(bottom: 0, left: 0, b: true, l: true),
                _corner(bottom: 0, right: 0, b: true, r: true),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 80,
          left: 20,
          right: 20,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.72),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              isProcessing
                  ? "⏳ Sedang memverifikasi..."
                  : "📷 Posisikan wajah dalam oval\n"
                        "Pastikan wajah terang & terlihat jelas",
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        if (showRegistrationInfo && !isProcessing)
          Positioned(
            top: 40,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accentColor.withOpacity(0.9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Wajah belum terdaftar – akan didaftarkan otomatis",
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (isProcessing)
          Positioned(
            top: 40,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  ),
                  SizedBox(width: 12),
                  Text(
                    "Memproses foto...",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _corner({
    double? top,
    double? bottom,
    double? left,
    double? right,
    bool t = false,
    bool b = false,
    bool l = false,
    bool r = false,
  }) => Positioned(
    top: top,
    bottom: bottom,
    left: left,
    right: right,
    child: Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        border: Border(
          top: t
              ? const BorderSide(color: Colors.white, width: 4)
              : BorderSide.none,
          bottom: b
              ? const BorderSide(color: Colors.white, width: 4)
              : BorderSide.none,
          left: l
              ? const BorderSide(color: Colors.white, width: 4)
              : BorderSide.none,
          right: r
              ? const BorderSide(color: Colors.white, width: 4)
              : BorderSide.none,
        ),
      ),
    ),
  );
}
