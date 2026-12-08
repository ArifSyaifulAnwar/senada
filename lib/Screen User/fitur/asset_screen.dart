// Screen User/fitur/asset_screen.dart — FULL REPLACE
// Terhubung ke AssetService. Kategori dinamis dari DB. Desain diperbarui.
// ignore_for_file:  deprecated_member_use
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:absensikaryawan/Services/asset_service.dart';
import 'package:absensikaryawan/Services/web_download.dart';
import 'package:absensikaryawan/Services/inventory_service.dart'
    hide ApiResponse;

enum AssetCategory { dipinjam, diambil }

enum AssetStatus { pending, approved, rejected, dikembalikan }

extension AssetStatusX on AssetStatus {
  Color get color {
    switch (this) {
      case AssetStatus.pending:
        return const Color(0xFFD97706);
      case AssetStatus.approved:
        return const Color(0xFF10B981);
      case AssetStatus.rejected:
        return const Color(0xFFEF4444);
      case AssetStatus.dikembalikan:
        return const Color(0xFF6366F1);
    }
  }

  String get label {
    switch (this) {
      case AssetStatus.pending:
        return 'Menunggu';
      case AssetStatus.approved:
        return 'Disetujui';
      case AssetStatus.rejected:
        return 'Ditolak';
      case AssetStatus.dikembalikan:
        return 'Dikembalikan';
    }
  }

  IconData get icon {
    switch (this) {
      case AssetStatus.pending:
        return Icons.hourglass_top_rounded;
      case AssetStatus.approved:
        return Icons.check_circle_rounded;
      case AssetStatus.rejected:
        return Icons.cancel_rounded;
      case AssetStatus.dikembalikan:
        return Icons.assignment_return_rounded;
    }
  }

  static AssetStatus fromApi(String? s) {
    switch ((s ?? '').toLowerCase()) {
      case 'approved':
        return AssetStatus.approved;
      case 'rejected':
        return AssetStatus.rejected;
      case 'dikembalikan':
        return AssetStatus.dikembalikan;
      default:
        return AssetStatus.pending;
    }
  }
}

extension AssetCategoryX on AssetCategory {
  String get label => this == AssetCategory.dipinjam ? 'Dipinjam' : 'Diambil';
  Color get color => this == AssetCategory.dipinjam
      ? const Color(0xFF1769AA)
      : const Color(0xFF0F8B8D);
  IconData get icon => this == AssetCategory.dipinjam
      ? Icons.swap_horiz_rounded
      : Icons.shopping_basket_rounded;
  String get apiValue =>
      this == AssetCategory.dipinjam ? 'dipinjam' : 'diambil';

  static AssetCategory fromApi(String? s) =>
      s == 'diambil' ? AssetCategory.diambil : AssetCategory.dipinjam;
}

