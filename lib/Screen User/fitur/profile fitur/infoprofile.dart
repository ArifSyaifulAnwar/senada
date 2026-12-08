// ignore_for_file: library_private_types_in_public_api, use_build_context_synchronously, deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:absensikaryawan/Screen%20User/fitur/profile%20fitur/edit_profile_screen.dart';
import 'package:absensikaryawan/Services/config.dart';
import 'package:absensikaryawan/Services/filecategory.dart';
import 'package:absensikaryawan/Services/fileuserresponse.dart';
import 'package:absensikaryawan/Services/profile.dart';
import 'package:absensikaryawan/Services/token_service.dart';
import 'package:absensikaryawan/Screen%20User/Screen%20HRD/hrd_employee_service.dart';
import 'package:absensikaryawan/Screen%20admin/service/web_preview.dart';
import 'package:absensikaryawan/models/employee_models.dart';
import 'package:absensikaryawan/utils/web_file_download.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:permission_handler/permission_handler.dart';

// ── helper ──────────────────────────────────────────────────────────

class InfoProfileScreen extends StatefulWidget {
  final int initialTabIndex;
  const InfoProfileScreen({super.key, this.initialTabIndex = 0});

  @override
  _InfoProfileScreenState createState() => _InfoProfileScreenState();
}

