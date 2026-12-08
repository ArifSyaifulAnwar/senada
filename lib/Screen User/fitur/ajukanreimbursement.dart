// HalamanAjukanReimbursement - Perbaikan dengan integrasi notifikasi database
// ignore_for_file: library_private_types_in_public_api, use_build_context_synchronously, deprecated_member_use

import 'dart:convert';
import 'package:absensikaryawan/Services/config.dart';
import 'package:absensikaryawan/Services/reimbursementmodel.dart';
import 'package:absensikaryawan/Services/reimbursementservice.dart';
import 'package:absensikaryawan/Services/token_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class HalamanAjukanReimbursement extends StatefulWidget {
  /// Kalau diisi, form ini jadi mode "Edit & Ajukan Ulang" untuk reimbursement
  /// yang statusnya "Perlu Revisi" alih-alih membuat pengajuan baru.
  final ReimbursementData? existingItem;

  const HalamanAjukanReimbursement({super.key, this.existingItem});

  @override
  _HalamanAjukanReimbursementState createState() =>
      _HalamanAjukanReimbursementState();
}

class _HalamanAjukanReimbursementState
    extends State<HalamanAjukanReimbursement> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _judulController = TextEditingController();
  final TextEditingController _jumlahController = TextEditingController();
  final TextEditingController _tanggalController = TextEditingController();
  final TextEditingController _keteranganController = TextEditingController();
  List<FinanceUserOption> _financeUsers = [];
  String? _selectedFinanceUserId;
  bool _isLoadingFinanceUsers = true;
  final ReimbursementService _reimbursementService = ReimbursementService();

  String _selectedCategory = '';
  List<ReimbursementCategory> _categories = [];
  final List<PendingAttachmentFile> _selectedFiles = [];
  bool _isSubmitting = false;
  bool _isLoadingCategories = true;
  String? _currentUserId;
  DateTime? _selectedDate;

  bool get _isEditMode => widget.existingItem != null;
  List<ReimbursementAttachmentMeta> _existingAttachments = [];
  bool _isLoadingExistingAttachments = false;

  @override
  void initState() {
    super.initState();
    _initializeNotifications();
    if (_isEditMode) _prefillFromExistingItem();
    _initializePage();
  }

  Future<void> _initializePage() async {
    final hasUser = await _loadUserData();
    if (!hasUser || !mounted) return;

    await Future.wait([_loadCategories(), _loadFinanceUsers()]);
    if (_isEditMode && mounted) await _loadExistingAttachments();
  }

  void _prefillFromExistingItem() {
    final item = widget.existingItem!;
    _judulController.text = item.title;
    _jumlahController.text = item.amount.toStringAsFixed(
      item.amount % 1 == 0 ? 0 : 2,
    );
    _keteranganController.text = item.description ?? '';
    _selectedCategory = item.category;
    _selectedDate = item.expenseDate;
    _tanggalController.text = DateFormat(
      'dd MMMM yyyy',
    ).format(item.expenseDate);
    _selectedFinanceUserId = item.financeTargetUserId;
  }

  Future<void> _loadExistingAttachments() async {
    setState(() => _isLoadingExistingAttachments = true);
    try {
      final attachments = await _reimbursementService.getAttachments(
        reimbursementId: widget.existingItem!.id,
        userId: _currentUserId!,
      );
      setState(() {
        _existingAttachments = attachments;
        _isLoadingExistingAttachments = false;
      });
    } catch (e) {
      setState(() => _isLoadingExistingAttachments = false);
    }
  }

  Future<void> _removeExistingAttachment(
    ReimbursementAttachmentMeta attachment,
  ) async {
    if (_currentUserId == null) return;
    final result = await _reimbursementService.deleteAttachment(
      attachmentId: attachment.id,
      userId: _currentUserId!,
    );
    if (result.success) {
      setState(() {
        _existingAttachments.removeWhere((a) => a.id == attachment.id);
      });
    } else {
      _showErrorSnackBar(result.message);
    }
  }

  Future<void> _loadFinanceUsers() async {
    final userId = _currentUserId;
    if (userId == null) return;

    try {
      final users = await _reimbursementService.getFinanceUsers(userId);
      if (!mounted) return;
      setState(() {
        _financeUsers = users;
        _isLoadingFinanceUsers = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingFinanceUsers = false);
      _showErrorSnackBar('Gagal memuat daftar Finance');
    }
  }

  Widget _buildFinanceTargetDropdown() {
    if (_isLoadingFinanceUsers) {
      return Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.grey[100],
        ),
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_financeUsers.isEmpty) {
      return Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.grey[100],
          border: Border.all(color: Colors.red[300]!),
        ),
        child: Center(
          child: Text(
            'Gagal memuat daftar Finance',
            style: TextStyle(color: Colors.red[600]),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: DropdownButtonFormField<String>(
        isExpanded: true,
        // BUG lama: _selectedFinanceUserId (dari item.financeTargetUserId saat
        // edit/revisi pengajuan lama) dikirim apa adanya ke value — kalau Finance
        // itu sudah nonaktif/dihapus dari _financeUsers, tidak ada item yang
        // cocok dan Flutter crash. Fallback ke null (tampilkan hint) kalau
        // sudah tidak ada di daftar Finance yang aktif saat ini.
        value: _financeUsers.any((f) => f.userId == _selectedFinanceUserId)
            ? _selectedFinanceUserId
            : null,
        decoration: _buildModernInputDecoration(
          labelText: 'Tujukan ke Finance',
          prefixIcon: Icon(
            Icons.account_balance_wallet_outlined,
            color: Colors.grey[600],
            size: 20,
          ),
        ),
        items: _financeUsers.map((f) {
          return DropdownMenuItem<String>(
            value: f.userId,
            child: Text(
              f.jobPosition != null && f.jobPosition!.isNotEmpty
                  ? '${f.name} (${f.jobPosition})'
                  : f.name,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                fontSize: _getResponsiveFontSize(context, 14),
                fontWeight: FontWeight.w500,
              ),
            ),
          );
        }).toList(),
        onChanged: (value) {
          setState(() => _selectedFinanceUserId = value);
        },
        validator: (value) {
          if (value == null || value.isEmpty) {
            return 'Pilih tujuan Finance';
          }
          return null;
        },
        dropdownColor: Colors.white,
        borderRadius: BorderRadius.circular(16),
        icon: Icon(Icons.keyboard_arrow_down_rounded, color: Colors.grey[600]),
      ),
    );
  }

  static Future<String?> _getToken() => TokenService.getToken();

  // =============================================
  // NOTIFICATION INITIALIZATION
  // =============================================

  Future<void> _initializeNotifications() async {
    // Android initialization
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('ic_stat_senada');

    // iOS initialization
    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        );

    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsIOS,
        );

    await flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    await _createNotificationChannel();
    await _requestNotificationPermission();
  }

  Future<void> _createNotificationChannel() async {
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'reimbursement_channel',
      'Reimbursement Notifications',
      description: 'Notifikasi untuk status reimbursement',
      importance: Importance.high,
      enableVibration: true,
      playSound: true,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
        flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();

    if (androidImplementation != null) {
      await androidImplementation.createNotificationChannel(channel);
    }
  }

  void _onNotificationTapped(NotificationResponse notificationResponse) {
    final String? payload = notificationResponse.payload;
    if (payload != null) {
      // Navigate to reimbursement status page if needed
    }
  }

  // =============================================
  // DATABASE NOTIFICATION INTEGRATION
  // =============================================

  Future<bool> _addNotificationToDatabase({
    required String userId,
    required String title,
    required String message,
    required String type,
    String? referenceId,
    String? referenceType,
    bool isImportant = false,
    String? actionText,
    String? actionUrl,
  }) async {
    try {
      final accessToken = await _getToken();
      if (accessToken == null) {
        return false;
      }

      final notificationData = {
        "userId": userId,
        "title": title,
        "message": message,
        "type": type,
        "referenceId": referenceId,
        "referenceType": referenceType,
        "isImportant": isImportant,
        "actionText": actionText,
        "actionUrl": actionUrl,
      };

      final response = await http.post(
        Uri.parse('$baseURL/api/notification/create'),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(notificationData),
      );

      if (response.statusCode == 200) {
        final responseData = json.decode(response.body);
        if (responseData['success'] == true) {
          return true;
        } else {
          return false;
        }
      } else {
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  // =============================================
  // IMPROVED SUCCESS NOTIFICATION
  // =============================================

  Future<void> _showSuccessNotification(String reimbursementId) async {
    try {
      // Check permission first
      bool hasPermission = await _checkNotificationPermission();
      if (!hasPermission) {
        return;
      }

      // Get amount for notification
      final amountText = _jumlahController.text.replaceAll(',', '');
      final amount = double.tryParse(amountText) ?? 0;
      final formattedAmount = _formatCurrency(amount);

      // Prepare notification content
      final title = 'Reimbursement Berhasil Diajukan ✅';
      final body = 'Pengajuan Rp $formattedAmount telah dikirim untuk review';
      final bigText =
          'Pengajuan reimbursement "${_judulController.text}" sebesar Rp $formattedAmount telah berhasil diajukan dan sedang dalam proses review oleh tim finance. Anda akan mendapat notifikasi ketika status berubah.';

      // Create notification details
      final BigTextStyleInformation bigTextStyle = BigTextStyleInformation(
        bigText,
        contentTitle: title,
        summaryText: 'Status: Menunggu Persetujuan',
      );

      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
            'reimbursement_channel',
            'Reimbursement Notifications',
            channelDescription: 'Notifikasi untuk status reimbursement',
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
            icon: 'ic_stat_senada',
            largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            styleInformation: bigTextStyle,
            actions: <AndroidNotificationAction>[
              AndroidNotificationAction(
                'view_status',
                'Lihat Status',
                showsUserInterface: true,
              ),
            ],
          );

      final DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: 'default',
        badgeNumber: 1,
        subtitle: 'Status: Menunggu Persetujuan',
        threadIdentifier: 'reimbursement_thread',
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      // Show local notification
      await flutterLocalNotificationsPlugin.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title,
        body,
        notificationDetails,
        payload: 'reimbursement_success_$reimbursementId',
      );

      // Add notification to database
      final dbResult = await _addNotificationToDatabase(
        userId: _currentUserId!,
        title: title,
        message: bigText,
        type: 'reimbursement',
        referenceId: reimbursementId,
        referenceType: 'reimbursement',
        isImportant: true,
        actionText: 'Lihat Status',
        actionUrl: '/reimbursement/status/$reimbursementId',
      );

      if (dbResult) {
      } else {}
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<bool> _checkNotificationPermission() async {
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        final status = await Permission.notification.status;
        return status.isGranted;
      } else if (Theme.of(context).platform == TargetPlatform.iOS) {
        final iosPlugin = flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        if (iosPlugin != null) {
          return await iosPlugin.requestPermissions(
                alert: true,
                badge: true,
                sound: true,
              ) ??
              false;
        }
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // =============================================
  // IMPROVED SUBMIT FORM
  // =============================================

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final hasAttachment = _isEditMode
        ? (_selectedFiles.isNotEmpty || _existingAttachments.isNotEmpty)
        : _selectedFiles.isNotEmpty;
    if (!hasAttachment) {
      _showErrorSnackBar('Harap upload minimal 1 bukti pembayaran');
      return;
    }

    if (_currentUserId == null) {
      _showErrorSnackBar('User ID tidak ditemukan');
      return;
    }

    if (_selectedDate == null) {
      _showErrorSnackBar('Harap pilih tanggal pengeluaran');
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final amountText = _jumlahController.text.replaceAll(',', '');
      final amount = double.tryParse(amountText);

      if (amount == null || amount <= 0) {
        throw Exception('Jumlah tidak valid');
      }

      if (_isEditMode) {
        final response = await _reimbursementService.updateWithAttachments(
          id: widget.existingItem!.id,
          userId: _currentUserId!,
          title: _judulController.text.trim(),
          category: _selectedCategory,
          amount: amount,
          expenseDate: _selectedDate!,
          description: _keteranganController.text.trim().isEmpty
              ? null
              : _keteranganController.text.trim(),
          financeTargetUserId: _selectedFinanceUserId,
          newAttachments: _selectedFiles,
          startingSortOrder: _existingAttachments.length + 1,
        );

        setState(() {
          _isSubmitting = false;
        });

        if (response.success) {
          _showSuccessSnackBar(response.message);
          Navigator.pop(context, true);
        } else {
          _showErrorSnackBar(response.message);
        }
        return;
      }

      // Submit reimbursement + upload semua attachment
      final response = await _reimbursementService.submitWithAttachments(
        userId: _currentUserId!,
        title: _judulController.text.trim(),
        category: _selectedCategory,
        amount: amount,
        expenseDate: _selectedDate!,
        description: _keteranganController.text.trim().isEmpty
            ? null
            : _keteranganController.text.trim(),
        attachments: _selectedFiles,
        financeTargetUserId: _selectedFinanceUserId, // ← BARU
      );

      setState(() {
        _isSubmitting = false;
      });

      if (response.success) {
        await _showSuccessNotification(
          response.reimbursementId?.toString() ?? '',
        );
        _showSuccessSnackBar(response.message);
        Navigator.pop(context, true);
      } else {
        _showErrorSnackBar(response.message);
      }
    } catch (e) {
      setState(() {
        _isSubmitting = false;
      });
      _showErrorSnackBar('Terjadi kesalahan: $e');
    }
  }

  // =============================================
  // PERMISSION HANDLING
  // =============================================

  Future<void> _requestNotificationPermission() async {
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        final status = await Permission.notification.request();
        if (status.isGranted) {
        } else if (status.isDenied) {
          if (mounted) {
            _showPermissionDialog();
          }
        } else if (status.isPermanentlyDenied) {
          if (mounted) {
            _showSettingsDialog();
          }
        }

        // Request additional permission for Android 13+
        final notificationPlugin = flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (notificationPlugin != null) {}
      }

      if (Theme.of(context).platform == TargetPlatform.iOS) {
        final iosPlugin = flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        if (iosPlugin != null) {
          final granted = await iosPlugin.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
          if (granted != true) {
            if (mounted) {
              _showPermissionDialog();
            }
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showPermissionDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Izin Notifikasi'),
          content: const Text(
            'Aplikasi membutuhkan izin notifikasi untuk memberitahu Anda ketika pengajuan reimbursement berhasil. '
            'Silakan berikan izin notifikasi agar Anda tidak melewatkan informasi penting.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Nanti'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                _requestNotificationPermission();
              },
              child: const Text('Berikan Izin'),
            ),
          ],
        );
      },
    );
  }

  void _showSettingsDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Izin Notifikasi Diperlukan'),
          content: const Text(
            'Izin notifikasi telah ditolak secara permanen. '
            'Silakan buka pengaturan aplikasi untuk mengaktifkan notifikasi.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                openAppSettings();
              },
              child: const Text('Buka Pengaturan'),
            ),
          ],
        );
      },
    );
  }

  // =============================================
  // HELPER METHODS
  // =============================================

  String _formatCurrency(double amount) {
    final formatter = NumberFormat.currency(
      locale: 'id_ID',
      symbol: '',
      decimalDigits: 0,
    );
    return formatter.format(amount).replaceAll(',', '.');
  }

  Future<bool> _loadUserData() async {
    final prefs = await SharedPreferences.getInstance();
    _currentUserId = prefs.getString('UserID');
    if (_currentUserId == null) {
      if (!mounted) return false;
      _showErrorSnackBar('User ID tidak ditemukan');
      Navigator.pop(context);
      return false;
    }
    return true;
  }

  Future<void> _loadCategories() async {
    final userId = _currentUserId;
    if (userId == null) return;

    try {
      final categories = await _reimbursementService.getCategories(userId);
      if (!mounted) return;
      setState(() {
        _categories = categories;
        final hasExistingCategory =
            _isEditMode &&
            categories.any((c) => c.name == widget.existingItem!.category);
        if (hasExistingCategory) {
          _selectedCategory = widget.existingItem!.category;
        } else if (_isEditMode) {
          // BUG lama: _selectedCategory sudah diisi item.category duluan
          // (lewat _prefillFromExistingItem, sebelum daftar kategori ini
          // selesai dimuat), jadi kondisi `_selectedCategory.isEmpty` di
          // bawah tidak pernah kena walau kategori aslinya sudah tidak ada
          // di daftar aktif sekarang (mis. sudah di-rename/dihapus admin)
          // — dropdown-nya crash. Reset ke kosong (bukan diam-diam ganti ke
          // kategori lain) supaya user sadar harus pilih ulang.
          _selectedCategory = '';
        } else if (categories.isNotEmpty && _selectedCategory.isEmpty) {
          _selectedCategory = categories.first.name;
        }
        _isLoadingCategories = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingCategories = false;
      });
      _showErrorSnackBar('Gagal memuat kategori');
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  // =============================================
  // FILE HANDLING METHODS
  // =============================================

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      // Tidak dibatasi ke belakang — biar bisa direkap transaksi dari
      // tahun-tahun sebelumnya. Batas depan tetap hari ini karena
      // reimbursement hanya untuk transaksi yang sudah terjadi.
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: const Color(0xFF1769AA),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _tanggalController.text = DateFormat('dd MMMM yyyy').format(picked);
      });
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final picker = ImagePicker();

      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (image == null) return;

      final bytes = await image.readAsBytes();

      await _validateAndSetBytes(
        bytes: bytes,
        fileName: image.name.isNotEmpty
            ? image.name
            : 'bukti_galeri_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
    } catch (e) {
      _showErrorSnackBar('Gagal memilih foto dari galeri: $e');
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final picker = ImagePicker();

      final XFile? image = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (image == null) return;

      final bytes = await image.readAsBytes();

      await _validateAndSetBytes(
        bytes: bytes,
        fileName: image.name.isNotEmpty
            ? image.name
            : 'bukti_kamera_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
    } catch (e) {
      _showErrorSnackBar('Gagal mengambil foto dari kamera: $e');
    }
  }

  Future<void> _pickFromFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
        allowMultiple: false,
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final bytes = file.bytes;

      if (bytes == null || bytes.isEmpty) {
        _showErrorSnackBar('File tidak dapat dibaca. Silakan pilih ulang.');
        return;
      }

      await _validateAndSetBytes(bytes: bytes, fileName: file.name);
    } catch (e) {
      _showErrorSnackBar('Gagal memilih file: $e');
    }
  }

  Future<void> _validateAndSetBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      const maxSize = 10 * 1024 * 1024;
      const maxFiles = 5;

      if (_selectedFiles.length >= maxFiles) {
        _showErrorSnackBar('Maksimal $maxFiles file dapat ditambahkan.');
        return;
      }

      if (bytes.isEmpty) {
        _showErrorSnackBar('File kosong atau tidak dapat dibaca.');
        return;
      }

      if (bytes.length > maxSize) {
        _showErrorSnackBar(
          'Ukuran file terlalu besar. Maksimal 10MB per file.',
        );
        return;
      }

      final extension = fileName.contains('.')
          ? fileName.split('.').last.toLowerCase()
          : '';

      const allowedExtensions = ['jpg', 'jpeg', 'png', 'pdf'];

      if (!allowedExtensions.contains(extension)) {
        _showErrorSnackBar(
          'Format file tidak didukung. Gunakan JPG, PNG, atau PDF.',
        );
        return;
      }

      String mimeType;
      switch (extension) {
        case 'jpg':
        case 'jpeg':
          mimeType = 'image/jpeg';
          break;
        case 'png':
          mimeType = 'image/png';
          break;
        case 'pdf':
          mimeType = 'application/pdf';
          break;
        default:
          mimeType = 'application/octet-stream';
      }

      setState(() {
        _selectedFiles.add(
          PendingAttachmentFile(
            bytes: bytes,
            fileName: fileName,
            extension: extension,
            mimeType: mimeType,
          ),
        );
      });
    } catch (e) {
      _showErrorSnackBar('Gagal memproses file: $e');
    }
  }

  void _removeFile(int index) {
    setState(() {
      _selectedFiles.removeAt(index);
    });
  }

  // =============================================
  // VALIDATION METHODS
  // =============================================

  String? _validateJudul(String? value) {
    if (value == null || value.isEmpty) {
      return 'Judul tidak boleh kosong';
    }
    if (value.length < 5) {
      return 'Judul terlalu pendek (minimal 5 karakter)';
    }
    if (value.length > 255) {
      return 'Judul terlalu panjang (maksimal 255 karakter)';
    }
    return null;
  }

  String? _validateJumlah(String? value) {
    if (value == null || value.isEmpty) {
      return 'Jumlah tidak boleh kosong';
    }

    final cleanValue = value.replaceAll(',', '');
    if (double.tryParse(cleanValue) == null) {
      return 'Masukkan angka yang valid';
    }

    final amount = double.parse(cleanValue);
    if (amount <= 0) {
      return 'Jumlah harus lebih dari 0';
    }
    if (amount > 999999999) {
      return 'Jumlah terlalu besar';
    }
    return null;
  }

  bool _isFormValid() {
    final hasAttachment = _isEditMode
        ? (_selectedFiles.isNotEmpty || _existingAttachments.isNotEmpty)
        : _selectedFiles.isNotEmpty;
    return _formKey.currentState?.validate() == true &&
        hasAttachment &&
        _selectedDate != null &&
        _selectedCategory.isNotEmpty &&
        _selectedFinanceUserId != null;
  }

  // =============================================
  // UI HELPER METHODS
  // =============================================

  double _getResponsiveFontSize(BuildContext context, double baseFontSize) {
    double screenWidth = MediaQuery.of(context).size.width;
    double scale = screenWidth / 375;
    return baseFontSize * scale.clamp(0.85, 1.15);
  }

  double _getResponsivePadding(BuildContext context, double basePadding) {
    double screenWidth = MediaQuery.of(context).size.width;
    double scale = screenWidth / 375;
    return basePadding * scale.clamp(0.85, 1.1);
  }

  InputDecoration _buildModernInputDecoration({
    required String labelText,
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    bool alignLabelWithHint = false,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      alignLabelWithHint: alignLabelWithHint,
      filled: true,
      fillColor: const Color(0xFFF9FCFF),
      contentPadding: EdgeInsets.symmetric(
        horizontal: _getResponsivePadding(context, 20),
        vertical: _getResponsivePadding(context, 16),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFD8E9FA), width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFD8E9FA), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFF1769AA), width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.red[400]!, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.red[400]!, width: 2),
      ),
      labelStyle: TextStyle(
        color: Colors.grey[600],
        fontSize: _getResponsiveFontSize(context, 14),
        fontWeight: FontWeight.w500,
      ),
      hintStyle: TextStyle(
        color: Colors.grey[400],
        fontSize: _getResponsiveFontSize(context, 14),
      ),
      errorStyle: TextStyle(
        color: Colors.red[600],
        fontSize: _getResponsiveFontSize(context, 12),
        fontWeight: FontWeight.w500,
      ),
    );
  }

  // =============================================
  // UI COMPONENTS
  // =============================================

  Widget _buildCategoryDropdown() {
    if (_isLoadingCategories) {
      return Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.grey[100],
        ),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_categories.isEmpty) {
      return Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.grey[100],
          border: Border.all(color: Colors.red[300]!),
        ),
        child: Center(
          child: Text(
            'Gagal memuat kategori',
            style: TextStyle(color: Colors.red[600]),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: DropdownButtonFormField<String>(
        isExpanded: true,
        value: _selectedCategory.isEmpty ? null : _selectedCategory,
        decoration: _buildModernInputDecoration(
          labelText: 'Kategori',
          prefixIcon: Icon(
            Icons.category_outlined,
            color: Colors.grey[600],
            size: 20,
          ),
        ),
        items: _categories.map((ReimbursementCategory category) {
          return DropdownMenuItem<String>(
            value: category.name,
            child: Text(
              category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _getResponsiveFontSize(context, 14),
                fontWeight: FontWeight.w500,
              ),
            ),
          );
        }).toList(),
        onChanged: (String? newValue) {
          setState(() {
            _selectedCategory = newValue ?? '';
          });
        },
        validator: (value) {
          if (value == null || value.isEmpty) {
            return 'Pilih kategori';
          }
          return null;
        },
        dropdownColor: Colors.white,
        borderRadius: BorderRadius.circular(16),
        icon: Icon(Icons.keyboard_arrow_down_rounded, color: Colors.grey[600]),
      ),
    );
  }

  Widget _buildExistingAttachments() {
    if (_isLoadingExistingAttachments) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_existingAttachments.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Lampiran Sebelumnya',
          style: TextStyle(
            fontSize: _getResponsiveFontSize(context, 13),
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
          ),
        ),
        const SizedBox(height: 8),
        ..._existingAttachments.map((attachment) {
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey[300]!),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
            ),
            child: Row(
              children: [
                Icon(
                  attachment.isImage
                      ? Icons.image_outlined
                      : Icons.picture_as_pdf_outlined,
                  color: Colors.grey[500],
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    attachment.fileName,
                    style: TextStyle(
                      fontSize: _getResponsiveFontSize(context, 13),
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: Colors.redAccent,
                  ),
                  onPressed: () => _removeExistingAttachment(attachment),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildFilePreview() {
    if (_selectedFiles.isEmpty) {
      return GestureDetector(
        onTap: () => _showFileSourceOptions(context),
        child: Container(
          margin: EdgeInsets.only(bottom: _getResponsivePadding(context, 16)),
          height: 120,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey[300]!, width: 2),
            borderRadius: BorderRadius.circular(16),
            color: Colors.white,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.upload_file_outlined,
                  size: 28,
                  color: Colors.grey[500],
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Belum ada file dipilih',
                style: TextStyle(
                  color: Colors.grey[600],
                  fontSize: _getResponsiveFontSize(context, 13),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...List.generate(_selectedFiles.length, (index) {
          final file = _selectedFiles[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.green[300]!, width: 1.5),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: file.isImage ? Colors.grey[100] : Colors.red[50],
                  ),
                  child: file.isImage
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            file.bytes,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.image,
                              color: Colors.grey[400],
                              size: 28,
                            ),
                          ),
                        )
                      : Icon(
                          file.extension == 'pdf'
                              ? Icons.picture_as_pdf
                              : Icons.insert_drive_file,
                          color: file.extension == 'pdf'
                              ? Colors.red[600]
                              : Colors.blue[600],
                          size: 28,
                        ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.fileName,
                          style: TextStyle(
                            fontSize: _getResponsiveFontSize(context, 12),
                            fontWeight: FontWeight.w500,
                            color: Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.green[50],
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                file.extension.toUpperCase(),
                                style: TextStyle(
                                  fontSize: _getResponsiveFontSize(context, 10),
                                  color: Colors.green[700],
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${file.sizeMb.toStringAsFixed(1)} MB',
                              style: TextStyle(
                                fontSize: _getResponsiveFontSize(context, 11),
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: Colors.red[400], size: 18),
                  onPressed: () => _removeFile(index),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          );
        }),
        if (_selectedFiles.length < 5)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _showFileSourceOptions(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                'Tambah File (${_selectedFiles.length}/5)',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1769AA),
                side: const BorderSide(color: Color(0xFF1769AA)),
                padding: EdgeInsets.symmetric(
                  vertical: _getResponsivePadding(context, 12),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        SizedBox(height: _getResponsivePadding(context, 8)),
      ],
    );
  }

  void _showFileSourceOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.camera_alt),
                title: Text('Ambil dari Kamera'),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromCamera();
                },
              ),
              ListTile(
                leading: Icon(Icons.photo_library),
                title: Text('Pilih dari Galeri'),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromGallery();
                },
              ),
              ListTile(
                leading: Icon(Icons.insert_drive_file),
                title: Text('Pilih dari File'),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromFiles();
                },
              ),
              SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // =============================================
  // MAIN BUILD METHOD
  // =============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F9FF),
      appBar: AppBar(
        title: Text(
          _isEditMode ? 'Edit & Ajukan Ulang' : 'Ajukan Reimbursement',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF142A44),
            letterSpacing: 0.3,
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF4FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: const Color(0xFF1769AA),
              size: 16,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(_getResponsivePadding(context, 20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isEditMode &&
                  (widget.existingItem!.reviewNotes?.trim().isNotEmpty ??
                      false)) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFDBA74)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline,
                        color: Color(0xFFB45309),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Alasan Revisi dari HRD',
                              style: TextStyle(
                                fontSize: _getResponsiveFontSize(context, 13),
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF9A3412),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.existingItem!.reviewNotes!.trim(),
                              style: TextStyle(
                                fontSize: _getResponsiveFontSize(context, 13),
                                color: const Color(0xFF9A3412),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: _getResponsivePadding(context, 16)),
              ],
              Container(
                padding: EdgeInsets.all(_getResponsivePadding(context, 20)),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFD8E9FA)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 10,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title Field
                    const Row(
                      children: [
                        Icon(
                          Icons.edit_document,
                          color: Color(0xFF1769AA),
                          size: 22,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Detail pengajuan',
                            style: TextStyle(
                              color: Color(0xFF142A44),
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Lengkapi informasi pengeluaran sebelum mengajukan klaim.',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.02),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextFormField(
                        controller: _judulController,
                        decoration: _buildModernInputDecoration(
                          labelText: 'Judul Pengajuan',
                          hintText: 'Contoh: Biaya transportasi ke klien',
                          prefixIcon: Icon(
                            Icons.title_outlined,
                            color: Colors.grey[600],
                            size: 20,
                          ),
                        ),
                        validator: _validateJudul,
                        style: TextStyle(
                          fontSize: _getResponsiveFontSize(context, 14),
                          fontWeight: FontWeight.w500,
                        ),
                        onChanged: (value) => setState(() {}),
                      ),
                    ),
                    SizedBox(height: _getResponsivePadding(context, 16)),

                    // Category Dropdown
                    _buildCategoryDropdown(),
                    SizedBox(height: _getResponsivePadding(context, 16)),

                    // Amount Field
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.02),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextFormField(
                        controller: _jumlahController,
                        decoration: _buildModernInputDecoration(
                          labelText: 'Jumlah (Rp)',
                          hintText: 'Masukkan nominal',
                          prefixIcon: Icon(
                            Icons.payments_outlined,
                            color: Colors.grey[600],
                            size: 20,
                          ),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          NumberInputFormatter(),
                        ],
                        validator: _validateJumlah,
                        style: TextStyle(
                          fontSize: _getResponsiveFontSize(context, 14),
                          fontWeight: FontWeight.w500,
                        ),
                        onChanged: (value) => setState(() {}),
                      ),
                    ),
                    SizedBox(height: _getResponsivePadding(context, 16)),

                    // Date Field
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.02),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextFormField(
                        controller: _tanggalController,
                        decoration: _buildModernInputDecoration(
                          labelText: 'Tanggal Pengeluaran',
                          prefixIcon: Icon(
                            Icons.event_outlined,
                            color: Colors.grey[600],
                            size: 20,
                          ),
                          suffixIcon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Colors.grey[600],
                          ),
                        ),
                        readOnly: true,
                        onTap: _selectDate,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Pilih tanggal pengeluaran';
                          }
                          return null;
                        },
                        style: TextStyle(
                          fontSize: _getResponsiveFontSize(context, 14),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    SizedBox(height: _getResponsivePadding(context, 16)),

                    // Description Field
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.02),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextFormField(
                        controller: _keteranganController,
                        decoration: _buildModernInputDecoration(
                          labelText: 'Keterangan (Opsional)',
                          hintText: 'Tambahkan keterangan jika perlu',
                          alignLabelWithHint: true,
                          prefixIcon: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Icon(
                              Icons.notes_outlined,
                              color: Colors.grey[600],
                              size: 20,
                            ),
                          ),
                        ),
                        maxLines: 3,
                        maxLength: 500,
                        style: TextStyle(
                          fontSize: _getResponsiveFontSize(context, 14),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    SizedBox(height: _getResponsivePadding(context, 16)),

                    // Finance Target Dropdown
                    _buildFinanceTargetDropdown(),
                    SizedBox(height: _getResponsivePadding(context, 24)),

                    // File Upload Section
                    Container(
                      padding: EdgeInsets.all(
                        _getResponsivePadding(context, 16),
                      ),
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey[200]!),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.upload_file_outlined,
                                color: const Color(0xFF1769AA),
                                size: 20,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Bukti Pembayaran',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: _getResponsiveFontSize(context, 16),
                                  color: const Color(0xFF1E293B),
                                ),
                              ),
                              Container(
                                margin: EdgeInsets.only(left: 8),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.red[100],
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Wajib',
                                  style: TextStyle(
                                    fontSize: _getResponsiveFontSize(
                                      context,
                                      10,
                                    ),
                                    fontWeight: FontWeight.w600,
                                    color: Colors.red[700],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 8),

                          Container(
                            padding: EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.blue[50],
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.blue[200]!),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 16,
                                  color: Colors.blue[600],
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Format yang didukung: JPG, PNG, PDF (Maks 10MB)',
                                    style: TextStyle(
                                      fontSize: _getResponsiveFontSize(
                                        context,
                                        12,
                                      ),
                                      color: Colors.blue[700],
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          SizedBox(height: _getResponsivePadding(context, 16)),

                          if (_isEditMode) ...[
                            _buildExistingAttachments(),
                            SizedBox(
                              height: _getResponsivePadding(context, 16),
                            ),
                          ],

                          _buildFilePreview(),

                          // Text(
                          //   'Pilih sumber file:',
                          //   style: TextStyle(
                          //     fontSize: _getResponsiveFontSize(context, 14),
                          //     fontWeight: FontWeight.w600,
                          //     color: Colors.grey[700],
                          //   ),
                          // ),
                          // SizedBox(height: 12),

                          // Row(
                          //   children: [
                          //     Expanded(
                          //       child: _buildUploadOptionButton(
                          //         icon: Icons.camera_alt_outlined,
                          //         label: 'Kamera',
                          //         subtitle: 'Ambil Foto',
                          //         color: Colors.green,
                          //         onTap: _pickFromCamera,
                          //       ),
                          //     ),
                          //     SizedBox(width: 8),
                          //     Expanded(
                          //       child: _buildUploadOptionButton(
                          //         icon: Icons.photo_library_outlined,
                          //         label: 'Galeri',
                          //         subtitle: 'Pilih Foto',
                          //         color: Colors.blue,
                          //         onTap: _pickFromGallery,
                          //       ),
                          //     ),
                          //     SizedBox(width: 8),
                          //     Expanded(
                          //       child: _buildUploadOptionButton(
                          //         icon: Icons.folder_outlined,
                          //         label: 'File',
                          //         subtitle: 'PDF & Foto',
                          //         color: Colors.orange,
                          //         onTap: _pickFromFiles,
                          //       ),
                          //     ),
                          //   ],
                          // ),
                          // SizedBox(height: 16),
                        ],
                      ),
                    ),
                    SizedBox(height: _getResponsivePadding(context, 32)),

                    // Submit Button
                    Container(
                      width: double.infinity,
                      height: 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: LinearGradient(
                          colors: _isSubmitting || !_isFormValid()
                              ? [Colors.grey[300]!, Colors.grey[400]!]
                              : [
                                  const Color(0xFF1769AA),
                                  const Color(0xFF12588F),
                                ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: _isSubmitting || !_isFormValid()
                            ? []
                            : [
                                BoxShadow(
                                  color: const Color(
                                    0xFF1769AA,
                                  ).withOpacity(0.3),
                                  blurRadius: 12,
                                  offset: Offset(0, 6),
                                ),
                              ],
                      ),
                      child: ElevatedButton(
                        onPressed: _isSubmitting || !_isFormValid()
                            ? null
                            : _submitForm,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _isSubmitting
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Colors.white,
                                      ),
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Text(
                                    'Mengirim...',
                                    style: TextStyle(
                                      fontSize: _getResponsiveFontSize(
                                        context,
                                        16,
                                      ),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.send_rounded, size: 20),
                                  SizedBox(width: 8),
                                  Text(
                                    _isEditMode
                                        ? 'Ajukan Ulang'
                                        : 'Ajukan Reimbursement',
                                    style: TextStyle(
                                      fontSize: _getResponsiveFontSize(
                                        context,
                                        16,
                                      ),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: _getResponsivePadding(context, 20)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _judulController.dispose();
    _jumlahController.dispose();
    _tanggalController.dispose();
    _keteranganController.dispose();
    super.dispose();
  }
}

// =============================================
// HELPER CLASSES
// =============================================

class NumberInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue.copyWith(text: '');
    }

    String cleanedText = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanedText.isEmpty) {
      return newValue.copyWith(text: '');
    }

    final formatter = NumberFormat("#,###");
    String formattedText = formatter.format(int.parse(cleanedText));

    return TextEditingValue(
      text: formattedText,
      selection: TextSelection.collapsed(offset: formattedText.length),
    );
  }
}

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

class SelectedReimbursementFile {
  final Uint8List bytes;
  final String fileName;
  final String extension;

  const SelectedReimbursementFile({
    required this.bytes,
    required this.fileName,
    required this.extension,
  });

  int get size => bytes.length;

  bool get isImage =>
      extension == 'jpg' || extension == 'jpeg' || extension == 'png';

  String get mimeType {
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'pdf':
        return 'application/pdf';
      default:
        return 'application/octet-stream';
    }
  }
}