const _heroGradient = LinearGradient(
  colors: [Color(0xFF1769AA), Color(0xFF0E4C82)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

class AssetScreen extends StatefulWidget {
  final String userId;
  const AssetScreen({super.key, required this.userId});

  @override
  State<AssetScreen> createState() => _AssetScreenState();
}

class _AssetScreenState extends State<AssetScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;

  List<AssetItemModel> _catalogItems = [];
  List<AssetItemModel> _allItems = [];
  List<AssetRequestModel> _myRequests = [];
  List<AssetCategoryModel> _categories = [];

  bool _isLoadingCatalog = false;
  bool _isLoadingRequests = false;
  bool _isLoadingStock = false;
  bool _isCheckingAccess = true;
  bool _canManageStock = false;
  bool _isHeadHrd = false;

  AssetOfficeModel? _filterOffice; // filter aktif di tab Katalog
  List<AssetOfficeModel> _offices = [];

  // Laporan (Head HRD only)
  List<AssetReportPeriodModel> _reportPeriods = [];
  List<AssetReportEmployeeModel> _reportEmployees = [];
  AssetReportPeriodModel? _selectedReportPeriod;
  AssetReportEmployeeModel? _selectedReportEmployee;
  bool _isLoadingReportPeriods = false;
  bool _isLoadingReportEmployees = false;
  bool _isGeneratingReport = false;

  // Inventaris (Head HRD only — kelola & assign)
  List<InventoryItemModel> _inventoryItems = [];
  bool _isLoadingInventory = false;
  String? _inventoryStatusFilter; // null = semua
  int? _exportingItemId;

  // Ajukan Peminjaman Inventaris (semua user)
  List<InventoryItemModel> _availableInventoryItems = [];
  bool _isLoadingAvailableInventory = false;
  List<InventoryRequestModel> _myInventoryRequests = [];
  List<Map<String, dynamic>> _myNewItemRequests = [];
  List<Map<String, dynamic>> _pendingNewItemRequests = [];
  bool _isLoadingMyInventoryRequests = false;
  int? _downloadingInventoryLetterId;

  int get _tabCount => 4 + (_canManageStock ? 1 : 0) + (_isHeadHrd ? 2 : 0);

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  /// Serialize initial loads supaya tidak ada race condition di
  /// TokenService.getToken() saat banyak request dipanggil bersamaan
  /// pada kondisi token belum ter-cache atau sudah expire.
  /// Token di-fetch sekali dulu (warmUp), baru semua request jalan.
  Future<void> _initialLoad() async {
    // Step 1: pastikan token valid sebelum semua request
    await AssetService.warmUpToken();
    if (!mounted) return;

    // Step 2: cek akses (sequential, karena hasil ini menentukan tab count)
    await _initAccessAndTabs();
    if (!mounted) return;

    // Step 3: load data dasar secara paralel (token sudah pasti valid)
    await Future.wait([
      _loadCategories(),
      _loadCatalog(),
      _loadMyRequests(),
      _loadOffices(),
      _loadAvailableInventoryItems(),
      _loadMyInventoryRequests(),
      _loadNewItemRequests(),
    ]);
  }

  Future<void> _loadAvailableInventoryItems() async {
    setState(() => _isLoadingAvailableInventory = true);
    final res = await InventoryService.getAllItems(
      userId: widget.userId,
      status: 'Tersedia',
    );
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) {
          _availableInventoryItems = res.data!;
        }
        _isLoadingAvailableInventory = false;
      });
    }
  }

  Future<void> _loadMyInventoryRequests() async {
    setState(() => _isLoadingMyInventoryRequests = true);
    final res = await InventoryService.getMyRequests(userId: widget.userId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _myInventoryRequests = res.data!;
        _isLoadingMyInventoryRequests = false;
      });
    }
  }

  Future<void> _loadNewItemRequests() async {
    final mine = await InventoryService.getNewItemRequests(
      userId: widget.userId,
    );
    if (mounted && mine.success) {
      setState(() => _myNewItemRequests = mine.data ?? []);
    }
    if (!_isHeadHrd) return;
    final pending = await InventoryService.getNewItemRequests(
      userId: widget.userId,
      pendingOnly: true,
    );
    if (mounted && pending.success) {
      setState(() => _pendingNewItemRequests = pending.data ?? []);
    }
  }

  Future<void> _loadOffices() async {
    final res = await AssetService.getOffices(userId: widget.userId);
    if (mounted && res.success && res.data != null) {
      setState(() => _offices = res.data!);
    }
  }

  Future<void> _initAccessAndTabs() async {
    final results = await Future.wait([
      AssetService.canManageStock(userId: widget.userId),
      AssetService.isHeadHrd(userId: widget.userId),
    ]);
    if (!mounted) return;
    final canManage = results[0];
    final isHead = results[1];
    setState(() {
      _canManageStock = canManage;
      _isHeadHrd = isHead;
      _isCheckingAccess = false;
      _tabController = TabController(length: _tabCount, vsync: this);
    });

    // Jalankan load data tambahan secara paralel — token sudah pasti valid
    // karena warmUpToken() sudah dipanggil sebelum method ini.
    await Future.wait([
      if (canManage) _loadAllItems(),
      if (isHead) _loadReportPeriods(),
      if (isHead) _loadInventoryItems(),
    ]);
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    final res = await AssetService.getCategories(userId: widget.userId);
    if (mounted && res.success && res.data != null) {
      setState(() => _categories = res.data!);
    }
  }

  Future<void> _loadCatalog() async {
    setState(() => _isLoadingCatalog = true);
    final res = await AssetService.getCatalog(
      userId: widget.userId,
      officeLocationId: _filterOffice?.id, // filter by office
    );
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _catalogItems = res.data!;
        _isLoadingCatalog = false;
      });
    }
  }

  Future<void> _loadMyRequests() async {
    setState(() => _isLoadingRequests = true);
    final res = await AssetService.getMyRequests(userId: widget.userId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _myRequests = res.data!;
        _isLoadingRequests = false;
      });
    }
  }

  Future<void> _loadAllItems() async {
    setState(() => _isLoadingStock = true);
    final res = await AssetService.getAllItems(userId: widget.userId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _allItems = res.data!;
        _isLoadingStock = false;
      });
    }
  }

  // ── Laporan (Head HRD only) ──────────────────────────────────────────────
  Future<void> _loadReportPeriods() async {
    setState(() => _isLoadingReportPeriods = true);
    final res = await AssetService.getReportPeriods(userId: widget.userId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) {
          _reportPeriods = res.data!;

          // Default laporan mengikuti periode kerja yang sedang aktif,
          // termasuk periode yang dimulai pada bulan sebelumnya.
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          AssetReportPeriodModel? active;
          for (final period in _reportPeriods) {
            final start = DateTime(
              period.tanggalMulai.year,
              period.tanggalMulai.month,
              period.tanggalMulai.day,
            );
            final end = DateTime(
              period.tanggalSelesai.year,
              period.tanggalSelesai.month,
              period.tanggalSelesai.day,
            );
            if (!today.isBefore(start) && !today.isAfter(end)) {
              active = period;
              break;
            }
          }
          _selectedReportPeriod = active;
        }
        _isLoadingReportPeriods = false;
      });
      if (_selectedReportPeriod != null) {
        await _loadReportEmployees(_selectedReportPeriod!);
      }
    }
  }

  Future<void> _loadReportEmployees(AssetReportPeriodModel period) async {
    setState(() {
      _selectedReportPeriod = period;
      _selectedReportEmployee = null;
      _reportEmployees = [];
      _isLoadingReportEmployees = true;
    });
    final res = await AssetService.getReportEmployees(
      userId: widget.userId,
      workPeriodId: period.id,
    );
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _reportEmployees = res.data!;
        _isLoadingReportEmployees = false;
      });
    }
  }

  Future<void> _showReportDetail(AssetReportEmployeeModel emp) async {
    if (_selectedReportPeriod == null) {
      _snack('Pilih periode terlebih dahulu', err: true);
      return;
    }
    final period = _selectedReportPeriod!;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          const Center(child: CircularProgressIndicator(color: Colors.white)),
    );

    final res = await AssetService.getReportDetail(
      userId: emp.userId,
      workPeriodId: period.id,
      requestedBy: widget.userId,
    );

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (!res.success || res.data == null) {
      _snack(res.message, err: true);
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AssetReportDetailSheet(result: res.data!),
    );
  }

  Future<void> _generateReport() async {
    if (_selectedReportPeriod == null || _selectedReportEmployee == null) {
      _snack('Pilih periode dan karyawan terlebih dahulu', err: true);
      return;
    }
    if (_isGeneratingReport) return;

    // Simpan snapshot sebelum async gap
    final emp = _selectedReportEmployee!;
    final period = _selectedReportPeriod!;
    final fileName =
        'Laporan_Asset_${emp.name.replaceAll(' ', '_')}_'
        '${period.bulan.toString().padLeft(2, '0')}${period.tahun}.pdf';

    setState(() => _isGeneratingReport = true);

    // Tampilkan konfirmasi langsung — download berjalan di background
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Menyiapkan laporan ${emp.name}...',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 180),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
        backgroundColor: const Color(0xFF4F46E5),
      ),
    );

    // Jalankan di background — tidak await di UI thread
    AssetService.generateReport(
          userId: emp.userId,
          workPeriodId: period.id,
          requestedBy: widget.userId,
        )
        .then((res) async {
          if (!mounted) return;
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          setState(() => _isGeneratingReport = false);

          if (!res.success || res.data == null) {
            _snack(res.message, err: true);
            return;
          }

          try {
            if (kIsWeb) {
              downloadFileWeb(res.data!, fileName);
              _snack('Laporan $fileName berhasil diunduh');
            } else {
              final dir = await getTemporaryDirectory();
              final file = File('${dir.path}/$fileName');
              await file.writeAsBytes(res.data!);
              final result = await OpenFile.open(file.path);
              if (result.type != ResultType.done) {
                _snack('File tersimpan: $fileName');
              } else {
                _snack('Laporan $fileName siap dibuka');
              }
            }
          } catch (e) {
            _snack('Gagal menyimpan file: $e', err: true);
          }
        })
        .catchError((e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          setState(() => _isGeneratingReport = false);
          _snack('Gagal membuat laporan: $e', err: true);
        });
  }

  // ── Inventaris (Head HRD only) ───────────────────────────────────────────
  Future<void> _loadInventoryItems() async {
    setState(() => _isLoadingInventory = true);
    final res = await InventoryService.getAllItems(
      userId: widget.userId,
      status: _inventoryStatusFilter,
    );
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _inventoryItems = res.data!;
        _isLoadingInventory = false;
      });
    }
  }

  void _openInventoryForm({InventoryItemModel? existing}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InventoryItemForm(
        userId: widget.userId,
        existing: existing,
        offices: _offices,
        onSaved: _loadInventoryItems,
      ),
    );
  }

  Future<void> _deleteInventoryItem(InventoryItemModel item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Hapus Barang Inventaris'),
        content: Text(
          'Hapus "${item.namaBarang}" (${item.kodeAset}) dari inventaris?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red[600],
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final res = await InventoryService.deleteItem(
      id: item.id,
      userId: widget.userId,
    );
    if (!mounted) return;
    _snack(res.message, err: !res.success);
    if (res.success) _loadInventoryItems();
  }

  void _openAssignSheet(InventoryItemModel item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InventoryAssignSheet(
        userId: widget.userId,
        item: item,
        onDone: _loadInventoryItems,
      ),
    );
  }

  Future<void> _returnInventoryItem(InventoryItemModel item) async {
    final ctrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Tarik Kembali Barang'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tarik "${item.namaBarang}" dari ${item.penanggungJawabName ?? "-"}?',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: InputDecoration(
                hintText: 'Catatan (opsional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                contentPadding: const EdgeInsets.all(10),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6366F1),
              foregroundColor: Colors.white,
            ),
            child: const Text('Tarik'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final res = await InventoryService.returnItem(
      inventoryItemId: item.id,
      catatan: ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
      userId: widget.userId,
    );
    if (!mounted) return;
    _snack(res.message, err: !res.success);
    if (res.success) _loadInventoryItems();
  }

  Future<void> _exportHandoverDoc(InventoryItemModel item) async {
    setState(() => _exportingItemId = item.id);
    final res = await InventoryService.generateHandoverDoc(
      inventoryItemId: item.id,
      userId: widget.userId,
    );
    if (!mounted) return;
    setState(() => _exportingItemId = null);

    if (!res.success || res.data == null) {
      _snack(res.message, err: true);
      return;
    }

    final fileName =
        'BA_Serah_Terima_${item.kodeAset.replaceAll('/', '_')}_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf';
    final bytes = res.data!;

    try {
      if (kIsWeb) {
        downloadFileWeb(bytes, fileName);
        _snack('Dokumen berhasil diunduh');
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);
        final result = await OpenFile.open(file.path);
        if (result.type != ResultType.done) {
          _snack(
            'File tersimpan, tapi tidak bisa dibuka otomatis: ${result.message}',
          );
        } else {
          _snack('Dokumen berhasil dibuat');
        }
      }
    } catch (e) {
      _snack('Gagal menyimpan file: $e', err: true);
    }
  }

  Future<void> _markConditionDialog(InventoryItemModel item) async {
    String selectedKondisi = 'Rusak Ringan';
    final ctrl = TextEditingController();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Tandai Kondisi Barang'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${item.namaBarang} (${item.kodeAset})'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedKondisi,
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'Rusak Ringan',
                    child: Text('Rusak Ringan'),
                  ),
                  DropdownMenuItem(
                    value: 'Rusak Berat',
                    child: Text('Rusak Berat'),
                  ),
                  DropdownMenuItem(value: 'Hilang', child: Text('Hilang')),
                ],
                onChanged: (v) =>
                    setDlg(() => selectedKondisi = v ?? selectedKondisi),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Catatan (opsional)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.all(10),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange[700],
                foregroundColor: Colors.white,
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (confirm != true) return;

    final res = await InventoryService.markCondition(
      inventoryItemId: item.id,
      kondisiBaru: selectedKondisi,
      catatan: ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
      userId: widget.userId,
    );
    if (!mounted) return;
    _snack(res.message, err: !res.success);
    if (res.success) _loadInventoryItems();
  }

  void _showHandoverLog(InventoryItemModel item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InventoryHandoverLogSheet(item: item),
    );
  }

  Future<void> _refreshAll() async {
    // Warmup token dulu sebelum semua request paralel — mencegah
    // race condition kalau token kebetulan expire saat refresh.
    await AssetService.warmUpToken();
    if (!mounted) return;

    await Future.wait([
      _loadCategories(),
      _loadCatalog(),
      _loadMyRequests(),
      _loadAvailableInventoryItems(),
      _loadMyInventoryRequests(),
      _loadNewItemRequests(),
      if (_canManageStock) _loadAllItems(),
      if (_isHeadHrd) _loadReportPeriods(),
      if (_isHeadHrd) _loadInventoryItems(),
    ]);
  }

  void _openRequestForm() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => AnimatedPadding(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: _AssetRequestForm(
          userId: widget.userId,
          catalogItems: _catalogItems,
          categories: _categories,
          offices: _offices,
          onSubmitted: () {
            _loadCatalog();
            _loadMyRequests();
          },
        ),
      ),
    );
  }

  void _openInventoryRequestForm({InventoryItemModel? presetItem}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InventoryRequestForm(
        userId: widget.userId,
        availableItems: _availableInventoryItems,
        presetItem: presetItem,
        onSubmitted: () {
          _loadAvailableInventoryItems();
          _loadMyInventoryRequests();
          _loadNewItemRequests();
        },
      ),
    );
  }

  Future<void> _downloadInventoryLetter(InventoryRequestModel req) async {
    setState(() => _downloadingInventoryLetterId = req.id);
    final res = await InventoryService.generateHandoverDoc(
      inventoryItemId: req.inventoryItemId,
      userId: widget.userId,
    );
    if (!mounted) return;
    setState(() => _downloadingInventoryLetterId = null);

    if (!res.success || res.data == null) {
      _snack(res.message, err: true);
      return;
    }

    final fileName =
        'BA_Serah_Terima_${(req.kodeAset ?? req.inventoryItemId.toString()).replaceAll('/', '_')}_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf';
    final bytes = res.data!;

    try {
      if (kIsWeb) {
        downloadFileWeb(bytes, fileName);
        _snack('Surat berhasil diunduh');
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);
        final result = await OpenFile.open(file.path);
        if (result.type != ResultType.done) {
          _snack(
            'File tersimpan, tapi tidak bisa dibuka otomatis: ${result.message}',
          );
        } else {
          _snack('Surat berhasil dibuat');
        }
      }
    } catch (e) {
      _snack('Gagal menyimpan file: $e', err: true);
    }
  }

  void _openStockForm({AssetItemModel? existing}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StockItemForm(
        userId: widget.userId,
        existing: existing,
        categories: _categories,
        offices: _offices,
        onSaved: () {
          _loadAllItems();
          _loadCatalog();
        },
        onCategoryChanged: _loadCategories,
      ),
    );
  }

  Future<void> _deleteStockItem(AssetItemModel item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Hapus Barang'),
        content: Text('Hapus "${item.namaBarang}" dari daftar stok?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red[600],
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final res = await AssetService.deleteItem(
      id: item.id,
      userId: widget.userId,
    );
    if (!mounted) return;
    _snack(res.message, err: !res.success);
    if (res.success) _loadAllItems();
  }

  Future<void> _toggleAktif(AssetItemModel item) async {
    final res = await AssetService.toggleItemAktif(
      id: item.id,
      userId: widget.userId,
    );
    if (!mounted) return;
    _snack(res.message, err: !res.success);
    if (res.success) {
      _loadAllItems();
      _loadCatalog();
    }
  }

  void _snack(
    String msg, {
    bool err = false,
  }) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            err ? Icons.error_rounded : Icons.check_circle_rounded,
            color: Colors.white,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(msg)),
        ],
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
      backgroundColor: err ? const Color(0xFFEF4444) : const Color(0xFF10B981),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_isCheckingAccess || _tabController == null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F9FF),
        body: Container(
          decoration: const BoxDecoration(gradient: _heroGradient),
          child: const Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F9FF),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            pinned: true,
            stretch: true,
            expandedHeight: 132,
            backgroundColor: const Color(0xFF1769AA),
            elevation: 0,
            leading: Container(
              margin: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            actions: [
              Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  onPressed: _refreshAll,
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.only(left: 20, bottom: 56),
              title: const Text(
                'Asset Kantor',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              background: Container(
                decoration: const BoxDecoration(gradient: _heroGradient),
                child: Stack(
                  children: [
                    Positioned(
                      right: -30,
                      top: -20,
                      child: Icon(
                        Icons.inventory_2_rounded,
                        size: 160,
                        color: Colors.white.withOpacity(0.08),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(46),
              child: Container(
                color: const Color(0xFF1769AA),
                child: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white.withOpacity(0.6),
                  indicator: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicatorPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                  tabs: [
                    const Tab(text: 'Katalog'),
                    const Tab(text: 'Pengajuan Saya'),
                    const Tab(text: 'Ajukan Inventaris'),
                    const Tab(text: 'Inventaris Saya'),
                    if (_canManageStock) const Tab(text: 'Kelola Stok'),
                    if (_isHeadHrd) const Tab(text: 'Laporan'),
                    if (_isHeadHrd) const Tab(text: 'Inventaris'),
                  ],
                ),
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildCatalogTab(),
            _buildMyRequestsTab(),
            _buildAvailableInventoryTab(),
            _buildMyInventoryRequestsTab(),
            if (_canManageStock) _buildStockManagementTab(),
            if (_isHeadHrd) _buildReportTab(),
            if (_isHeadHrd) _buildInventoryTab(),
          ],
        ),
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _tabController!,
        builder: (_, __) {
          const ajukanInventarisTabIndex = 2;
          const inventarisSayaTabIndex = 3;
          final stockTabIndex = _canManageStock ? 4 : -1;
          final reportTabIndex = _isHeadHrd
              ? (4 + (_canManageStock ? 1 : 0))
              : -1;
          final inventoryTabIndex = _isHeadHrd
              ? (5 + (_canManageStock ? 1 : 0))
              : -1;
          final idx = _tabController!.index;

          if (idx == reportTabIndex || idx == inventarisSayaTabIndex) {
            // Tab ini tidak butuh FAB — aksi lewat tombol di body
            return const SizedBox.shrink();
          }

          if (idx == inventoryTabIndex) {
            return const SizedBox.shrink();
          }

          if (idx == ajukanInventarisTabIndex) {
            return FloatingActionButton.extended(
              onPressed: _openInventoryRequestForm,
              backgroundColor: const Color(0xFF0EA5E9),
              elevation: 3,
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: const Text(
                'Ajukan',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
          }

          final onKelolaStok = idx == stockTabIndex;
          if (onKelolaStok) return const SizedBox.shrink();
          return FloatingActionButton.extended(
            onPressed: _openRequestForm,
            backgroundColor: const Color(0xFF1769AA),
            elevation: 3,
            icon: const Icon(Icons.add_rounded, color: Colors.white),
            label: Text(
              'Ajukan',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
        },
      ),
    );
  }

  List<_CatalogDisplayItem> _mergeByName(List<AssetItemModel> items) {
    final Map<String, List<AssetItemModel>> grouped = {};
    for (final item in items) {
      grouped.putIfAbsent(item.namaBarang, () => []).add(item);
    }
    return grouped.entries
        .map((e) => _CatalogDisplayItem.merged(e.value))
        .toList();
  }

  // ── TAB 1: Katalog ──────────────────────────────────────────────────────
  Widget _buildCatalogTab() {
    // Kalau filter office dipilih → tampil normal per item
    // Kalau "Semua" → merge per namaBarang, gabungkan stok per lokasi
    final List<_CatalogDisplayItem> displayItems = _filterOffice != null
        ? _catalogItems.map((i) => _CatalogDisplayItem.single(i)).toList()
        : _mergeByName(_catalogItems);

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: CustomScrollView(
        slivers: [
          if (_offices.isNotEmpty)
            SliverToBoxAdapter(child: _buildOfficeFilterChips()),
          if (_isLoadingCatalog)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
              ),
            )
          else if (displayItems.isEmpty)
            SliverFillRemaining(child: _buildEmptyCatalog())
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final crossAxisCount = width >= 1100
                      ? 6
                      : width >= 850
                      ? 5
                      : width >= 600
                      ? 4
                      : width >= 420
                      ? 3
                      : 2;
                  const spacing = 12.0;
                  final columnWidth =
                      (width - spacing * (crossAxisCount - 1)) / crossAxisCount;
                  const textAreaHeight =
                      72.0; // sedikit lebih tinggi untuk info lokasi
                  final mainAxisExtent = columnWidth + textAreaHeight;

                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                      mainAxisExtent: mainAxisExtent,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) =>
                          _buildCatalogGridCardDisplay(displayItems[i]),
                      childCount: displayItems.length,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOfficeFilterChips() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _officeFilterChip(null, 'Semua', Icons.apps_rounded),
            ..._offices.map(
              (o) =>
                  _officeFilterChip(o, o.officeName, Icons.location_on_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _officeFilterChip(
    AssetOfficeModel? office,
    String label,
    IconData icon,
  ) {
    final selected = _filterOffice?.id == office?.id;
    const color = Color(0xFF4F46E5);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() => _filterOffice = office);
          _loadCatalog();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? color : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : const Color(0xFFE5E7EB),
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: color.withOpacity(0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: selected ? Colors.white : color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF374151),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyCatalog() => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 48,
              color: Color(0xFF6366F1),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Belum Ada Barang',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _canManageStock
                ? 'Tambahkan barang via tab "Kelola Stok"'
                : 'Belum ada barang yang tersedia',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    ),
  );

  Widget _buildCatalogGridCardDisplay(_CatalogDisplayItem display) {
    final item = display.primary;
    final c = item.categoryColor;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c.withOpacity(0.18), c.withOpacity(0.06)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: item.hasGambar
                  ? _AssetThumbImage(itemId: item.id)
                  : Center(child: Icon(item.categoryIcon, color: c, size: 32)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.namaBarang,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1F2937),
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                // Kalau merged (semua lokasi): tampil per lokasi ringkas
                if (display.isMerged)
                  ...display.allItems.map(
                    (loc) => Text(
                      '${loc.officeName ?? "-"}: ${loc.stok}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: loc.stok <= 5
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF16A34A),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: display.isLowStock
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Stok ${display.totalStok}',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: display.isLowStock
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF16A34A),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── TAB 2: Pengajuan Saya ────────────────────────────────────────────────
  Widget _buildMyRequestsTab() {
    if (_isLoadingRequests) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF1769AA)),
      );
    }
    if (_myRequests.isEmpty) return _buildEmptyRequests();

    return RefreshIndicator(
      onRefresh: _loadMyRequests,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        itemCount: _myRequests.length,
        itemBuilder: (_, i) => _buildRequestCard(_myRequests[i]),
      ),
    );
  }

  Widget _buildRequestCard(AssetRequestModel req) {
    final kategori = AssetCategoryX.fromApi(req.kategori);
    final status = AssetStatusX.fromApi(req.status);
    final c = kategori.color;
    final sc = status.color;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [c.withOpacity(0.10), c.withOpacity(0.02)],
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: c.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(kategori.icon, size: 15, color: c),
                ),
                const SizedBox(width: 8),
                Text(
                  kategori.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: c,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: sc.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(status.icon, size: 11, color: sc),
                      const SizedBox(width: 4),
                      Text(
                        status.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: sc,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  req.namaBarang,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1F2937),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Jumlah: ${req.jumlah}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 11,
                      color: Colors.grey[500],
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Diajukan ${DateFormat('dd MMM yyyy').format(req.tanggalPengajuan)}',
                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                    ),
                  ],
                ),
                if (req.tanggalKembali != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.assignment_return_rounded,
                        size: 11,
                        color: Colors.grey[500],
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Dikembalikan ${DateFormat('dd MMM yyyy').format(req.tanggalKembali!)}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ],
                if (req.catatan?.isNotEmpty == true) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      req.catatan!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF374151),
                      ),
                    ),
                  ),
                ],
                if (status == AssetStatus.rejected &&
                    req.rejectionReason != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 13,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            req.rejectionReason!,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFFB91C1C),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyRequests() => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.receipt_long_rounded,
              size: 48,
              color: Color(0xFF6366F1),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Belum Ada Pengajuan',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Ajukan peminjaman atau pengambilan barang via tombol +',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    ),
  );

  // ── TAB: Ajukan Inventaris (semua user) ──────────────────────────────────
  Widget _buildAvailableInventoryTab() {
    if (_isLoadingAvailableInventory) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF0EA5E9)),
      );
    }
    if (_availableInventoryItems.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadAvailableInventoryItems,
        child: ListView(children: [_buildEmptyAvailableInventory()]),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAvailableInventoryItems,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        itemCount: _availableInventoryItems.length,
        itemBuilder: (_, i) =>
            _buildAvailableInventoryCard(_availableInventoryItems[i]),
      ),
    );
  }

  Widget _buildEmptyAvailableInventory() => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2FE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.devices_other_rounded,
              size: 48,
              color: Color(0xFF0EA5E9),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Belum Ada Barang Tersedia',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Barang Inventaris yang berstatus Tersedia akan muncul di sini.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    ),
  );

  Widget _buildAvailableInventoryCard(InventoryItemModel item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: const Color(0xFF0EA5E9).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                item.kategoriIcon,
                color: const Color(0xFF0EA5E9),
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.namaBarang,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1F2937),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.kodeAset} • ${item.kategori}',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                  ),
                  if (item.officeName != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.officeName!,
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          _openInventoryRequestForm(presetItem: item),
                      icon: const Icon(Icons.send_rounded, size: 15),
                      label: const Text('Ajukan Peminjaman'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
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

  // ── TAB: Inventaris Saya (semua user) ────────────────────────────────────
  Widget _buildMyInventoryRequestsTab() {
    if (_isLoadingMyInventoryRequests) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF0EA5E9)),
      );
    }
    if (_myInventoryRequests.isEmpty && _myNewItemRequests.isEmpty) {
      return RefreshIndicator(
        onRefresh: () async {
          await _loadMyInventoryRequests();
          await _loadNewItemRequests();
        },
        child: ListView(children: [_buildEmptyMyInventoryRequests()]),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await _loadMyInventoryRequests();
        await _loadNewItemRequests();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (_myNewItemRequests.isNotEmpty) ...[
            const Text(
              'Usulan Barang Baru',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Color(0xFF142A44),
              ),
            ),
            const SizedBox(height: 10),
            ..._myNewItemRequests.map(_buildNewItemRequestCard),
            const SizedBox(height: 18),
          ],
          ..._myInventoryRequests.map(_buildMyInventoryRequestCard),
        ],
      ),
    );
  }

  String _newRequestField(Map<String, dynamic> item, String key) =>
      (item[key] ?? item[key[0].toLowerCase() + key.substring(1)] ?? '')
          .toString();

  Widget _buildNewItemRequestCard(
    Map<String, dynamic> item, {
    bool review = false,
  }) {
    final status = _newRequestField(item, 'Status');
    final nama = _newRequestField(item, 'NamaBarang');
    final catatan = _newRequestField(item, 'Catatan');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFD8E9FA)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.add_box_outlined, color: Color(0xFF1769AA)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    nama,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF142A44),
                    ),
                  ),
                ),
                Text(
                  status,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1769AA),
                  ),
                ),
              ],
            ),
            if (review) Text(_newRequestField(item, 'UserName')),
            if (catatan.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(catatan),
            ],
            const SizedBox(height: 6),
            Text(
              'Rencana: ${_newRequestField(item, 'TanggalPinjam').split('T').first} – '
              '${_newRequestField(item, 'TanggalRencanaKembali').split('T').first}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
            if (!review && status == 'Approved')
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Disetujui sebagai usulan; barang belum otomatis tersedia.',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                ),
              ),
            if (!review && status == 'Rejected')
              Text('Alasan: ${_newRequestField(item, 'RejectionReason')}'),
            if (review) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => _reviewNewItem(item, false),
                    child: const Text('Tolak'),
                  ),
                  FilledButton(
                    onPressed: () => _reviewNewItem(item, true),
                    child: const Text('Setujui Usulan'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _reviewNewItem(Map<String, dynamic> item, bool approve) async {
    String? reason;
    if (!approve) {
      final ctrl = TextEditingController();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tolak usulan barang?'),
          content: TextField(
            controller: ctrl,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Alasan penolakan'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tolak'),
            ),
          ],
        ),
      );
      reason = ctrl.text.trim();
      Future.delayed(const Duration(milliseconds: 350), ctrl.dispose);
      if (confirmed != true || reason.isEmpty) return;
    }
    final id = int.tryParse(_newRequestField(item, 'Id'));
    if (id == null) return;
    final result = await InventoryService.reviewNewItemRequest(
      id: id,
      reviewedBy: widget.userId,
      status: approve ? 'Approved' : 'Rejected',
      rejectionReason: reason,
    );
    if (!mounted) return;
    _snack(result.message, err: !result.success);
    if (result.success) _loadNewItemRequests();
  }

  Widget _buildEmptyMyInventoryRequests() => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2FE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.receipt_long_rounded,
              size: 48,
              color: Color(0xFF0EA5E9),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Belum Ada Pengajuan Inventaris',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Ajukan peminjaman barang Inventaris via tab "Ajukan Inventaris"',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    ),
  );

  Widget _buildMyInventoryRequestCard(InventoryRequestModel req) {
    final Color statusColor = req.isApproved
        ? const Color(0xFF10B981)
        : req.isRejected
        ? const Color(0xFFEF4444)
        : const Color(0xFFD97706);
    final String statusLabel = req.isApproved
        ? 'Disetujui'
        : req.isRejected
        ? 'Ditolak'
        : 'Menunggu';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    req.namaBarang,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1F2937),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            if (req.kodeAset != null) ...[
              const SizedBox(height: 3),
              Text(
                req.kodeAset!,
                style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.date_range_rounded,
                  size: 11,
                  color: Colors.grey[500],
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Durasi: ${DateFormat('dd MMM yyyy').format(req.tanggalPinjam)} '
                    '→ ${DateFormat('dd MMM yyyy').format(req.tanggalRencanaKembali)}',
                    style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (req.catatan?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  req.catatan!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ],
            if (req.isRejected && req.rejectionReason != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        req.rejectionReason!,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (req.isApproved) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _downloadingInventoryLetterId == req.id
                      ? null
                      : () => _downloadInventoryLetter(req),
                  icon: _downloadingInventoryLetterId == req.id
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.description_rounded, size: 16),
                  label: const Text('Unduh Surat'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0EA5E9),
                    side: const BorderSide(color: Color(0xFF0EA5E9)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── TAB 3: Kelola Stok ───────────────────────────────────────────────────
  Widget _buildStockManagementTab() {
    if (_isLoadingStock) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFEA580C)),
      );
    }
    if (_allItems.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadAllItems,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [_buildStockHeader(), _buildEmptyStock()],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAllItems,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        itemCount: _allItems.length + 1,
        itemBuilder: (_, i) =>
            i == 0 ? _buildStockHeader() : _buildStockCard(_allItems[i - 1]),
      ),
    );
  }

  Widget _buildStockHeader() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_allItems.length} barang dalam katalog stok',
          style: const TextStyle(
            color: Color(0xFF64748B),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _openStockForm(),
            icon: const Icon(Icons.add_rounded, size: 19),
            label: const Text('Tambah Barang'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1769AA),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildEmptyStock() => Padding(
    padding: const EdgeInsets.all(40),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF4FF),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.warehouse_rounded,
            size: 48,
            color: Color(0xFF1769AA),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Belum Ada Barang',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF142A44),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Tambahkan barang via tombol "Tambah Barang"',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey[500]),
        ),
      ],
    ),
  );

  Widget _buildStockCard(AssetItemModel item) {
    final lowStock = item.stok <= 5;
    final c = item.categoryColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD8E9FA)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [c.withOpacity(0.18), c.withOpacity(0.06)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: item.hasGambar
                      ? _AssetThumbImage(itemId: item.id)
                      : Icon(item.categoryIcon, color: c, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.namaBarang,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF142A44),
                              ),
                            ),
                          ),
                          if (!item.aktif)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey[200],
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Nonaktif',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: Colors.grey[600],
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.kategori,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: c,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (item.deskripsi?.isNotEmpty == true) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.deskripsi!,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: lowStock
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 13,
                        color: lowStock
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF16A34A),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Stok: ${item.stok}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: lowStock
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _iconBtn(
                  item.aktif
                      ? Icons.toggle_on_rounded
                      : Icons.toggle_off_rounded,
                  item.aktif ? const Color(0xFF10B981) : Colors.grey[400]!,
                  30,
                  () => _toggleAktif(item),
                ),
                const SizedBox(width: 6),
                _iconBtn(
                  Icons.edit_outlined,
                  const Color(0xFF1769AA),
                  19,
                  () => _openStockForm(existing: item),
                ),
                const SizedBox(width: 6),
                _iconBtn(
                  Icons.delete_outline_rounded,
                  Colors.red[400]!,
                  19,
                  () => _deleteStockItem(item),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _iconBtn(
    IconData icon,
    Color color,
    double size,
    VoidCallback onTap,
  ) => Material(
    color: color.withOpacity(0.1),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: size, color: color),
      ),
    ),
  );

  // ── TAB 4: Laporan (Head HRD only) ───────────────────────────────────────
  Widget _buildReportTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: _heroGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.description_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Laporan Asset Karyawan',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Pilih periode kerja & karyawan untuk unduh laporan .pdf',
                        style: TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const Text(
            '1. Pilih Periode Kerja',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          _isLoadingReportPeriods
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                )
              : _reportPeriods.isEmpty
              ? _reportEmptyHint(
                  'Belum ada periode kerja. Atur dulu di menu Kelola Kalender → Periode.',
                )
              : _buildReportPeriodDropdown(),

          if (_selectedReportPeriod != null) ...[
            const SizedBox(height: 20),
            const Text(
              '2. Pilih Karyawan',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Hanya karyawan dengan pengajuan disetujui pada periode ini.',
              style: TextStyle(fontSize: 11, color: Colors.grey[500]),
            ),
            const SizedBox(height: 10),
            _isLoadingReportEmployees
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF4F46E5),
                      ),
                    ),
                  )
                : _reportEmployees.isEmpty
                ? _reportEmptyHint(
                    'Tidak ada karyawan dengan transaksi disetujui pada periode ini.',
                  )
                : _buildReportEmployeeList(),
          ],

          const SizedBox(height: 24),

          if (_selectedReportPeriod != null &&
              _selectedReportEmployee != null) ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isGeneratingReport ? null : _generateReport,
                icon: _isGeneratingReport
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  _isGeneratingReport
                      ? 'Membuat laporan...'
                      : 'Unduh Laporan (.pdf)',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _reportEmptyHint(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE5E7EB)),
    ),
    child: Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 17, color: Colors.grey[500]),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
        ),
      ],
    ),
  );

  Widget _buildReportPeriodDropdown() {
    // Pakai id (int) sebagai value dropdown, BUKAN objek model langsung —
    // karena AssetReportPeriodModel tidak override ==/hashCode, jadi
    // setiap reload list bikin objek baru yang identity-nya beda walau
    // datanya sama, menyebabkan assertion error "should be exactly one item".
    final selectedId = _selectedReportPeriod?.id;
    final validIds = _reportPeriods.map((p) => p.id).toSet();
    final dropdownValue = (selectedId != null && validIds.contains(selectedId))
        ? selectedId
        : null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: dropdownValue,
          isExpanded: true,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          itemHeight: 56,
          hint: const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text(
              'Pilih periode...',
              style: TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
            ),
          ),
          selectedItemBuilder: (context) => _reportPeriods
              .map(
                (p) => Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    p.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          items: _reportPeriods
              .map(
                (p) => DropdownMenuItem(
                  value: p.id,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        p.label,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (p.keterangan?.isNotEmpty == true)
                        Text(
                          p.keterangan!,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.grey[500],
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                    ],
                  ),
                ),
              )
              .toList(),
          onChanged: (selectedPeriodId) {
            if (selectedPeriodId == null) return;
            final period = _reportPeriods.firstWhere(
              (p) => p.id == selectedPeriodId,
            );
            _loadReportEmployees(period);
          },
        ),
      ),
    );
  }

  Widget _buildReportEmployeeList() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: _reportEmployees.asMap().entries.map((entry) {
          final i = entry.key;
          final emp = entry.value;
          final selected = _selectedReportEmployee?.userId == emp.userId;
          return Column(
            children: [
              if (i > 0) const Divider(height: 1, indent: 56),
              InkWell(
                onTap: () => setState(() => _selectedReportEmployee = emp),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  color: selected
                      ? const Color(0xFF4F46E5).withOpacity(0.06)
                      : Colors.transparent,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: selected
                            ? const Color(0xFF4F46E5)
                            : Colors.grey[200],
                        child: Text(
                          emp.name.isNotEmpty ? emp.name[0].toUpperCase() : '?',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : Colors.grey[600],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              emp.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (emp.jobPosition?.isNotEmpty == true)
                              Text(
                                emp.jobPosition!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[500],
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${emp.jumlahTransaksi} transaksi',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Lihat Detail',
                        icon: const Icon(
                          Icons.visibility_outlined,
                          size: 19,
                          color: Color(0xFF6B7280),
                        ),
                        onPressed: () => _showReportDetail(emp),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF4F46E5),
                          size: 18,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  // ── TAB 5: Inventaris (Head HRD only) ────────────────────────────────────
  Widget _buildInventoryTab() {
    return RefreshIndicator(
      onRefresh: () async {
        await _loadInventoryItems();
        await _loadNewItemRequests();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (_pendingNewItemRequests.isNotEmpty) ...[
            const Text(
              'Usulan Barang Baru',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF142A44),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Persetujuan ini tidak otomatis menyerahkan barang.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            ..._pendingNewItemRequests.map(
              (item) => _buildNewItemRequestCard(item, review: true),
            ),
            const SizedBox(height: 20),
          ],
          // ── Header Inventaris: ringkasan total barang ────────────────────
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1769AA), Color(0xFF124F82)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.inventory_2_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Inventaris Kantor',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_inventoryItems.length} barang terdaftar',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _openInventoryForm(),
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('Tambah Inventaris'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1769AA),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ── Filter status ──────────────────────────────────────────────
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _inventoryFilterChip(null, 'Semua', const Color(0xFF1769AA)),
                _inventoryFilterChip(
                  'Tersedia',
                  'Tersedia',
                  const Color(0xFF10B981),
                ),
                _inventoryFilterChip(
                  'Dipinjam',
                  'Dipinjam',
                  const Color(0xFF1769AA),
                ),
                _inventoryFilterChip('Rusak', 'Rusak', const Color(0xFFF59E0B)),
                _inventoryFilterChip(
                  'Hilang',
                  'Hilang',
                  const Color(0xFFEF4444),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (_isLoadingInventory)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF1769AA)),
              ),
            )
          else if (_inventoryItems.isEmpty)
            _buildEmptyInventory()
          else
            ..._inventoryItems.map(_buildInventoryCard),
        ],
      ),
    );
  }

  Widget _inventoryFilterChip(String? status, String label, Color color) {
    final selected = _inventoryStatusFilter == status;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() => _inventoryStatusFilter = status);
          _loadInventoryItems();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? color : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : const Color(0xFFE5E7EB),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : const Color(0xFF374151),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyInventory() => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2FE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.inventory_rounded,
              size: 48,
              color: Color(0xFF0EA5E9),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Belum Ada Barang Inventaris',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tambahkan via tombol "Tambah Inventaris"',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    ),
  );

  Widget _buildInventoryCard(InventoryItemModel item) {
    final c = item.dipinjam ? const Color(0xFF1769AA) : item.statusColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD8E9FA)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [c.withOpacity(0.18), c.withOpacity(0.06)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: item.hasGambar
                      ? _InventoryThumbImage(itemId: item.id)
                      : Icon(item.kategoriIcon, color: c, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.namaBarang,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.kodeAset} • ${item.kategori}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.grey[500],
                        ),
                      ),
                      if (item.merk?.isNotEmpty == true)
                        Text(
                          item.merk!,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey[400],
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    item.status,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: c,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (item.dipinjam && item.penanggungJawabName != null)
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.person_rounded,
                      size: 13,
                      color: Colors.grey[500],
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Dipegang: ${item.penanggungJawabName}${item.penanggungJawabJob != null ? " (${item.penanggungJawabJob})" : ""}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF374151),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (item.tersedia)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openAssignSheet(item),
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 14,
                      ),
                      label: const Text(
                        'Serahkan',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1769AA),
                        side: const BorderSide(color: Color(0xFF1769AA)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                if (item.dipinjam) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _returnInventoryItem(item),
                      icon: const Icon(
                        Icons.assignment_return_rounded,
                        size: 14,
                      ),
                      label: const Text(
                        'Tarik',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1769AA),
                        side: const BorderSide(color: Color(0xFF1769AA)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _exportingItemId == item.id
                          ? null
                          : () => _exportHandoverDoc(item),
                      icon: _exportingItemId == item.id
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded, size: 14),
                      label: Text(
                        _exportingItemId == item.id ? '...' : 'Export PDF',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1769AA),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _iconBtn(
                  Icons.history_rounded,
                  Colors.grey[600]!,
                  18,
                  () => _showHandoverLog(item),
                ),
                _iconBtn(
                  Icons.report_problem_outlined,
                  Colors.orange[700]!,
                  18,
                  () => _markConditionDialog(item),
                ),
                _iconBtn(
                  Icons.edit_outlined,
                  const Color(0xFF1769AA),
                  18,
                  () => _openInventoryForm(existing: item),
                ),
                _iconBtn(
                  Icons.delete_outline_rounded,
                  Colors.red[400]!,
                  18,
                  () => _deleteInventoryItem(item),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InventoryThumbImage extends StatefulWidget {
  final int itemId;
  const _InventoryThumbImage({required this.itemId});

  @override
  State<_InventoryThumbImage> createState() => _InventoryThumbImageState();
}

class _InventoryThumbImageState extends State<_InventoryThumbImage> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await InventoryService.getItemImage(id: widget.itemId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) {
          _bytes = Uint8List.fromList(res.data!);
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_bytes == null) {
      return Icon(Icons.broken_image_outlined, color: Colors.grey[400]);
    }
    return Image.memory(
      _bytes!,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
  }
}

class _AssetThumbImage extends StatefulWidget {
  final int itemId;
  const _AssetThumbImage({required this.itemId});

  @override
  State<_AssetThumbImage> createState() => _AssetThumbImageState();
}

class _AssetThumbImageState extends State<_AssetThumbImage> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await AssetService.getItemImage(id: widget.itemId);
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) {
          _bytes = Uint8List.fromList(res.data!);
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_bytes == null) {
      return Icon(Icons.broken_image_outlined, color: Colors.grey[400]);
    }
    return Image.memory(
      _bytes!,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
  }
}