class _InfoProfileScreenState extends State<InfoProfileScreen>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;

  bool _isLoading = true;
  String? _accessToken;
  ProfileDisplay? _profileDisplay;
  String employeeID = '';
  String barcode = '';
  String companyName = '';
  String branch = '';
  String organization = '';
  String jobPosition = '';
  String jobLevel = '';
  String employmentStatus = '';
  String joinDate = '';
  String endContractDate = '';
  int workingPeriodYear = 0;
  int workingPeriodMonth = 0;
  int workingPeriodDay = 0;
  String grade = '';
  String className = '';
  String approvalLine = '';
  String manager = '';
  List<FileUserResponse> _userFiles = [];
  bool _isLoadingFiles = false;
  String? _userFilesError;
  bool _hasHRDFileAccess = false;
  bool _isCheckingHRDAccess = true;
  bool _isLoadingHRDFiles = false;
  List<FileUserAdminResponse> _hrdAllFiles = [];
  String _hrdSearchQuery = '';
  String _hrdSelectedCategory = 'Semua';
  // Daftar karyawan (untuk picker "Upload untuk karyawan" + resolve email
  // pemilik file saat edit/hapus) — di-load sekali & malas (lazy), hanya
  // ketika tab "File Karyawan" pertama kali dipakai untuk aksi CRUD.
  List<EmployeeApiData> _hrdEmployeesForPicker = [];
  bool _isLoadingHRDEmployeePicker = false;
  int _selectedTabIndex = 0;
  late final ScrollController _tabScrollController;
  // final List<String> _tabs = ["Personal", "Profesional", "Dokumen"];
  List<String> get _tabs {
    if (_isCheckingHRDAccess) {
      return ["Personal", "Profesional", "Dokumen"];
    }
    return _hasHRDFileAccess
        ? ["Personal", "Profesional", "Dokumen", "File Karyawan"]
        : ["Personal", "Profesional", "Dokumen"];
  }

  String _searchQuery = '';
  String _sortBy = 'newest';
  List<FileCategory> _categories = [];
  FileCategory? _selectedCategoryFile;
  TextEditingController categoryController = TextEditingController();
  Uint8List? fileBytes;
  String? mimeType;

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex;
    _tabScrollController = ScrollController(
      initialScrollOffset: _selectedTabIndex >= 2 ? 150 : 0,
    );
    _initProfile();
    _checkHRDFileAccess();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
    _controller.forward();
  }

  Future<void> _checkHRDFileAccess() async {
    if (!mounted) return;
    setState(() => _isCheckingHRDAccess = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final requestUserId = prefs.getString('UserID') ?? '';

      if (requestUserId.isEmpty) {
        _safeSetState(() {
          _hasHRDFileAccess = false;
          _isCheckingHRDAccess = false;
        });
        return;
      }

      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/getAllHRD',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'RequestUserId': requestUserId}),
      );

      if (response.statusCode == 200) {
        final body = json.decode(response.body);
        final data = body['Data'] ?? {};
        final bool denied = data['AccessDenied'] ?? false;
        final List<dynamic> filesJson = data['Files'] ?? [];

        _safeSetState(() {
          _hasHRDFileAccess = !denied;
          _hrdAllFiles = filesJson
              .map((e) => FileUserAdminResponse.fromJson(e))
              .toList();
        });
      } else {
        _safeSetState(() => _hasHRDFileAccess = false);
      }
    } catch (_) {
      _safeSetState(() => _hasHRDFileAccess = false);
    } finally {
      _safeSetState(() => _isCheckingHRDAccess = false);
    }
  }

  Future<void> _reloadHRDAllFiles() async {
    if (!mounted) return;
    setState(() => _isLoadingHRDFiles = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final requestUserId = prefs.getString('UserID') ?? '';

      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/getAllHRD',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'RequestUserId': requestUserId}),
      );

      if (response.statusCode == 200) {
        final body = json.decode(response.body);
        final data = body['Data'] ?? {};
        final List<dynamic> filesJson = data['Files'] ?? [];
        _safeSetState(() {
          _hrdAllFiles = filesJson
              .map((e) => FileUserAdminResponse.fromJson(e))
              .toList();
        });
      }
    } catch (_) {
    } finally {
      _safeSetState(() => _isLoadingHRDFiles = false);
    }
  }

  Future<void> _ensureHRDEmployeePickerLoaded() async {
    if (_hrdEmployeesForPicker.isNotEmpty || _isLoadingHRDEmployeePicker) {
      return;
    }
    _safeSetState(() => _isLoadingHRDEmployeePicker = true);
    try {
      // Sengaja TIDAK filter status: file bisa saja milik karyawan yang
      // sedang Cuti/Non-Aktif — kalau difilter 'Aktif', resolve email untuk
      // edit/hapus file mereka akan gagal ("Email pemilik tidak ditemukan").
      final res = await HrdEmployeeService.getEmployeeList(pageSize: 1000);
      if (res.success && res.data != null) {
        _safeSetState(() => _hrdEmployeesForPicker = res.data!.data);
      }
    } catch (_) {
    } finally {
      _safeSetState(() => _isLoadingHRDEmployeePicker = false);
    }
  }

  /// Cari email pemilik file dari userId-nya — dipakai saat edit/hapus file
  /// karyawan lain, karena endpoint file/update & file/delete mewajibkan
  /// UserId+Mail pemilik file yang benar (validasi kepemilikan di backend).
  String? _resolveEmployeeMail(String userId) {
    for (final e in _hrdEmployeesForPicker) {
      if (e.userId == userId) return e.email;
    }
    return null;
  }

  // Upload dokumen baru untuk salah satu karyawan (bukan diri sendiri) —
  // pilih karyawan dulu, baru pilih file-nya.
  Future<void> _startUploadForEmployee() async {
    await _ensureHRDEmployeePickerLoaded();
    if (!mounted) return;

    final picked = await showDialog<EmployeeApiData>(
      context: context,
      builder: (_) => _EmployeePickerDialog(
        employees: _hrdEmployeesForPicker,
        loading: _isLoadingHRDEmployeePicker,
      ),
    );
    if (picked == null || !mounted) return;

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || !mounted) return;

      final name = result.files.single.name;
      final fb = result.files.single.bytes;
      if (fb == null || fb.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File tidak dapat dibaca. Silakan pilih ulang.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      final mime = lookupMimeType(name);

      await _showUploadDialog(
        picked.userId,
        picked.email,
        name,
        fb,
        mime,
        onSuccess: _reloadHRDAllFiles,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _confirmDeleteHRDFile(FileUserAdminResponse f) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hapus Dokumen'),
        content: Text(
          'Hapus dokumen "${f.name}" milik ${f.employeeName}? Tindakan ini tidak dapat dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _ensureHRDEmployeePickerLoaded();
    if (!mounted) return;
    final mail = _resolveEmployeeMail(f.userId);
    if (mail == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Email pemilik file tidak ditemukan.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Menghapus file...'),
          ],
        ),
      ),
    );
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/delete',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'Id': f.id, 'UserId': f.userId, 'Mail': mail}),
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File berhasil dihapus'),
            backgroundColor: Colors.green,
          ),
        );
        await _reloadHRDAllFiles();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menghapus: ${response.body}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // Edit metadata (kategori/deskripsi) dokumen karyawan, dengan opsi ganti
  // file. Kalau file tidak diganti, file lama didownload lalu dikirim ulang
  // apa adanya — supaya aman berapa pun cara udp_file_user_update_by_id
  // menangani parameter file yang kosong.
  Future<void> _startEditHRDFile(FileUserAdminResponse f) async {
    // Ambil daftar karyawan (untuk resolve email) di LATAR BELAKANG — tidak
    // di-await di sini supaya dialog Edit langsung muncul tanpa nunggu.
    // Baru dipakai nanti saat tombol "Simpan" ditekan.
    unawaited(_ensureHRDEmployeePickerLoaded());

    final descCtrl = TextEditingController(text: f.description);
    // BUG lama: kalau kategori file ini sudah tidak ada di daftar kategori
    // aktif, fallback-nya diam-diam pindah ke "kategori pertama" di daftar —
    // begitu tombol Simpan ditekan tanpa sadar, kategori dokumen berubah
    // jadi sesuatu yang sama sekali tidak berkaitan. Sama persis bug yang
    // sudah diperbaiki di hrd_employee_form.dart — pertahankan nama
    // kategori aslinya (disisipkan ke pilihan dropdown supaya tetap valid
    // dipilih, bukan langsung diganti begitu saja).
    final uploadCats = _categories.where((c) => c.name != 'Semua').toList();
    final matches = uploadCats.where((c) => c.name == f.fileCategory);
    final matchedCat = matches.isEmpty ? null : matches.first;
    FileCategory? selCat =
        matchedCat ?? FileCategory(id: 0, name: f.fileCategory);
    final editCatOptions = matchedCat != null
        ? uploadCats
        : [selCat, ...uploadCats];

    Uint8List? newFileBytes;
    String? newFileName;
    String? newMimeType;

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setDS) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.edit, color: Color(0xFF1769AA)),
              const SizedBox(width: 8),
              const Expanded(child: Text('Edit Dokumen')),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context, false),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${f.employeeName} • ${f.jobPosition}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF1769AA),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () async {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.any,
                      withData: true,
                    );
                    if (result == null) return;
                    final name = result.files.single.name;
                    final bytes = result.files.single.bytes;
                    if (bytes == null || bytes.isEmpty) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'File tidak dapat dibaca. Silakan pilih ulang.',
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                      return;
                    }
                    setDS(() {
                      newFileBytes = bytes;
                      newFileName = name;
                      newMimeType = lookupMimeType(name);
                    });
                  },
                  icon: const Icon(Icons.attach_file, size: 18),
                  label: Text(
                    newFileName ?? 'Ganti File (opsional, kosongkan = tetap)',
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Kategori',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<FileCategory>(
                      value: selCat,
                      isExpanded: true,
                      items: editCatOptions
                          .map(
                            (c) =>
                                DropdownMenuItem(value: c, child: Text(c.name)),
                          )
                          .toList(),
                      onChanged: (v) => setDS(() => selCat = v),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Deskripsi',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: selCat == null
                  ? null
                  : () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1769AA),
                foregroundColor: Colors.white,
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Menyimpan perubahan...'),
          ],
        ),
      ),
    );

    // Pastikan daftar karyawan (untuk resolve email pemilik file) sudah
    // ter-load — biasanya sudah selesai di latar belakang selama user isi
    // form, jadi baris ini normalnya langsung lanjut tanpa jeda.
    await _ensureHRDEmployeePickerLoaded();
    final mail = _resolveEmployeeMail(f.userId);
    if (mail == null) {
      if (mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Email pemilik file tidak ditemukan.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    try {
      // udp_file_user_update_by_id memakai ISNULL(@filecontent, filecontent)
      // / ISNULL(@filetype, filetype) — kirim null kalau file tidak diganti,
      // SP otomatis pertahankan file lama. Tidak perlu download+upload ulang
      // isi file yang sama.
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/update',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'Id': f.id,
          'UserId': f.userId,
          'Mail': mail,
          'Name': newFileName ?? f.name,
          'FileCategory': selCat!.name,
          'Description': descCtrl.text,
          'FileContent': newFileBytes != null
              ? base64Encode(newFileBytes!)
              : null,
          'FileType': newFileBytes != null ? newMimeType : null,
        }),
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dokumen berhasil diperbarui'),
            backgroundColor: Colors.green,
          ),
        );
        await _reloadHRDAllFiles();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memperbarui: ${response.body}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<Uint8List> _downloadHRDFileContent(int fileId) async {
    final prefs = await SharedPreferences.getInstance();
    final requestUserId = prefs.getString('UserID') ?? '';

    final response = await _makeAuthenticatedRequest(
      url: '$baseURL/api/asn/file/downloadAdminHRD',
      headers: {'Content-Type': 'application/json'},
      body: json.encode({'RequestUserId': requestUserId, 'FileId': fileId}),
    );

    if (response.statusCode == 200) return response.bodyBytes;
    throw Exception('Gagal mengunduh file: ${response.statusCode}');
  }

  /// Nama file saat dibuka/diunduh: {NamaKaryawan}_{KategoriFile}.{ekstensi}
  /// — supaya jelas ini file siapa & jenisnya apa (CV, KTP, dll), bukan
  /// cuma id angka + nama file asli yang belum tentu deskriptif.
  String _buildHRDFileDisplayName(FileUserAdminResponse file) {
    String sanitize(String s) =>
        s.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');

    final namePart = sanitize(file.employeeName);
    final catPart = sanitize(file.fileCategory);
    final dotIndex = file.name.lastIndexOf('.');
    final ext = dotIndex >= 0 ? file.name.substring(dotIndex) : '';

    final parts = [namePart, catPart].where((p) => p.isNotEmpty).join('_');
    return (parts.isEmpty ? 'Dokumen' : parts) + ext;
  }

  Future<void> _openHRDFile(FileUserAdminResponse file) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Memuat file...'),
          ],
        ),
      ),
    );
    try {
      final bytes = await _downloadHRDFileContent(file.id);
      if (mounted) Navigator.pop(context);

      if (file.fileType.startsWith('image/')) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (_) => Dialog(
            backgroundColor: Colors.black87,
            child: InteractiveViewer(
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        );
        return;
      }

      final safeName = _buildHRDFileDisplayName(file);

      if (kIsWeb) {
        // Buka di tab baru (viewer bawaan browser) — BUKAN unduh langsung.
        openBytesInBrowser(
          bytes,
          safeName,
          file.fileType.isEmpty ? 'application/octet-stream' : file.fileType,
        );
      } else {
        final dir = await getTemporaryDirectory();
        final f = File('${dir.path}/$safeName');
        await f.writeAsBytes(bytes);
        final result = await OpenFile.open(f.path);
        if (result.type != ResultType.done && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Tidak ada aplikasi untuk membuka file ini.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membuka file: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // Unduh eksplisit ke perangkat — beda dengan "Lihat" (_openHRDFile) yang
  // cuma preview/buka sementara. Web: trigger save-as lewat browser.
  // Mobile: simpan permanen ke folder dokumen aplikasi.
  Future<void> _downloadHRDFile(FileUserAdminResponse file) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Mengunduh file...'),
          ],
        ),
      ),
    );
    try {
      final bytes = await _downloadHRDFileContent(file.id);
      if (mounted) Navigator.pop(context);
      if (!mounted) return;

      final safeName = _buildHRDFileDisplayName(file);

      if (kIsWeb) {
        downloadFileWeb(safeName, bytes);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File sedang diunduh.'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final f = File('${dir.path}/$safeName');
        await f.writeAsBytes(bytes, flush: true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('File tersimpan: ${f.path}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengunduh file: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  List<FileUserAdminResponse> get _filteredHRDFiles {
    return _hrdAllFiles.where((f) {
      final q = _hrdSearchQuery.toLowerCase();
      final matchSearch =
          q.isEmpty ||
          f.name.toLowerCase().contains(q) ||
          f.employeeName.toLowerCase().contains(q) ||
          f.fileCategory.toLowerCase().contains(q);
      final matchCat =
          _hrdSelectedCategory == 'Semua' ||
          f.fileCategory == _hrdSelectedCategory;
      return matchSearch && matchCat;
    }).toList();
  }

  List<String> get _hrdCategories {
    final set = <String>{'Semua'};
    for (final f in _hrdAllFiles) {
      if (f.fileCategory.isNotEmpty) set.add(f.fileCategory);
    }
    return set.toList();
  }

  // ─── semua method API tidak berubah ──────────────────────────────
  Future<void> _loadCategories() async {
    try {
      if (_accessToken == null) await _getToken();
      final response = await http.post(
        Uri.parse('$baseURL/api/asn/file/category/all'),
        headers: {
          'Authorization': 'Bearer $_accessToken',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        setState(() {
          _categories = [
            FileCategory(id: 0, name: 'Semua'),
            ...data.map((item) => FileCategory.fromJson(item)),
          ];
          _selectedCategoryFile = _categories[0];
        });
      } else if (response.statusCode == 401) {
        await _refreshTokenAndRetry();
        await _loadCategories();
      } else {
        setState(() {
          _categories = [
            FileCategory(id: 0, name: 'Semua'),
            FileCategory(id: 6, name: 'Lainnya'),
          ];
          _selectedCategoryFile = _categories[0];
        });
      }
    } catch (e) {
      setState(() {
        _categories = [
          FileCategory(id: 0, name: 'Semua'),
          FileCategory(id: 6, name: 'Lainnya'),
        ];
        _selectedCategoryFile = _categories[0];
      });
    }
  }

  Future<void> _getToken() async {
    _accessToken = await TokenService.getToken();
  }

  Future<void> _refreshTokenAndRetry() async {
    await _getToken();
    if (_accessToken == null) throw Exception('Failed to refresh token');
  }

  Future<http.Response> _makeAuthenticatedRequest({
    required String url,
    required Map<String, String> headers,
    String? body,
    String method = 'POST',
  }) async {
    if (_accessToken == null) {
      await _getToken();
      if (_accessToken == null) {
        throw Exception('Unable to obtain access token');
      }
    }
    final authHeaders = {...headers, 'Authorization': 'Bearer $_accessToken'};
    http.Response response;
    try {
      response = method.toUpperCase() == 'POST'
          ? await http.post(Uri.parse(url), headers: authHeaders, body: body)
          : await http.get(Uri.parse(url), headers: authHeaders);
      if (response.statusCode == 401) {
        await _refreshTokenAndRetry();
        authHeaders['Authorization'] = 'Bearer $_accessToken';
        response = method.toUpperCase() == 'POST'
            ? await http.post(Uri.parse(url), headers: authHeaders, body: body)
            : await http.get(Uri.parse(url), headers: authHeaders);
      }
      return response;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _initProfile() async {
    try {
      await _getToken();
      if (_accessToken != null && mounted) {
        await Future.wait([
          _loadProfileData(),
          _loadProfileProfessional(),
          _loadUserFiles(),
          _loadCategories(),
        ]);
      }
      _safeSetState(() => _isLoading = false);
    } catch (_) {
      _safeSetState(() => _isLoading = false);
    }
  }

  void _safeSetState(VoidCallback cb) {
    if (mounted) setState(cb);
  }

  String _formatDate(String s) {
    if (s.isEmpty) return '';
    try {
      return DateFormat('dd MMMM yyyy', 'id_ID').format(DateTime.parse(s));
    } catch (_) {
      return s;
    }
  }

  Map<String, int> _calculateWorkingPeriod(String joinDateStr) {
    if (joinDateStr.isEmpty) return {'years': 0, 'months': 0, 'days': 0};
    try {
      final jd = DateTime.parse(joinDateStr);
      final now = DateTime.now();
      int years = now.year - jd.year;
      int months = now.month - jd.month;
      int days = now.day - jd.day;
      if (days < 0) {
        months--;
        days += DateTime(now.year, now.month, 0).day;
      }
      if (months < 0) {
        years--;
        months += 12;
      }
      return {'years': years, 'months': months, 'days': days};
    } catch (_) {
      return {'years': 0, 'months': 0, 'days': 0};
    }
  }

  Future<void> _loadProfileData() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    if (userId == null || userId.isEmpty) {
      _safeSetState(() => _isLoading = false);
      return;
    }
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/getDataUser',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({'UserId': userId}),
      );
      if (!mounted) return;
      if (response.statusCode == 200) {
        final rj = json.decode(response.body);
        if (rj['data'] != null) {
          _safeSetState(() => _profileDisplay = ProfileDisplay.fromJson(rj));
        }
      }
    } catch (_) {}
  }

  Future<void> _loadProfileProfessional() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    if (userId == null || userId.isEmpty) return;
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/getCompanyInfo',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({'UserId': userId}),
      );
      if (!mounted) return;
      if (response.statusCode == 200) {
        final rj = json.decode(response.body);
        _safeSetState(() {
          employeeID = rj['EmployeeID'] ?? '';
          barcode = rj['Barcode'] ?? '';
          companyName = rj['CompanyName'] ?? '';
          branch = rj['Branch'] ?? '';
          organization = rj['Organization'] ?? '';
          jobPosition = rj['JobPosition'] ?? '';
          jobLevel = rj['JobLevel'] ?? '';
          employmentStatus = rj['EmploymentStatus'] ?? '';
          joinDate = rj['JoinDate'] ?? '';
          endContractDate = rj['EndContractDate'] ?? '';
          grade = rj['Grade'] ?? '';
          className = rj['Class'] ?? '';
          approvalLine = rj['ApprovalLine'] ?? '';
          manager = rj['Manager'] ?? '';
        });
      }
    } catch (_) {}
  }

  Future<void> _loadUserFiles() async {
    if (!mounted) return;
    _safeSetState(() {
      _isLoadingFiles = true;
      _userFilesError = null;
    });
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    final mail = prefs.getString('Email');
    if (userId == null || mail == null) {
      _safeSetState(() {
        _isLoadingFiles = false;
        _userFilesError =
            'Sesi pengguna tidak ditemukan. Silakan masuk kembali.';
      });
      return;
    }
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/get',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'UserId': userId, 'Mail': mail}),
      );
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        _safeSetState(() {
          _userFiles = data
              .map((item) => FileUserResponse.fromJson(item))
              .toList();
        });
      } else {
        _safeSetState(
          () => _userFilesError =
              'Dokumen belum dapat dimuat (${response.statusCode}).',
        );
      }
    } catch (_) {
      _safeSetState(
        () => _userFilesError = 'Koneksi bermasalah. Coba muat ulang dokumen.',
      );
    }
    _safeSetState(() => _isLoadingFiles = false);
  }

  Future<Uint8List> _getFileContent(int fileId) async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    final mail = prefs.getString('Email');
    if (userId == null || mail == null) throw Exception('User tidak ditemukan');
    final response = await _makeAuthenticatedRequest(
      url: '$baseURL/api/asn/file/download',
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/octet-stream',
      },
      body: json.encode({'Id': fileId, 'UserId': userId, 'Mail': mail}),
    );
    if (response.statusCode == 200) return response.bodyBytes;
    throw Exception('Gagal mengunduh file: ${response.statusCode}');
  }

  Future<void> _performUpload(
    String userId,
    String mail,
    String fileName,
    Uint8List fileBytes,
    String? mimeType,
    String category,
    String description, {
    Future<void> Function()? onSuccess,
  }) async {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            const Text('Mengupload file...'),
          ],
        ),
      ),
    );
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/upload',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'UserId': userId,
          'Name': fileName,
          'Mail': mail,
          'FileCategory': category,
          'Description': description,
          'FileContent': base64Encode(fileBytes),
          'FileType': mimeType,
        }),
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File berhasil diunggah'),
            backgroundColor: Colors.green,
          ),
        );
        await (onSuccess ?? _loadUserFiles)();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengupload: ${response.body}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteFile(int fileId) async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    final mail = prefs.getString('Email');
    if (userId == null || mail == null) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            const Text('Menghapus file...'),
          ],
        ),
      ),
    );
    try {
      final response = await _makeAuthenticatedRequest(
        url: '$baseURL/api/asn/file/delete',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'Id': fileId, 'UserId': userId, 'Mail': mail}),
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File berhasil dihapus'),
            backgroundColor: Colors.green,
          ),
        );
        await _loadUserFiles();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _previewFile(FileUserResponse file) async {
    if (!mounted) return;
    try {
      if (file.fileType.startsWith('image/')) {
        _showImagePreview(file);
        return;
      }
      await _openFileWithExternalApp(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error preview: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _openFileWithExternalApp(FileUserResponse file) async {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            const Text('Memuat file...'),
          ],
        ),
      ),
    );
    try {
      final bytes = await _getFileContent(file.id);
      if (mounted) Navigator.pop(context);
      if (Platform.isAndroid || Platform.isIOS) {
        await _openFileOnMobile(file, bytes);
      } else {
        await _openFileOnDesktop(file, bytes);
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membuka: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _openFileOnMobile(FileUserResponse file, Uint8List bytes) async {
    try {
      if (Platform.isAndroid) {
        var status = await Permission.storage.status;
        if (!status.isGranted) {
          status = await Permission.storage.request();
          if (!status.isGranted) {
            _showInternalFilePreview(file, bytes);
            return;
          }
        }
      }
      Directory? dir;
      if (Platform.isAndroid) {
        try {
          dir = await getExternalStorageDirectory();
        } catch (_) {
          dir = await getApplicationDocumentsDirectory();
        }
      } else {
        dir = await getApplicationDocumentsDirectory();
      }
      if (dir == null) throw Exception('Tidak dapat mengakses penyimpanan');
      final f = File('${dir.path}/${_createSafeFileName(file.name)}');
      await f.writeAsBytes(bytes);
      final result = await OpenFile.open(f.path);
      if (result.type != ResultType.done) _showInternalFilePreview(file, bytes);
    } catch (_) {
      _showInternalFilePreview(file, bytes);
    }
  }

  Future<void> _openFileOnDesktop(
    FileUserResponse file,
    Uint8List bytes,
  ) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/${_createSafeFileName(file.name)}');
      await f.writeAsBytes(bytes);
      final result = await OpenFile.open(f.path);
      if (result.type != ResultType.done) _showInternalFilePreview(file, bytes);
    } catch (_) {
      _showInternalFilePreview(file, bytes);
    }
  }

  String _createSafeFileName(String name) {
    final safe = name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final dot = safe.lastIndexOf('.');
    return dot != -1
        ? '${safe.substring(0, dot)}_$ts${safe.substring(dot)}'
        : '${safe}_$ts';
  }

  void _showInternalFilePreview(FileUserResponse file, Uint8List bytes) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.white,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
            maxWidth: MediaQuery.of(context).size.width * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFF1769AA),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    Icon(
                      _getFileIcon(file.fileType),
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        file.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _getFileIcon(file.fileType),
                        size: 60,
                        color: _getFileColor(file.fileType),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Preview Dokumen',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'File: ${file.name}',
                        style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ukuran: ${_formatFileSize(bytes.length)}',
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () async {
                              Navigator.pop(context);
                              await _downloadFile(file, bytes);
                            },
                            icon: const Icon(Icons.download),
                            label: const Text('Download'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1769AA),
                              foregroundColor: Colors.white,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _shareFile(file, bytes),
                            icon: const Icon(Icons.share),
                            label: const Text('Bagikan'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _downloadFile(FileUserResponse file, Uint8List bytes) async {
    try {
      Directory? dir;
      if (Platform.isAndroid) {
        dir = Directory('/storage/emulated/0/Download');
        if (!await dir.exists()) dir = await getExternalStorageDirectory();
      } else {
        dir = await getApplicationDocumentsDirectory();
      }
      if (dir != null) {
        final f = File('${dir.path}/${_createSafeFileName(file.name)}');
        await f.writeAsBytes(bytes);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Downloaded ke ${f.path}'),
              backgroundColor: Colors.green,
              action: SnackBarAction(
                label: 'Buka',
                textColor: Colors.white,
                onPressed: () => OpenFile.open(f.path),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal download: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _shareFile(FileUserResponse file, Uint8List bytes) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Fitur berbagi akan segera tersedia'),
        backgroundColor: Colors.orange,
      ),
    );
  }

  void _showImagePreview(FileUserResponse file) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black87,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
            maxWidth: MediaQuery.of(context).size.width * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                title: Text(
                  file.name,
                  style: const TextStyle(color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
                backgroundColor: Colors.transparent,
                elevation: 0,
                iconTheme: const IconThemeData(color: Colors.white),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.download, color: Colors.white),
                    onPressed: () async {
                      try {
                        final bytes = await _getFileContent(file.id);
                        await _downloadFile(file, bytes);
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Gagal download: $e'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
              Expanded(
                child: FutureBuilder<Uint8List>(
                  future: _getFileContent(file.id),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      );
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          'Error: ${snapshot.error}',
                          style: const TextStyle(color: Colors.white),
                        ),
                      );
                    }
                    if (!snapshot.hasData || snapshot.data!.isEmpty) {
                      return const Center(
                        child: Text(
                          'Data kosong',
                          style: TextStyle(color: Colors.white),
                        ),
                      );
                    }
                    return InteractiveViewer(
                      panEnabled: true,
                      minScale: 0.5,
                      maxScale: 4.0,
                      child: Image.memory(snapshot.data!, fit: BoxFit.contain),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _uploadFile(String source) async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID');
    final mail = prefs.getString('Email');
    if (userId == null || mail == null) return;

    try {
      Uint8List? bytes;
      String? fileName;
      String? mimeType;

      if (source == 'camera') {
        final photo = await ImagePicker().pickImage(source: ImageSource.camera);
        if (photo != null) {
          bytes = await photo.readAsBytes();
          fileName = photo.name;
          mimeType = 'image/jpeg';
        }
      } else if (source == 'gallery') {
        final image = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        if (image != null) {
          bytes = await image.readAsBytes();
          fileName = image.name;
          mimeType = lookupMimeType(image.path) ?? 'image/jpeg';
        }
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          withData: true,
        );
        if (result != null) {
          final name = result.files.single.name;
          final fb = result.files.single.bytes;
          final mime = lookupMimeType(name);
          if (fb != null && fb.isNotEmpty && mounted) {
            await _showUploadDialog(userId, mail, name, fb, mime);
          } else if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('File tidak dapat dibaca. Silakan pilih ulang.'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
      }
      if (bytes != null && fileName != null && mounted) {
        await _showUploadDialog(userId, mail, fileName, bytes, mimeType);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _showUploadDialog(
    String userId,
    String mail,
    String fileName,
    Uint8List fileBytes,
    String? mimeType, {
    Future<void> Function()? onSuccess,
  }) async {
    if (!mounted) return;
    final descCtrl = TextEditingController();
    FileCategory? selCat;
    final uploadCats = _categories.where((c) => c.name != 'Semua').toList();
    if (uploadCats.isNotEmpty) selCat = uploadCats.first;

    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setDS) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.cloud_upload, color: Color(0xFF1769AA)),
              const SizedBox(width: 8),
              const Expanded(child: Text('Upload Dokumen')),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _getFileIcon(mimeType),
                        color: _getFileColor(mimeType),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fileName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _formatFileSize(fileBytes.length),
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Kategori',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<FileCategory>(
                      value: selCat,
                      isExpanded: true,
                      items: uploadCats
                          .map(
                            (c) =>
                                DropdownMenuItem(value: c, child: Text(c.name)),
                          )
                          .toList(),
                      onChanged: (v) => setDS(() => selCat = v),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Deskripsi (Opsional)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(
                    hintText: 'Tambahkan deskripsi...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFF1769AA)),
                    ),
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: selCat == null
                  ? null
                  : () async {
                      Navigator.pop(context);
                      await _performUpload(
                        userId,
                        mail,
                        fileName,
                        fileBytes,
                        mimeType,
                        selCat!.name,
                        descCtrl.text,
                        onSuccess: onSuccess,
                      );
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1769AA),
                foregroundColor: Colors.white,
              ),
              child: const Text('Upload'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _tabScrollController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────
  // BUILD UTAMA
  // ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F9FF),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1769AA)),
                  strokeWidth: 3,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Memuat profil...',
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F9FF),
      appBar: AppBar(
        title: const Text(
          'Profil Saya',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF142A44),
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.white,
        leading: Container(
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF4FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios,
              color: Color(0xFF1769AA),
              size: 18,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ── Tab selector (sama untuk semua lebar layar) ──────
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF4FF),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: SingleChildScrollView(
                    controller: _tabScrollController,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(
                        _tabs.length,
                        (i) => _buildTabButton(_tabs[i], i),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // ── Konten ───────────────────────────────────────────
            Expanded(child: _buildTabContent()),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(String title, int index) {
    final isSel = _selectedTabIndex == index;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onTap: () {
          if (index == 2 && _selectedTabIndex != 2) _loadUserFiles();
          if (index == 3 && _selectedTabIndex != 3) _reloadHRDAllFiles();
          _safeSetState(() => _selectedTabIndex = index);
          _tabScrollController.animateTo(
            (index * 115.0).clamp(
              0,
              _tabScrollController.position.maxScrollExtent,
            ),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
          decoration: BoxDecoration(
            color: isSel ? const Color(0xFF1769AA) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: isSel
                ? [
                    BoxShadow(
                      color: const Color(0xFF1769AA).withOpacity(0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : [],
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              color: isSel ? Colors.white : Colors.grey[600],
              fontWeight: isSel ? FontWeight.w600 : FontWeight.w500,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    switch (_selectedTabIndex) {
      case 0:
        return _buildPersonalTab();
      case 1:
        return _buildProfessionalTab();
      case 2:
        return _buildDocumentsTab();
      case 3:
        return _buildHRDAllFilesTab();
      default:
        return _buildPersonalTab();
    }
  }

  Widget _buildHRDAllFilesTab() {
    if (_isLoadingHRDFiles) {
      return const Center(child: CircularProgressIndicator());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWeb = constraints.maxWidth >= 768;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    onChanged: (v) => setState(() => _hrdSearchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Cari nama file / nama karyawan / kategori...',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: Colors.grey[50],
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: _hrdCategories.map((c) {
                        final sel = c == _hrdSelectedCategory;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c),
                            selected: sel,
                            onSelected: (_) =>
                                setState(() => _hrdSelectedCategory = c),
                            selectedColor: const Color(0xFF1769AA),
                            labelStyle: TextStyle(
                              color: sel ? Colors.white : Colors.black87,
                              fontSize: 12,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _startUploadForEmployee,
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Upload Dokumen untuk Karyawan'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1769AA),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _filteredHRDFiles.isEmpty
                  ? Center(
                      child: Text(
                        'Tidak ada file',
                        style: TextStyle(color: Colors.grey[600]),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.symmetric(
                        horizontal: isWeb ? 24 : 14,
                      ),
                      itemCount: _filteredHRDFiles.length,
                      itemBuilder: (_, i) {
                        final f = _filteredHRDFiles[i];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              onTap: () => _openHRDFile(f),
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: _getFileColor(
                                    f.fileType,
                                  ).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  _getFileIcon(f.fileType),
                                  color: _getFileColor(f.fileType),
                                ),
                              ),
                              title: Text(
                                f.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${f.employeeName} • ${f.jobPosition}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF1769AA),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    '${f.fileCategory} • ${DateFormat('dd/MM/yyyy').format(f.uploadedAt)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey[500],
                                    ),
                                  ),
                                ],
                              ),
                              trailing: PopupMenuButton<String>(
                                icon: const Icon(Icons.more_vert, size: 20),
                                onSelected: (value) {
                                  if (value == 'download') {
                                    _downloadHRDFile(f);
                                  }
                                  if (value == 'edit') _startEditHRDFile(f);
                                  if (value == 'delete') {
                                    _confirmDeleteHRDFile(f);
                                  }
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'download',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.download,
                                          size: 16,
                                          color: Colors.grey,
                                        ),
                                        SizedBox(width: 8),
                                        Text('Unduh'),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Hapus'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────────
  // PERSONAL TAB — web: 2 kolom grid items
  // ─────────────────────────────────────────────────────────────────
  Widget _buildPersonalTab() {
    if (_profileDisplay == null) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.person_outline, size: 64, color: Colors.grey[400]),
              const SizedBox(height: 16),
              Text(
                'Data profil tidak tersedia',
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

    final editButton = Container(
      margin: const EdgeInsets.only(bottom: 20),
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: () async {
          final result = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => EditProfileScreen(profileData: _profileDisplay!),
            ),
          );
          if (result == true) await _loadProfileData();
        },
        icon: const Icon(Icons.edit),
        label: const Text('Edit Profil'),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1769AA),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );

    // Data items
    final dataItems = [
      _ItemData(
        'ID Pengguna',
        _profileDisplay!.userId,
        icon: Icons.badge_outlined,
      ),
      _ItemData(
        'Nama Lengkap',
        _profileDisplay!.fullName,
        icon: Icons.person_outline,
      ),
      _ItemData(
        'Alamat Email',
        _profileDisplay!.email,
        icon: Icons.email_outlined,
        valueColor: const Color(0xFF1769AA),
      ),
      _ItemData(
        'Nomor Telepon',
        _profileDisplay!.phoneNumber,
        icon: Icons.phone_outlined,
      ),
      _ItemData(
        'Telepon Tambahan',
        _profileDisplay!.additionalPhone ?? '-',
        icon: Icons.phone_outlined,
      ),
      _ItemData(
        'Jenis Kelamin',
        _profileDisplay!.gender ?? '-',
        icon: Icons.wc_outlined,
      ),
      _ItemData(
        'Tempat Lahir',
        _profileDisplay!.placeOfBirth ?? '-',
        icon: Icons.location_on_outlined,
      ),
      _ItemData(
        'Tanggal Lahir',
        _profileDisplay!.birthDate ?? '-',
        icon: Icons.calendar_today_outlined,
      ),
      _ItemData(
        'Status Pernikahan',
        _profileDisplay!.maritalStatus ?? '-',
        icon: Icons.favorite_outline,
      ),
      _ItemData(
        'Golongan Darah',
        _profileDisplay!.bloodType ?? '-',
        icon: Icons.bloodtype_outlined,
      ),
      _ItemData(
        'Agama',
        _profileDisplay!.religion ?? '-',
        icon: Icons.account_balance_outlined,
      ),
      _ItemData(
        'NIK',
        _profileDisplay!.nik ?? '-',
        icon: Icons.credit_card_outlined,
        sectionBefore: 'Identitas & Alamat',
      ),
      _ItemData(
        'NPWP',
        _profileDisplay!.npwp ?? '-',
        icon: Icons.credit_card_outlined,
      ),
      _ItemData(
        'NIP',
        _profileDisplay!.nip ?? '-',
        icon: Icons.credit_card_outlined,
      ),
      _ItemData(
        'Nomor Paspor',
        _profileDisplay!.passportNumber ?? '-',
        icon: Icons.card_travel_outlined,
      ),
      _ItemData(
        'Kedaluwarsa Paspor',
        _profileDisplay!.passportExpiry ?? '-',
        icon: Icons.date_range_outlined,
      ),
      _ItemData(
        'Kode Pos',
        _profileDisplay!.postalCode ?? '-',
        icon: Icons.markunread_mailbox_outlined,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWeb = constraints.maxWidth >= 768;
        if (isWeb) {
          return _buildProfileTabWeb(
            editButton,
            dataItems,
            sectionLabel: 'Data Pribadi',
          );
        }
        return _buildProfileTabMobile(
          editButton,
          dataItems,
          sectionLabel: 'Data Pribadi',
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────────
  // PROFESSIONAL TAB — web: 2 kolom grid
  // ─────────────────────────────────────────────────────────────────
  Widget _buildProfessionalTab() {
    if (employeeID.isEmpty && companyName.isEmpty) {
      return const Center(
        child: Text(
          'Data profesional tidak tersedia.',
          style: TextStyle(fontSize: 16, color: Colors.grey),
        ),
      );
    }

    final wp = _calculateWorkingPeriod(joinDate);
    final items = [
      _ItemData('ID Karyawan', employeeID, icon: Icons.badge_outlined),
      _ItemData('Barcode', barcode, icon: Icons.qr_code),
      _ItemData('Perusahaan', companyName, icon: Icons.business_outlined),
      _ItemData('Cabang', branch, icon: Icons.location_city_outlined),
      _ItemData('Organisasi', organization, icon: Icons.account_tree_outlined),
      _ItemData('Posisi Jabatan', jobPosition, icon: Icons.work_outline),
      _ItemData('Level Jabatan', jobLevel, icon: Icons.layers_outlined),
      _ItemData(
        'Status Karyawan',
        employmentStatus,
        icon: Icons.how_to_reg_outlined,
      ),
      _ItemData(
        'Tanggal Masuk',
        _formatDate(joinDate),
        icon: Icons.calendar_today_outlined,
      ),
      _ItemData(
        'Akhir Kontrak',
        _formatDate(endContractDate),
        icon: Icons.event_busy_outlined,
      ),
      _ItemData(
        'Masa Kerja',
        joinDate.isNotEmpty
            ? '${wp['years']} Th ${wp['months']} Bl ${wp['days']} Hr'
            : 'Tidak tersedia',
        icon: Icons.timelapse_outlined,
      ),
      _ItemData('Grade', grade, icon: Icons.grade_outlined),
      _ItemData('Kelas', className, icon: Icons.class_outlined),
      _ItemData(
        'Approval Line',
        approvalLine.isNotEmpty ? approvalLine : '-',
        icon: Icons.approval_outlined,
      ),
      _ItemData(
        'Atasan Langsung',
        manager.isNotEmpty ? manager : '-',
        icon: Icons.supervisor_account_outlined,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWeb = constraints.maxWidth >= 768;
        if (isWeb) {
          return _buildProfileTabWeb(null, items);
        }
        return _buildProfileTabMobile(null, items);
      },
    );
  }

  // ── Mobile: Column list items ──────────────────────────────────
  Widget _buildProfileTabMobile(
    Widget? headerWidget,
    List<_ItemData> items, {
    String sectionLabel = '',
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headerWidget != null) headerWidget,
          if (sectionLabel.isNotEmpty) _buildSectionHeader('Data Pribadi'),
          ...items.map((item) {
            final widgets = <Widget>[];
            if (item.sectionBefore != null) {
              widgets.add(const SizedBox(height: 8));
              widgets.add(_buildSectionHeader(item.sectionBefore!));
            }
            widgets.add(
              _buildProfileItem(
                label: item.label,
                value: item.value,
                icon: item.icon,
                valueColor: item.valueColor,
              ),
            );
            return Column(children: widgets);
          }),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ── Web: 2 kolom grid items ────────────────────────────────────
  Widget _buildProfileTabWeb(
    Widget? headerWidget,
    List<_ItemData> items, {
    String sectionLabel = '',
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headerWidget != null) headerWidget,
          // Split items menjadi pasangan untuk 2 kolom
          // Items dengan sectionBefore tetap span full row
          _buildWebProfileGrid(items, sectionLabel: sectionLabel),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildWebProfileGrid(
    List<_ItemData> items, {
    String sectionLabel = '',
  }) {
    if (sectionLabel.isNotEmpty) {
      // Kelompokkan: items sebelum sectionBefore pertama = Data Pribadi,
      // sisanya = Identitas & Alamat
    }

    final List<Widget> rows = [];
    if (sectionLabel.isNotEmpty) {
      rows.add(_buildSectionHeader('Data Pribadi'));
    }

    final List<_ItemData> current = [];
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.sectionBefore != null && current.isNotEmpty) {
        rows.addAll(_buildItemPairs(current));
        current.clear();
        rows.add(const SizedBox(height: 8));
        rows.add(_buildSectionHeader(item.sectionBefore!));
      }
      current.add(item);
    }
    if (current.isNotEmpty) rows.addAll(_buildItemPairs(current));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  List<Widget> _buildItemPairs(List<_ItemData> items) {
    final List<Widget> result = [];
    for (int i = 0; i < items.length; i += 2) {
      final left = items[i];
      final right = i + 1 < items.length ? items[i + 1] : null;
      result.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildProfileItem(
                  label: left.label,
                  value: left.value,
                  icon: left.icon,
                  valueColor: left.valueColor,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: right != null
                    ? _buildProfileItem(
                        label: right.label,
                        value: right.value,
                        icon: right.icon,
                        valueColor: right.valueColor,
                      )
                    : const SizedBox(),
              ),
            ],
          ),
        ),
      );
    }
    return result;
  }

  // ─────────────────────────────────────────────────────────────────
  // DOCUMENTS TAB — web: 2 panel (kiri upload+filter | kanan list)
  // ─────────────────────────────────────────────────────────────────
  Widget _buildDocumentsTab() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWeb = constraints.maxWidth >= 768;
        if (isWeb) {
          return _buildDocumentsTabWeb();
        }
        return _buildDocumentsTabMobile();
      },
    );
  }

  // ── Mobile documents (layout asli) ────────────────────────────
  Widget _buildDocumentsTabMobile() {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Column(
        children: [
          _buildUploadBanner(),
          _buildFilterPanel(),
          const SizedBox(height: 12),
          if (_userFiles.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF4FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFD8E9FA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.folder_open,
                    color: Color(0xFF1769AA),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_getFilteredFiles().length} Dokumen',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1769AA),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          _buildFileList(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ── Web documents (2 panel) ────────────────────────────────────
  Widget _buildDocumentsTabWeb() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Panel kiri: upload + filter ──────────────────────
        Container(
          width: 300,
          height: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(right: BorderSide(color: Colors.grey.shade200)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Upload banner compact
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1769AA), Color(0xFF0E4C82)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.cloud_upload,
                            color: Colors.white,
                            size: 20,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Upload Dokumen',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _buildUploadButton(
                              icon: Icons.camera_alt,
                              label: 'Kamera',
                              onTap: () => _uploadFile('camera'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildUploadButton(
                              icon: Icons.photo_library,
                              label: 'Galeri',
                              onTap: () => _uploadFile('gallery'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildUploadButton(
                              icon: Icons.insert_drive_file,
                              label: 'File',
                              onTap: () => _uploadFile('file'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Search
                Container(
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.withOpacity(0.2)),
                  ),
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: const InputDecoration(
                      hintText: 'Cari dokumen...',
                      prefixIcon: Icon(
                        Icons.search,
                        color: Colors.grey,
                        size: 18,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Kategori filter
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.withOpacity(0.2)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<FileCategory>(
                      value: _selectedCategoryFile,
                      isExpanded: true,
                      hint: const Text('Kategori'),
                      items: _categories
                          .map(
                            (c) =>
                                DropdownMenuItem(value: c, child: Text(c.name)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _selectedCategoryFile = v;
                            categoryController.text = v.name;
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Sort
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.withOpacity(0.2)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _sortBy,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'newest',
                          child: Text('Terbaru'),
                        ),
                        DropdownMenuItem(
                          value: 'oldest',
                          child: Text('Terlama'),
                        ),
                        DropdownMenuItem(value: 'name', child: Text('Nama')),
                        DropdownMenuItem(
                          value: 'category',
                          child: Text('Kategori'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _sortBy = v!),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Stats
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1769AA).withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.folder_open,
                        color: Color(0xFF1769AA),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_getFilteredFiles().length} Dokumen',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1769AA),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── Panel kanan: file list ─────────────────────────────
        Expanded(
          child: _isLoadingFiles
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: Color(0xFF1769AA)),
                      SizedBox(height: 14),
                      Text(
                        'Memuat dokumen...',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                )
              : _userFilesError != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.cloud_off_outlined,
                        size: 48,
                        color: Color(0xFF1769AA),
                      ),
                      const SizedBox(height: 12),
                      Text(_userFilesError!, textAlign: TextAlign.center),
                      TextButton.icon(
                        onPressed: _loadUserFiles,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Muat ulang'),
                      ),
                    ],
                  ),
                )
              : _getFilteredFiles().isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.folder_open,
                        size: 64,
                        color: Colors.grey[300],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _userFiles.isEmpty
                            ? 'Belum ada dokumen'
                            : 'Tidak ada hasil filter',
                        style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _getFilteredFiles().length,
                  itemBuilder: (_, i) =>
                      _buildEnhancedFileItem(_getFilteredFiles()[i]),
                ),
        ),
      ],
    );
  }

  // ── Upload banner (mobile) ───────────────────────────────────
  Widget _buildUploadBanner() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1769AA), Color(0xFF142A44)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1769AA).withOpacity(0.18),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.cloud_upload, color: Colors.white, size: 22),
              SizedBox(width: 10),
              Text(
                'Upload Dokumen',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildUploadButton(
                  icon: Icons.camera_alt,
                  label: 'Kamera',
                  onTap: () => _uploadFile('camera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildUploadButton(
                  icon: Icons.photo_library,
                  label: 'Galeri',
                  onTap: () => _uploadFile('gallery'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildUploadButton(
                  icon: Icons.insert_drive_file,
                  label: 'File',
                  onTap: () => _uploadFile('file'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Filter panel (mobile) ──────────────────────────────────────
  Widget _buildFilterPanel() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD8E9FA)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1769AA).withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.grey[50],
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.grey.withOpacity(0.2)),
            ),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: const InputDecoration(
                hintText: 'Cari dokumen...',
                prefixIcon: Icon(Icons.search, color: Colors.grey),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.withOpacity(0.2)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<FileCategory>(
                      value: _selectedCategoryFile,
                      isExpanded: true,
                      hint: const Text('Kategori'),
                      items: _categories
                          .map(
                            (c) =>
                                DropdownMenuItem(value: c, child: Text(c.name)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _selectedCategoryFile = v;
                            categoryController.text = v.name;
                          });
                        }
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.withOpacity(0.2)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _sortBy,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'newest',
                          child: Text('Terbaru'),
                        ),
                        DropdownMenuItem(
                          value: 'oldest',
                          child: Text('Terlama'),
                        ),
                        DropdownMenuItem(value: 'name', child: Text('Nama')),
                        DropdownMenuItem(
                          value: 'category',
                          child: Text('Kategori'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _sortBy = v!),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── File list ──────────────────────────────────────────────────
  Widget _buildFileList() {
    if (_isLoadingFiles) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: Color(0xFF1769AA)),
              SizedBox(height: 14),
              Text('Memuat dokumen...', style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
      );
    }
    if (_userFilesError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              size: 42,
              color: Color(0xFF1769AA),
            ),
            const SizedBox(height: 10),
            Text(
              _userFilesError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF52657A)),
            ),
            TextButton.icon(
              onPressed: _loadUserFiles,
              icon: const Icon(Icons.refresh),
              label: const Text('Muat ulang'),
            ),
          ],
        ),
      );
    }
    if (_userFiles.isEmpty) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.folder_open, size: 60, color: Color(0xFFE5E7EB)),
              SizedBox(height: 14),
              Text(
                'Belum ada dokumen',
                style: TextStyle(
                  fontSize: 15,
                  color: Color(0xFF6B7280),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final filtered = _getFilteredFiles();
    if (filtered.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: Text(
            'Tidak ada dokumen yang cocok dengan filter.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filtered.length,
      itemBuilder: (_, i) => _buildEnhancedFileItem(filtered[i]),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  // SHARED WIDGETS
  // ─────────────────────────────────────────────────────────────────
  Widget _buildSectionHeader(String title) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14, top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF4FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD8E9FA)),
      ),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF142A44),
        ),
      ),
    );
  }

  Widget _buildProfileItem({
    required String label,
    required String value,
    Color? valueColor,
    IconData? icon,
  }) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1769AA).withOpacity(0.06),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
          border: Border.all(color: const Color(0xFFD8E9FA)),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF4FF),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: const Color(0xFF1769AA), size: 18),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value.isNotEmpty ? value : 'Tidak tersedia',
                    style: TextStyle(
                      fontSize: 15,
                      color: valueColor ?? Colors.black87,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnhancedFileItem(FileUserResponse file) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD8E9FA)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1769AA).withOpacity(0.07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _previewFile(file),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: _getFileColor(file.fileType).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _getFileIcon(file.fileType),
                  color: _getFileColor(file.fileType),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF142A44),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF4FF),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        file.fileCategory,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF1769AA),
                        ),
                      ),
                    ),
                    if (file.description.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        file.description,
                        style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 11,
                          color: Colors.grey[400],
                        ),
                        const SizedBox(width: 3),
                        Text(
                          DateFormat('dd/MM/yyyy').format(file.uploadedAt),
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'view') _previewFile(file);
                  if (v == 'delete') _showDeleteConfirmation(file.id);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'view',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.visibility,
                          size: 15,
                          color: Colors.blue,
                        ),
                        const SizedBox(width: 7),
                        const Text('Lihat'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        const Icon(Icons.delete, size: 15, color: Colors.red),
                        const SizedBox(width: 7),
                        const Text('Hapus'),
                      ],
                    ),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.more_vert,
                    size: 15,
                    color: Colors.grey[600],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUploadButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withOpacity(0.3)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteConfirmation(int fileId) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning, color: Colors.orange),
            SizedBox(width: 8),
            Text('Konfirmasi Hapus'),
          ],
        ),
        content: const Text('Apakah Anda yakin ingin menghapus dokumen ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteFile(fileId);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  Color _getFileColor(String? ft) {
    if (ft == null) return Colors.grey;
    if (ft.startsWith('image/')) return Colors.green;
    if (ft.startsWith('video/')) return Colors.purple;
    if (ft.contains('pdf')) return Colors.red;
    if (ft.contains('word')) return Colors.blue;
    if (ft.contains('excel')) return Colors.green;
    if (ft.contains('powerpoint')) return Colors.orange;
    return Colors.grey;
  }

  IconData _getFileIcon(String? ft) {
    if (ft == null) return Icons.insert_drive_file;
    if (ft.startsWith('image/')) return Icons.image;
    if (ft.startsWith('video/')) return Icons.video_file;
    if (ft.contains('pdf')) return Icons.picture_as_pdf;
    if (ft.contains('word')) return Icons.description;
    if (ft.contains('excel')) return Icons.table_chart;
    return Icons.insert_drive_file;
  }

  String _formatFileSize(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    final i = (log(bytes) / log(1024)).floor();
    return '${(bytes / pow(1024, i)).toStringAsFixed(1)} ${suffixes[i]}';
  }

  List<FileUserResponse> _getFilteredFiles() {
    var files = _userFiles.where((f) {
      final matchSearch =
          _searchQuery.isEmpty ||
          f.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          f.fileCategory.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchCat =
          _selectedCategoryFile?.name == 'Semua' ||
          f.fileCategory == _selectedCategoryFile?.name;
      return matchSearch && matchCat;
    }).toList();

    switch (_sortBy) {
      case 'newest':
        files.sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));
        break;
      case 'oldest':
        files.sort((a, b) => a.uploadedAt.compareTo(b.uploadedAt));
        break;
      case 'name':
        files.sort((a, b) => a.name.compareTo(b.name));
        break;
      case 'category':
        files.sort((a, b) => a.fileCategory.compareTo(b.fileCategory));
        break;
    }
    return files;
  }
}

// ── Model helper untuk item profil ─────────────────────────────────
class _ItemData {
  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;
  final String? sectionBefore;

  const _ItemData(
    this.label,
    this.value, {
    this.icon,
    this.valueColor,
    this.sectionBefore,
  });
}

// ── Dialog pilih karyawan (upload dokumen untuk karyawan lain) ──────────────
class _EmployeePickerDialog extends StatefulWidget {
  final List<EmployeeApiData> employees;
  final bool loading;

  const _EmployeePickerDialog({required this.employees, required this.loading});

  @override
  State<_EmployeePickerDialog> createState() => _EmployeePickerDialogState();
}

class _EmployeePickerDialogState extends State<_EmployeePickerDialog> {
  final _searchCtrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.employees
        : widget.employees.where((e) {
            return e.name.toLowerCase().contains(q) ||
                (e.jobPosition ?? '').toLowerCase().contains(q) ||
                (e.department ?? '').toLowerCase().contains(q);
          }).toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Pilih Karyawan'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Cari nama karyawan...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 320,
              child: widget.loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                  ? const Center(child: Text('Karyawan tidak ditemukan.'))
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Material(
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, i) {
                            final e = filtered[i];
                            return ListTile(
                              title: Text(e.name),
                              subtitle: Text(
                                [e.jobPosition, e.department]
                                    .where((v) => (v ?? '').isNotEmpty)
                                    .join(' • '),
                              ),
                              onTap: () => Navigator.pop(context, e),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
      ],
    );
  }
}