// ── Bottom Sheet Form Pengajuan ─────────────────────────────────────────────
class _AssetRequestForm extends StatefulWidget {
  final String userId;
  final List<AssetItemModel> catalogItems;
  final List<AssetCategoryModel> categories;
  final List<AssetOfficeModel> offices;
  final VoidCallback onSubmitted;

  const _AssetRequestForm({
    required this.userId,
    required this.catalogItems,
    required this.categories,
    required this.offices,
    required this.onSubmitted,
  });

  @override
  State<_AssetRequestForm> createState() => _AssetRequestFormState();
}

class _AssetRequestFormState extends State<_AssetRequestForm> {
  AssetCategory _kategori = AssetCategory.dipinjam;
  AssetOfficeModel? _selectedOffice;
  AssetItemModel? _selectedItem;
  int _jumlah = 1;
  final _catatanCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _catatanCtrl.dispose();
    super.dispose();
  }

  List<AssetItemModel> get _filteredItems => _selectedOffice == null
      ? []
      : widget.catalogItems
            .where((i) => i.officeLocationId == _selectedOffice!.id)
            .toList();

  Future<void> _submit() async {
    if (_selectedOffice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih lokasi kantor terlebih dahulu')),
      );
      return;
    }
    if (_selectedItem == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih barang terlebih dahulu')),
      );
      return;
    }
    setState(() => _isSubmitting = true);

    final res = await AssetService.createRequest(
      userId: widget.userId,
      assetItemId: _selectedItem!.id,
      kategori: _kategori.apiValue,
      jumlah: _jumlah,
      catatan: _catatanCtrl.text.trim().isEmpty
          ? null
          : _catatanCtrl.text.trim(),
    );

    if (!mounted) return;

    if (res.success) {
      Navigator.pop(context);
      final autoApproved = res.data?['autoApproved'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  autoApproved
                      ? 'Pengajuan otomatis disetujui'
                      : 'Pengajuan berhasil dikirim',
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
      widget.onSubmitted();
    } else {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _kategori.color;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: _heroGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.add_shopping_cart_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ajukan Asset',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF142A44),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Pilih barang sesuai kebutuhan kerja Anda',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFD8E9FA)),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                children: [
                  // ── Jenis Pengajuan ────────────────────────────────────
                  const Text(
                    'Jenis Pengajuan',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildKategoriChip(
                          AssetCategory.dipinjam,
                          'Dipinjam',
                          'Wajib dikembalikan',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildKategoriChip(
                          AssetCategory.diambil,
                          'Diambil',
                          'Habis pakai',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Pilih Lokasi Kantor ────────────────────────────────
                  const Text(
                    'Lokasi Kantor',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih kantor untuk melihat stok barang yang tersedia.',
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F9FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD8E9FA)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<AssetOfficeModel>(
                        value: _selectedOffice,
                        isExpanded: true,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        hint: Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 18,
                              color: Colors.grey[400],
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Pilih lokasi kantor...',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[500],
                                ),
                              ),
                            ),
                          ],
                        ),
                        items: widget.offices
                            .map(
                              (o) => DropdownMenuItem(
                                value: o,
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.location_on_rounded,
                                      size: 16,
                                      color: Color(0xFF1769AA),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        o.officeName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() {
                          _selectedOffice = v;
                          _selectedItem = null;
                          _jumlah = 1;
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── Pilih Barang ───────────────────────────────────────
                  const Text(
                    'Pilih Barang',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _selectedOffice == null ? null : _showItemPicker,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedOffice == null
                            ? const Color(0xFFF1F5F9)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 18,
                            color: _selectedOffice == null
                                ? Colors.grey[300]
                                : _selectedItem == null
                                ? Colors.grey[400]
                                : c,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _selectedOffice == null
                                  ? 'Pilih lokasi kantor dulu'
                                  : _selectedItem?.namaBarang ??
                                        'Pilih barang dari katalog',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _selectedItem == null
                                    ? FontWeight.w400
                                    : FontWeight.w700,
                                color: _selectedOffice == null
                                    ? Colors.grey[400]
                                    : _selectedItem == null
                                    ? Colors.grey[500]
                                    : const Color(0xFF1F2937),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: _selectedOffice == null
                                ? Colors.grey[300]
                                : Colors.grey[400],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_selectedItem != null) ...[
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 12,
                            color: Colors.grey[500],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_selectedOffice?.officeName ?? "-"} • Stok tersedia: ${_selectedItem!.stok}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // ── Jumlah ─────────────────────────────────────────────
                  const Text(
                    'Jumlah',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _qtyButton(Icons.remove_rounded, () {
                        if (_jumlah > 1) setState(() => _jumlah--);
                      }),
                      Container(
                        width: 60,
                        alignment: Alignment.center,
                        child: Text(
                          '$_jumlah',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      _qtyButton(Icons.add_rounded, () {
                        final max = _selectedItem?.stok ?? 999;
                        if (_jumlah < max) setState(() => _jumlah++);
                      }),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Catatan ────────────────────────────────────────────
                  const Text(
                    'Catatan / Keperluan',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _catatanCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Contoh: untuk presentasi klien...',
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                ],
              ),
            ),

            // ── Submit Button ──────────────────────────────────────────
            Container(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                12 + MediaQuery.of(context).padding.bottom,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: Color(0xFFD8E9FA))),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1769AA),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text(
                          'Kirim Pengajuan',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKategoriChip(AssetCategory kat, String label, String sub) {
    final selected = _kategori == kat;
    final c = kat.color;
    return GestureDetector(
      onTap: () => setState(() {
        _kategori = kat;
        _selectedItem = null;
        _jumlah = 1;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? c.withOpacity(0.08) : const Color(0xFFF5F9FF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? c : const Color(0xFFD8E9FA),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(kat.icon, color: selected ? c : Colors.grey[400], size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: selected ? c : Colors.grey[700],
              ),
            ),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 10, color: Colors.grey[500])),
          ],
        ),
      ),
    );
  }

  Widget _qtyButton(IconData icon, VoidCallback onTap) => Material(
    color: const Color(0xFFF8FAFC),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Icon(icon, size: 16, color: const Color(0xFF374151)),
      ),
    ),
  );

  void _showItemPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Row(
                children: [
                  const Text(
                    'Pilih Barang',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          size: 12,
                          color: Color(0xFF4F46E5),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _selectedOffice?.officeName ?? '',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _filteredItems.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Tidak ada barang di lokasi ini',
                        style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: _filteredItems.length,
                      itemBuilder: (_, i) {
                        final item = _filteredItems[i];
                        final ic = item.categoryColor;
                        return Material(
                          color: Colors.transparent,
                          child: ListTile(
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    ic.withOpacity(0.18),
                                    ic.withOpacity(0.06),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: item.hasGambar
                                  ? _AssetThumbImage(itemId: item.id)
                                  : Icon(
                                      item.categoryIcon,
                                      color: ic,
                                      size: 19,
                                    ),
                            ),
                            title: Text(
                              item.namaBarang,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              'Stok: ${item.stok}',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[500],
                              ),
                            ),
                            onTap: () {
                              setState(() {
                                _selectedItem = item;
                                _jumlah = 1;
                              });
                              Navigator.pop(context);
                            },
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

// ── Bottom Sheet Form Tambah/Edit Barang ────────────────────────────────────
class _StockItemForm extends StatefulWidget {
  final String userId;
  final AssetItemModel? existing;
  final List<AssetCategoryModel> categories;
  final List<AssetOfficeModel> offices;
  final VoidCallback onSaved;
  final VoidCallback onCategoryChanged;

  const _StockItemForm({
    required this.userId,
    this.existing,
    required this.categories,
    required this.offices,
    required this.onSaved,
    required this.onCategoryChanged,
  });

  @override
  State<_StockItemForm> createState() => _StockItemFormState();
}

class _StockItemFormState extends State<_StockItemForm> {
  late final TextEditingController _namaCtrl;
  late final TextEditingController _stokCtrl;
  late final TextEditingController _deskripsiCtrl;
  AssetCategoryModel? _kategori;
  AssetOfficeModel? _office;
  bool _isSaving = false;
  Uint8List? _pickedImageBytes;
  String? _pickedImageFileName;
  bool _hadExistingImage = false;
  bool _imageChanged = false;

  bool get isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _namaCtrl = TextEditingController(text: widget.existing?.namaBarang ?? '');
    _stokCtrl = TextEditingController(
      text: widget.existing?.stok.toString() ?? '',
    );
    _deskripsiCtrl = TextEditingController(
      text: widget.existing?.deskripsi ?? '',
    );

    if (widget.existing?.kategoriId != null) {
      _kategori =
          widget.categories
              .where((c) => c.id == widget.existing!.kategoriId)
              .isNotEmpty
          ? widget.categories.firstWhere(
              (c) => c.id == widget.existing!.kategoriId,
            )
          : (widget.categories.isNotEmpty ? widget.categories.first : null);
    } else {
      _kategori = widget.categories.isNotEmpty ? widget.categories.first : null;
    }

    if (widget.existing?.officeLocationId != null) {
      _office =
          widget.offices
              .where((o) => o.id == widget.existing!.officeLocationId)
              .isNotEmpty
          ? widget.offices.firstWhere(
              (o) => o.id == widget.existing!.officeLocationId,
            )
          : (widget.offices.isNotEmpty ? widget.offices.first : null);
    } else {
      _office = widget.offices.isNotEmpty ? widget.offices.first : null;
    }

    _hadExistingImage = widget.existing?.hasGambar ?? false;
    if (_hadExistingImage) _loadExistingImage();
  }

  Future<void> _loadExistingImage() async {
    final res = await AssetService.getItemImage(id: widget.existing!.id);
    if (mounted && res.success && res.data != null) {
      setState(() => _pickedImageBytes = Uint8List.fromList(res.data!));
    }
  }

  @override
  void dispose() {
    _namaCtrl.dispose();
    _stokCtrl.dispose();
    _deskripsiCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Pilih sumber gambar',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Kamera'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeri'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (source == null) return;

    try {
      final img = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 80,
      );
      if (img == null) return;
      final bytes = await img.readAsBytes();
      setState(() {
        _pickedImageBytes = bytes;
        _pickedImageFileName = img.name.isNotEmpty ? img.name : 'gambar.jpg';
        _imageChanged = true;
      });
    } catch (e) {
      _snack('Gagal memilih gambar: $e');
    }
  }

  void _removeImage() => setState(() {
    _pickedImageBytes = null;
    _pickedImageFileName = null;
    _imageChanged = true;
  });

  Future<void> _addNewCategory() async {
    final namaCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Tambah Kategori Baru'),
        content: TextField(
          controller: namaCtrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Contoh: Kendaraan',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    if (saved == true && namaCtrl.text.trim().isNotEmpty) {
      final res = await AssetService.createCategory(
        userId: widget.userId,
        namaKategori: namaCtrl.text.trim(),
      );
      if (mounted) {
        _snack(res.message, err: !res.success);
        if (res.success) widget.onCategoryChanged();
      }
    }
    namaCtrl.dispose();
  }

  Future<void> _save() async {
    final nama = _namaCtrl.text.trim();
    final stokStr = _stokCtrl.text.trim();

    if (nama.isEmpty) {
      _snack('Nama barang wajib diisi');
      return;
    }
    if (_kategori == null) {
      _snack('Pilih kategori terlebih dahulu');
      return;
    }
    if (_office == null) {
      _snack('Pilih lokasi kantor terlebih dahulu');
      return;
    }
    final stok = int.tryParse(stokStr);
    if (stok == null || stok < 0) {
      _snack('Jumlah stok tidak valid');
      return;
    }

    setState(() => _isSaving = true);

    if (isEdit) {
      final res = await AssetService.updateItem(
        id: widget.existing!.id,
        userId: widget.userId,
        namaBarang: nama,
        kategoriId: _kategori!.id,
        officeLocationId: _office!.id,
        deskripsi: _deskripsiCtrl.text.trim().isEmpty
            ? null
            : _deskripsiCtrl.text.trim(),
        stok: stok,
        gantiGambar: _imageChanged,
        gambarBytes: _imageChanged ? _pickedImageBytes : null,
        gambarFileName: _pickedImageFileName,
      );
      if (!mounted) return;
      if (res.success) {
        Navigator.pop(context);
        widget.onSaved();
      } else {
        setState(() => _isSaving = false);
        _snack(res.message);
      }
    } else {
      final res = await AssetService.createItem(
        userId: widget.userId,
        namaBarang: nama,
        kategoriId: _kategori!.id,
        officeLocationId: _office!.id,
        deskripsi: _deskripsiCtrl.text.trim().isEmpty
            ? null
            : _deskripsiCtrl.text.trim(),
        stok: stok,
        gambarBytes: _pickedImageBytes,
        gambarFileName: _pickedImageFileName,
      );
      if (!mounted) return;
      if (res.success) {
        Navigator.pop(context);
        widget.onSaved();
      } else {
        setState(() => _isSaving = false);
        _snack(res.message);
      }
    }
  }

  void _snack(String msg, {bool err = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.all(16),
          backgroundColor: err ? const Color(0xFFEF4444) : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isEdit ? Icons.edit_rounded : Icons.add_box_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    isEdit ? 'Edit Barang' : 'Tambah Barang Baru',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Foto Barang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildImagePicker(),
                    const SizedBox(height: 16),
                    const Text(
                      'Nama Barang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _namaCtrl,
                      decoration: _inputDecoration(
                        'Contoh: Laptop Lenovo ThinkPad',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Lokasi Kantor',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Stok barang ini khusus untuk kantor yang dipilih.',
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                    const SizedBox(height: 8),
                    widget.offices.isEmpty
                        ? Text(
                            'Memuat daftar kantor...',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[500],
                            ),
                          )
                        : DropdownButtonFormField<AssetOfficeModel>(
                            value: _office,
                            decoration: _inputDecoration(null),
                            items: widget.offices
                                .map(
                                  (o) => DropdownMenuItem(
                                    value: o,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.location_on_outlined,
                                          size: 16,
                                          color: Color(0xFF4F46E5),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          o.officeName,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _office = v),
                          ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Kategori',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _addNewCategory,
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 15,
                          ),
                          label: const Text(
                            'Baru',
                            style: TextStyle(fontSize: 12),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF4F46E5),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    widget.categories.isEmpty
                        ? Text(
                            'Belum ada kategori — tambah dulu',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[500],
                            ),
                          )
                        : DropdownButtonFormField<AssetCategoryModel>(
                            value: _kategori,
                            decoration: _inputDecoration(null),
                            items: widget.categories
                                .map(
                                  (cat) => DropdownMenuItem(
                                    value: cat,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          cat.icon,
                                          size: 16,
                                          color: cat.color,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          cat.namaKategori,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _kategori = v),
                          ),
                    const SizedBox(height: 16),
                    const Text(
                      'Jumlah Stok',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _stokCtrl,
                      keyboardType: TextInputType.number,
                      decoration: _inputDecoration('Contoh: 10'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Deskripsi (opsional)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _deskripsiCtrl,
                      maxLines: 2,
                      decoration: _inputDecoration('Contoh: i5, 16GB RAM'),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          isEdit ? 'Simpan Perubahan' : 'Tambah Barang',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePicker() {
    final hasImage = _pickedImageBytes != null;
    return GestureDetector(
      onTap: _pickImage,
      child: Container(
        width: double.infinity,
        height: 150,
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: hasImage
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_pickedImageBytes!, fit: BoxFit.cover),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: GestureDetector(
                      onTap: _removeImage,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_a_photo_outlined,
                    size: 34,
                    color: Colors.grey[400],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap untuk tambah foto',
                    style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                ],
              ),
      ),
    );
  }

  InputDecoration _inputDecoration(String? hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.all(12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFEA580C), width: 1.5),
    ),
  );
}

// ── Bottom Sheet Form Tambah/Edit Barang Inventaris ─────────────────────────
class _InventoryItemForm extends StatefulWidget {
  final String userId;
  final InventoryItemModel? existing;
  final List<AssetOfficeModel> offices;
  final VoidCallback onSaved;

  const _InventoryItemForm({
    required this.userId,
    this.existing,
    required this.offices,
    required this.onSaved,
  });

  @override
  State<_InventoryItemForm> createState() => _InventoryItemFormState();
}

class _InventoryItemFormState extends State<_InventoryItemForm> {
  late final TextEditingController _kodeAsetCtrl;
  late final TextEditingController _namaCtrl;
  late final TextEditingController _kategoriCtrl;
  late final TextEditingController _merkCtrl;
  late final TextEditingController _serialCtrl;
  late final TextEditingController _spesifikasiCtrl;
  late final TextEditingController _hargaCtrl;
  AssetOfficeModel? _office;
  String _kondisi = 'Baik';
  DateTime? _tanggalPembelian;
  bool _isSaving = false;
  Uint8List? _pickedImageBytes;
  String? _pickedImageFileName;
  bool _imageChanged = false;

  bool get isEdit => widget.existing != null;

  static const _kategoriPreset = [
    'Laptop',
    'Printer',
    'Mouse',
    'Monitor',
    'Keyboard',
    'Handphone',
    'Kamera',
    'Lainnya',
  ];

  @override
  void initState() {
    super.initState();
    _kodeAsetCtrl = TextEditingController(
      text: widget.existing?.kodeAset ?? '',
    );
    _namaCtrl = TextEditingController(text: widget.existing?.namaBarang ?? '');
    _kategoriCtrl = TextEditingController(
      text: widget.existing?.kategori ?? '',
    );
    _merkCtrl = TextEditingController(text: widget.existing?.merk ?? '');
    _serialCtrl = TextEditingController(
      text: widget.existing?.serialNumber ?? '',
    );
    _spesifikasiCtrl = TextEditingController(
      text: widget.existing?.spesifikasi ?? '',
    );
    _hargaCtrl = TextEditingController(
      text: widget.existing?.hargaBeli?.toStringAsFixed(0) ?? '',
    );
    _kondisi = widget.existing?.kondisi ?? 'Baik';
    _tanggalPembelian = widget.existing?.tanggalPembelian;

    if (widget.existing?.officeLocationId != null) {
      _office =
          widget.offices
              .where((o) => o.id == widget.existing!.officeLocationId)
              .isNotEmpty
          ? widget.offices.firstWhere(
              (o) => o.id == widget.existing!.officeLocationId,
            )
          : (widget.offices.isNotEmpty ? widget.offices.first : null);
    } else {
      _office = widget.offices.isNotEmpty ? widget.offices.first : null;
    }

    if (widget.existing?.hasGambar == true) _loadExistingImage();
  }

  Future<void> _loadExistingImage() async {
    final res = await InventoryService.getItemImage(id: widget.existing!.id);
    if (mounted && res.success && res.data != null) {
      setState(() => _pickedImageBytes = Uint8List.fromList(res.data!));
    }
  }

  @override
  void dispose() {
    _kodeAsetCtrl.dispose();
    _namaCtrl.dispose();
    _kategoriCtrl.dispose();
    _merkCtrl.dispose();
    _serialCtrl.dispose();
    _spesifikasiCtrl.dispose();
    _hargaCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Kamera'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeri'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (source == null) return;

    try {
      final img = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 80,
      );
      if (img == null) return;
      final bytes = await img.readAsBytes();
      setState(() {
        _pickedImageBytes = bytes;
        _pickedImageFileName = img.name.isNotEmpty ? img.name : 'gambar.jpg';
        _imageChanged = true;
      });
    } catch (e) {
      _snack('Gagal memilih gambar: $e');
    }
  }

  Future<void> _pickTanggalPembelian() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggalPembelian ?? DateTime.now(),
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _tanggalPembelian = picked);
  }

  Future<void> _save() async {
    final kodeAset = _kodeAsetCtrl.text.trim();
    final nama = _namaCtrl.text.trim();
    final kategori = _kategoriCtrl.text.trim();

    if (kodeAset.isEmpty) return _snack('Kode aset wajib diisi');
    if (nama.isEmpty) return _snack('Nama barang wajib diisi');
    if (kategori.isEmpty) return _snack('Kategori wajib diisi');
    if (_office == null) return _snack('Pilih lokasi kantor terlebih dahulu');

    final harga = _hargaCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_hargaCtrl.text.trim());

    setState(() => _isSaving = true);

    if (isEdit) {
      final res = await InventoryService.updateItem(
        id: widget.existing!.id,
        userId: widget.userId,
        kodeAset: kodeAset,
        namaBarang: nama,
        kategori: kategori,
        officeLocationId: _office!.id,
        merk: _merkCtrl.text.trim().isEmpty ? null : _merkCtrl.text.trim(),
        serialNumber: _serialCtrl.text.trim().isEmpty
            ? null
            : _serialCtrl.text.trim(),
        spesifikasi: _spesifikasiCtrl.text.trim().isEmpty
            ? null
            : _spesifikasiCtrl.text.trim(),
        kondisi: _kondisi,
        tanggalPembelian: _tanggalPembelian,
        hargaBeli: harga,
        gantiGambar: _imageChanged,
        gambarBytes: _imageChanged ? _pickedImageBytes : null,
        gambarFileName: _pickedImageFileName,
      );
      _handleResult(res.success, res.message);
    } else {
      final res = await InventoryService.createItem(
        userId: widget.userId,
        kodeAset: kodeAset,
        namaBarang: nama,
        kategori: kategori,
        officeLocationId: _office!.id,
        merk: _merkCtrl.text.trim().isEmpty ? null : _merkCtrl.text.trim(),
        serialNumber: _serialCtrl.text.trim().isEmpty
            ? null
            : _serialCtrl.text.trim(),
        spesifikasi: _spesifikasiCtrl.text.trim().isEmpty
            ? null
            : _spesifikasiCtrl.text.trim(),
        kondisi: _kondisi,
        tanggalPembelian: _tanggalPembelian,
        hargaBeli: harga,
        gambarBytes: _pickedImageBytes,
        gambarFileName: _pickedImageFileName,
      );
      _handleResult(res.success, res.message);
    }
  }

  void _handleResult(bool success, String message) {
    if (!mounted) return;
    if (success) {
      Navigator.pop(context);
      widget.onSaved();
    } else {
      setState(() => _isSaving = false);
      _snack(message);
    }
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0EA5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isEdit ? Icons.edit_rounded : Icons.add_box_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    isEdit ? 'Edit Inventaris' : 'Tambah Inventaris',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Foto Barang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildImagePicker(),
                    const SizedBox(height: 16),
                    const Text(
                      'Kode Aset',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _kodeAsetCtrl,
                      decoration: _inputDecoration('Contoh: LPT-001'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Nama Barang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _namaCtrl,
                      decoration: _inputDecoration(
                        'Contoh: Laptop Dell Latitude 5420',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Kategori',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _kategoriPreset
                          .map(
                            (k) => GestureDetector(
                              onTap: () =>
                                  setState(() => _kategoriCtrl.text = k),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: _kategoriCtrl.text == k
                                      ? const Color(0xFF0EA5E9)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  k,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: _kategoriCtrl.text == k
                                        ? Colors.white
                                        : const Color(0xFF374151),
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _kategoriCtrl,
                      decoration: _inputDecoration('Atau ketik kategori lain'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Lokasi Kantor',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    widget.offices.isEmpty
                        ? Text(
                            'Memuat daftar kantor...',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[500],
                            ),
                          )
                        : DropdownButtonFormField<AssetOfficeModel>(
                            value: _office,
                            decoration: _inputDecoration(null),
                            items: widget.offices
                                .map(
                                  (o) => DropdownMenuItem(
                                    value: o,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.location_on_outlined,
                                          size: 16,
                                          color: Color(0xFF0EA5E9),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          o.officeName,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _office = v),
                          ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Merk',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _merkCtrl,
                                decoration: _inputDecoration('Dell, HP...'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Serial Number',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _serialCtrl,
                                decoration: _inputDecoration('SN-xxxxx'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Spesifikasi (opsional)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _spesifikasiCtrl,
                      maxLines: 2,
                      decoration: _inputDecoration('i5, 16GB RAM, 512GB SSD'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Kondisi',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      // BUG lama: daftar cuma 3 opsi, padahal _markConditionDialog
                      // (tombol "Tandai Kondisi") bisa menyetel kondisi ke 'Hilang'
                      // juga — begitu aset ditandai Hilang lalu dibuka Edit Barang,
                      // dropdown ini crash karena value 'Hilang' tidak ada di items.
                      value: _kondisi,
                      decoration: _inputDecoration(null),
                      items: const [
                        DropdownMenuItem(value: 'Baik', child: Text('Baik')),
                        DropdownMenuItem(
                          value: 'Rusak Ringan',
                          child: Text('Rusak Ringan'),
                        ),
                        DropdownMenuItem(
                          value: 'Rusak Berat',
                          child: Text('Rusak Berat'),
                        ),
                        DropdownMenuItem(
                          value: 'Hilang',
                          child: Text('Hilang'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _kondisi = v ?? 'Baik'),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Tgl Pembelian (opsional)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              GestureDetector(
                                onTap: _pickTanggalPembelian,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Text(
                                    _tanggalPembelian != null
                                        ? DateFormat(
                                            'dd/MM/yyyy',
                                          ).format(_tanggalPembelian!)
                                        : 'Pilih tanggal',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: _tanggalPembelian != null
                                          ? const Color(0xFF1F2937)
                                          : Colors.grey[500],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Harga Beli (opsional)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _hargaCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _inputDecoration('Rp'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          isEdit ? 'Simpan Perubahan' : 'Tambah Barang',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePicker() {
    final hasImage = _pickedImageBytes != null;
    return GestureDetector(
      onTap: _pickImage,
      child: Container(
        width: double.infinity,
        height: 150,
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: hasImage
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_pickedImageBytes!, fit: BoxFit.cover),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _pickedImageBytes = null;
                        _pickedImageFileName = null;
                        _imageChanged = true;
                      }),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_a_photo_outlined,
                    size: 34,
                    color: Colors.grey[400],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap untuk tambah foto',
                    style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                ],
              ),
      ),
    );
  }

  InputDecoration _inputDecoration(String? hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.all(12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF0EA5E9), width: 1.5),
    ),
  );
}

// ── Bottom Sheet Serahkan Barang ke Karyawan ─────────────────────────────────
// ── Bottom Sheet Serahkan Barang ke Karyawan (2 pihak: Penanggung Jawab +
// Admin Inventaris, dipilih per-transaksi oleh Head HRD) ───────────────────
class _InventoryAssignSheet extends StatefulWidget {
  final String userId;
  final InventoryItemModel item;
  final VoidCallback onDone;

  const _InventoryAssignSheet({
    required this.userId,
    required this.item,
    required this.onDone,
  });

  @override
  State<_InventoryAssignSheet> createState() => _InventoryAssignSheetState();
}

class _InventoryAssignSheetState extends State<_InventoryAssignSheet> {
  List<InventoryEligibleUserModel> _users = [];
  InventoryEligibleUserModel? _selectedPic;
  InventoryEligibleUserModel? _autoAdmin;
  bool _isLoadingAutoAdmin = true;
  String? _autoAdminError;
  final _catatanCtrl = TextEditingController();
  bool _isLoading = true;
  bool _isSaving = false;
  String _searchPic = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final picFuture = InventoryService.getAllActiveEmployees(
      userId: widget.userId,
    );
    final adminFuture = InventoryService.getAutoAdminInventaris(
      userId: widget.userId,
      kategori: widget.item.kategori,
    );

    final picRes = await picFuture;
    final adminRes = await adminFuture;

    if (mounted) {
      setState(() {
        if (picRes.success && picRes.data != null) _users = picRes.data!;
        if (adminRes.success && adminRes.data != null) {
          _autoAdmin = adminRes.data;
        } else {
          _autoAdminError = adminRes.message;
        }
        _isLoading = false;
        _isLoadingAutoAdmin = false;
      });
    }
  }

  @override
  void dispose() {
    _catatanCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_selectedPic == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih penanggung jawab terlebih dahulu')),
      );
      return;
    }
    if (_autoAdmin == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _autoAdminError ??
                'Admin Inventaris untuk kategori ini belum diatur',
          ),
        ),
      );
      return;
    }
    setState(() => _isSaving = true);
    final res = await InventoryService.assign(
      inventoryItemId: widget.item.id,
      penanggungJawabUserId: _selectedPic!.userId,
      adminInventarisUserId: _autoAdmin!.userId,
      catatan: _catatanCtrl.text.trim().isEmpty
          ? null
          : _catatanCtrl.text.trim(),
      userId: widget.userId,
    );
    if (!mounted) return;
    if (res.success) {
      Navigator.pop(context);
      widget.onDone();
    } else {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  Widget _buildAutoAdminCard() {
    const color = Color(0xFF0EA5E9);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '2. Admin Inventaris (otomatis sesuai kategori)',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        if (_isLoadingAutoAdmin)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            ),
          )
        else if (_autoAdmin == null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 16,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _autoAdminError ??
                        'Admin Inventaris untuk kategori "${widget.item.kategori}" belum diatur. '
                            'Set organization karyawan terkait menjadi "IT & Admin Inventaris 1" (Laptop/Mouse/Keyboard/Monitor) '
                            'atau "IT & Admin Inventaris 2" (lainnya).',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: color,
                  child: Text(
                    _autoAdmin!.name.isNotEmpty
                        ? _autoAdmin!.name[0].toUpperCase()
                        : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _autoAdmin!.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_autoAdmin!.jobPosition != null)
                        Text(
                          _autoAdmin!.jobPosition!,
                          style: const TextStyle(fontSize: 11),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.lock_outline_rounded, size: 16, color: color),
              ],
            ),
          ),
      ],
    );
  }

  Widget _userPickerList({
    required String title,
    required List<InventoryEligibleUserModel> users,
    required InventoryEligibleUserModel? selected,
    required ValueChanged<InventoryEligibleUserModel> onSelect,
    required Color color,
    required String searchQuery,
    required ValueChanged<String> onSearchChanged,
    String? emptyHint,
  }) {
    final filtered = searchQuery.isEmpty
        ? users
        : users.where((u) {
            final q = searchQuery.toLowerCase();
            return u.name.toLowerCase().contains(q) ||
                (u.jobPosition?.toLowerCase().contains(q) ?? false);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        // Search field
        TextField(
          onChanged: onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Cari nama karyawan...',
            hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: Colors.grey[400],
            ),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: color, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (users.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: Colors.grey[500],
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    emptyHint ?? 'Tidak ada data',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ),
              ],
            ),
          )
        else if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                'Tidak ditemukan: "$searchQuery"',
                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
              ),
            ),
          )
        else
          ...filtered.map((u) {
            final isSelected = selected?.userId == u.userId;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? color.withOpacity(0.06)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? color : const Color(0xFFE2E8F0),
                ),
              ),
              child: ListTile(
                onTap: () => onSelect(u),
                leading: CircleAvatar(
                  backgroundColor: isSelected ? color : Colors.grey[300],
                  child: Text(
                    u.name.isNotEmpty ? u.name[0].toUpperCase() : '?',
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.grey[700],
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                title: Text(
                  u.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: u.jobPosition != null
                    ? Text(u.jobPosition!, style: const TextStyle(fontSize: 11))
                    : null,
                trailing: isSelected
                    ? Icon(Icons.check_circle_rounded, color: color)
                    : null,
              ),
            );
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Serahkan Barang',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${widget.item.namaBarang} (${widget.item.kodeAset})',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF6366F1),
                      ),
                    )
                  : ListView(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      children: [
                        _userPickerList(
                          title: '1. Pilih Penanggung Jawab',
                          users: _users,
                          selected: _selectedPic,
                          onSelect: (u) => setState(() => _selectedPic = u),
                          color: const Color(0xFF6366F1),
                          searchQuery: _searchPic,
                          onSearchChanged: (v) =>
                              setState(() => _searchPic = v),
                        ),
                        const SizedBox(height: 20),
                        _buildAutoAdminCard(),
                        const SizedBox(height: 20),
                        const Text(
                          'Catatan (opsional)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _catatanCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            hintText: 'Keperluan, kondisi saat serah terima...',
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0),
                              ),
                            ),
                            contentPadding: const EdgeInsets.all(12),
                          ),
                        ),
                      ],
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text(
                          'Serahkan Barang',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InventoryHandoverLogSheet extends StatefulWidget {
  final InventoryItemModel item;
  const _InventoryHandoverLogSheet({required this.item});

  @override
  State<_InventoryHandoverLogSheet> createState() =>
      _InventoryHandoverLogSheetState();
}

class _InventoryHandoverLogSheetState
    extends State<_InventoryHandoverLogSheet> {
  List<InventoryHandoverLogModel> _logs = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await InventoryService.getHandoverLog(
      inventoryItemId: widget.item.id,
    );
    if (mounted) {
      setState(() {
        if (res.success && res.data != null) _logs = res.data!;
        _isLoading = false;
      });
    }
  }

  Color _aksiColor(String aksi) {
    switch (aksi) {
      case 'Serah Terima':
        return const Color(0xFF6366F1);
      case 'Ditarik':
        return const Color(0xFF10B981);
      case 'Hilang':
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  IconData _aksiIcon(String aksi) {
    switch (aksi) {
      case 'Serah Terima':
        return Icons.person_add_alt_1_rounded;
      case 'Ditarik':
        return Icons.assignment_return_rounded;
      case 'Hilang':
        return Icons.error_outline_rounded;
      default:
        return Icons.report_problem_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Riwayat Serah Terima',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${widget.item.namaBarang} (${widget.item.kodeAset})',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF0EA5E9),
                      ),
                    )
                  : _logs.isEmpty
                  ? Center(
                      child: Text(
                        'Belum ada riwayat',
                        style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      itemCount: _logs.length,
                      itemBuilder: (_, i) {
                        final log = _logs[i];
                        final c = _aksiColor(log.aksi);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.withOpacity(0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: c.withOpacity(0.15)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(_aksiIcon(log.aksi), size: 18, color: c),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      log.aksi,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: c,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    if (log.penanggungJawabName != null)
                                      Text(
                                        'Penanggung jawab: ${log.penanggungJawabName}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF374151),
                                        ),
                                      ),
                                    if (log.catatan?.isNotEmpty == true)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          log.catatan!,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${DateFormat('dd MMM yyyy, HH:mm').format(log.tanggal)} • oleh ${log.createdByName ?? log.createdBy}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey[500],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogDisplayItem {
  final AssetItemModel primary; // untuk gambar & icon
  final List<AssetItemModel> allItems; // semua lokasi
  final bool isMerged;

  _CatalogDisplayItem.single(AssetItemModel item)
    : primary = item,
      allItems = [item],
      isMerged = false;

  _CatalogDisplayItem.merged(List<AssetItemModel> items)
    : primary = items.first,
      allItems = items,
      isMerged = items.length > 1;

  int get totalStok => allItems.fold(0, (s, i) => s + i.stok);

  String get stokLabel {
    if (!isMerged) return 'Stok ${allItems.first.stok}';
    return allItems.map((i) => '${i.officeName ?? "-"}: ${i.stok}').join(' • ');
  }

  bool get isLowStock => totalStok <= 5;
}

class _InventoryRequestForm extends StatefulWidget {
  final String userId;
  final List<InventoryItemModel> availableItems;
  final InventoryItemModel? presetItem;
  final VoidCallback onSubmitted;

  const _InventoryRequestForm({
    required this.userId,
    required this.availableItems,
    this.presetItem,
    required this.onSubmitted,
  });

  @override
  State<_InventoryRequestForm> createState() => _InventoryRequestFormState();
}

class _InventoryRequestFormState extends State<_InventoryRequestForm> {
  InventoryItemModel? _selectedItem;
  bool _requestNewItem = false;
  final _newItemCtrl = TextEditingController();
  DateTime? _tanggalPinjam = DateTime.now();
  DateTime? _tanggalRencanaKembali;
  final _catatanCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _selectedItem = widget.presetItem;
  }

  @override
  void dispose() {
    _newItemCtrl.dispose();
    _catatanCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isPinjam}) async {
    final initial =
        (isPinjam ? _tanggalPinjam : _tanggalRencanaKembali) ??
        _tanggalPinjam ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isPinjam) {
        _tanggalPinjam = picked;
      } else {
        _tanggalRencanaKembali = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (_requestNewItem && _newItemCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi nama barang yang ingin diajukan')),
      );
      return;
    }
    if (!_requestNewItem && _selectedItem == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih barang Inventaris terlebih dahulu'),
        ),
      );
      return;
    }
    if (_tanggalPinjam == null || _tanggalRencanaKembali == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih tanggal pinjam dan rencana kembali'),
        ),
      );
      return;
    }
    if (!_tanggalRencanaKembali!.isAfter(_tanggalPinjam!)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tanggal rencana kembali harus setelah tanggal pinjam'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final catatan = _catatanCtrl.text.trim().isEmpty
        ? null
        : _catatanCtrl.text.trim();
    final res = _requestNewItem
        ? await InventoryService.createNewItemRequest(
            userId: widget.userId,
            namaBarang: _newItemCtrl.text.trim(),
            tanggalPinjam: _tanggalPinjam!,
            tanggalRencanaKembali: _tanggalRencanaKembali!,
            catatan: catatan,
          )
        : await InventoryService.createInventoryRequest(
            inventoryItemId: _selectedItem!.id,
            userId: widget.userId,
            tanggalPinjam: _tanggalPinjam!,
            tanggalRencanaKembali: _tanggalRencanaKembali!,
            catatan: catatan,
          );

    if (!mounted) return;

    if (res.success) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
      widget.onSubmitted();
    } else {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1769AA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.devices_other_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pinjam Inventaris',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF142A44),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Pinjam barang tersedia atau usulkan barang baru',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFD8E9FA)),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  const Text(
                    'Barang',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  if (widget.presetItem == null) ...[
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text('Barang tersedia'),
                        ),
                        ButtonSegment(value: true, label: Text('Barang baru')),
                      ],
                      selected: {_requestNewItem},
                      onSelectionChanged: (value) => setState(() {
                        _requestNewItem = value.first;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_requestNewItem)
                    TextField(
                      controller: _newItemCtrl,
                      maxLength: 200,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: 'Contoh: Laptop desain grafis',
                        helperText:
                            'Usulan akan ditinjau HRD; belum otomatis dipinjamkan.',
                        helperMaxLines: 2,
                        filled: true,
                        fillColor: const Color(0xFFF5F9FF),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    )
                  else if (widget.presetItem != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F9FF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFD8E9FA)),
                      ),
                      child: Text(
                        '${widget.presetItem!.namaBarang} (${widget.presetItem!.kodeAset})',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F9FF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFD8E9FA)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<InventoryItemModel>(
                          value: _selectedItem,
                          isExpanded: true,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          hint: Text(
                            'Pilih barang...',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[500],
                            ),
                          ),
                          items: widget.availableItems
                              .map(
                                (i) => DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    '${i.namaBarang} (${i.kodeAset})',
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _selectedItem = v),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),

                  const Text(
                    'Durasi Peminjaman',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _pickDate(isPinjam: true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F9FF),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFD8E9FA),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 15,
                                  color: Colors.grey[500],
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Tanggal Pinjam',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: Colors.grey[500],
                                        ),
                                      ),
                                      Text(
                                        _tanggalPinjam != null
                                            ? DateFormat(
                                                'dd MMM yyyy',
                                              ).format(_tanggalPinjam!)
                                            : 'Pilih tanggal',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: _tanggalPinjam != null
                                              ? const Color(0xFF142A44)
                                              : Colors.grey[400],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _pickDate(isPinjam: false),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F9FF),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFD8E9FA),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 15,
                                  color: Colors.grey[500],
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Rencana Kembali',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: Colors.grey[500],
                                        ),
                                      ),
                                      Text(
                                        _tanggalRencanaKembali != null
                                            ? DateFormat(
                                                'dd MMM yyyy',
                                              ).format(_tanggalRencanaKembali!)
                                            : 'Pilih tanggal',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: _tanggalRencanaKembali != null
                                              ? const Color(0xFF142A44)
                                              : Colors.grey[400],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  const Text(
                    'Catatan (Opsional)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _catatanCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Tambahkan catatan jika perlu',
                      filled: true,
                      fillColor: const Color(0xFFF5F9FF),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                12 + MediaQuery.of(context).padding.bottom,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFD8E9FA))),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1769AA),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text(
                          'Ajukan Peminjaman',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssetReportDetailSheet extends StatelessWidget {
  final AssetReportDetailResult result;

  const _AssetReportDetailSheet({required this.result});

  String _translateStatus(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
        return 'Disetujui';
      case 'dikembalikan':
        return 'Dikembalikan';
      case 'rejected':
        return 'Ditolak';
      case 'pending':
        return 'Menunggu';
      default:
        return status.isEmpty ? '-' : status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = result.header;
    final details = result.details;
    const c = Color(0xFF4F46E5);

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: _heroGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.description_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          header.namaKaryawan,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (header.jobPosition?.isNotEmpty == true)
                          Text(
                            header.jobPosition!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey[500],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.withOpacity(0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _detailInfoRow(
                          'Periode',
                          '${DateFormat('dd MMM yyyy').format(header.tanggalMulai)} '
                              '- ${DateFormat('dd MMM yyyy').format(header.tanggalSelesai)}',
                        ),
                        if (header.organization?.isNotEmpty == true)
                          _detailInfoRow('Departemen', header.organization!),
                        _detailInfoRow('Total Transaksi', '${details.length}'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Riwayat Transaksi',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (details.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Tidak ada transaksi pada periode ini.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    )
                  else
                    ...details.map(
                      (item) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.namaBarang,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    _translateStatus(item.status),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: c,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.jenis == 'diambil' ? 'Diambil' : 'Dipinjam'} • '
                              '${item.jumlah} unit'
                              '${item.kategori?.isNotEmpty == true ? ' • ${item.kategori}' : ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.grey[600],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${DateFormat('dd MMM yyyy').format(item.approvedAt)}'
                              '${item.officeName?.isNotEmpty == true ? ' • ${item.officeName}' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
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

  Widget _detailInfoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1F2937),
            ),
          ),
        ),
      ],
    ),
  );
}
