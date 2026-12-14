// lib/Screen HRD/Home/teguranhrd.dart
// ignore_for_file: deprecated_member_use, use_build_context_synchronously

import 'dart:io';
import 'package:absensikaryawan/Services/teguran_service.dart';
import 'package:absensikaryawan/Services/teguran_excel_export.dart';
import 'package:absensikaryawan/Screen%20User/Screen%20HRD/hrd_employee_service.dart';
import 'package:absensikaryawan/models/employee_models.dart';
import 'package:absensikaryawan/utils/web_file_download.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TeguranHrdScreen extends StatefulWidget {
  const TeguranHrdScreen({super.key});

  @override
  State<TeguranHrdScreen> createState() => _TeguranHrdScreenState();
}

class _TeguranHrdScreenState extends State<TeguranHrdScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  String? _hrdUserId;
  String? _hrdUserName;

  List<EmployeeApiData> _allActiveEmployees = [];
  bool _loadingEmployees = true;

  List<TeguranData> _allTeguran = [];
  bool _loadingList = true;
  bool _exportingExcel = false;
  String _searchKeyword = '';
  String _levelFilter = 'Semua';

  static const _levelFilters = ['Semua', 'Verbal', 'SP1', 'SP2', 'SP3'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadHrdIdentity().then((_) {
      _loadEmployees();
      _loadTeguranList();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadHrdIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    _hrdUserId = prefs.getString('UserID');
    _hrdUserName = prefs.getString('Name');
  }

  Future<void> _loadEmployees() async {
    setState(() => _loadingEmployees = true);
    try {
      final res = await HrdEmployeeService.getEmployeeList(
        status: 'Aktif',
        pageSize: 1000,
      );
      if (res.success && res.data != null) {
        _allActiveEmployees = res.data!.data;
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingEmployees = false);
  }

  Future<void> _loadTeguranList() async {
    setState(() => _loadingList = true);
    if (_hrdUserId == null || _hrdUserId!.isEmpty) {
      setState(() => _loadingList = false);
      return;
    }
    final list = await TeguranService.getAllTeguran(_hrdUserId!);
    if (!mounted) return;
    setState(() {
      _allTeguran = list;
      _loadingList = false;
    });
  }

  List<TeguranData> get _filteredTeguran {
    final q = _searchKeyword.trim().toLowerCase();
    return _allTeguran.where((t) {
      final matchesLevel = _levelFilter == 'Semua' || t.level == _levelFilter;
      final matchesSearch =
          q.isEmpty ||
          (t.userName ?? '').toLowerCase().contains(q) ||
          t.judul.toLowerCase().contains(q) ||
          t.noSurat.toLowerCase().contains(q);
      return matchesLevel && matchesSearch;
    }).toList();
  }

  Future<void> _exportAllTeguranExcel() async {
    if (_exportingExcel) return;
    if (_hrdUserId == null || _hrdUserId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sesi HRD tidak tersedia. Login ulang.')),
      );
      return;
    }
    setState(() => _exportingExcel = true);
    try {
      // Ambil ulang dari server supaya ekspor tidak memakai daftar UI yang
      // mungkin sedang difilter atau belum diperbarui.
      final warnings = await TeguranService.getAllTeguran(
        _hrdUserId!,
        throwOnError: true,
      );
      final employees = <EmployeeApiData>[];
      for (var page = 1; ; page++) {
        final response = await HrdEmployeeService.getEmployeeList(
          page: page,
          pageSize: 200,
          forceRefresh: true,
        );
        if (!response.success || response.data == null) {
          throw Exception('Daftar karyawan gagal dimuat: ${response.message}');
        }
        employees.addAll(response.data!.data);
        if (page >= response.data!.totalPages || response.data!.data.isEmpty) {
          break;
        }
      }
      final bytes = TeguranExcelExport.build(
        employees: employees,
        warnings: warnings,
      );
      if (bytes == null) throw Exception('File Excel gagal dibuat.');
      final fileName =
          'Rekap_Teguran_Semua_Karyawan_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
      if (kIsWeb) {
        downloadFileWeb(fileName, bytes);
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        await OpenFile.open(file.path);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Rekap ${warnings.length} teguran berhasil dibuat.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal ekspor teguran: $e')));
      }
    } finally {
      if (mounted) setState(() => _exportingExcel = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F9FF),
      appBar: AppBar(
        title: const Text(
          'Teguran Karyawan',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xFF142A44),
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Color(0xFF142A44)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: const Color(0xFF1769AA),
          unselectedLabelColor: Colors.black54,
          indicatorColor: const Color(0xFF1769AA),
          tabs: const [
            Tab(text: 'Buat Teguran'),
            Tab(text: 'Daftar Teguran'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _CreateTeguranTab(
            allActiveEmployees: _allActiveEmployees,
            loadingEmployees: _loadingEmployees,
            hrdUserId: _hrdUserId,
            hrdUserName: _hrdUserName,
            onCreated: _loadTeguranList,
          ),
          _buildListTab(),
        ],
      ),
    );
  }

  Widget _buildListTab() {
    return RefreshIndicator(
      onRefresh: _loadTeguranList,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Rekap seluruh karyawan',
                    style: TextStyle(
                      color: const Color(0xFF142A44),
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportingExcel ? null : _exportAllTeguranExcel,
                  icon: _exportingExcel
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_download_outlined, size: 18),
                  label: Text(_exportingExcel ? 'Menyiapkan' : 'Export Excel'),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Ekspor mencakup semua karyawan dan seluruh teguran, tanpa filter tampilan.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Cari karyawan, judul, atau nomor surat',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                ),
              ),
              onChanged: (v) => setState(() => _searchKeyword = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _levelFilters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final lvl = _levelFilters[i];
                  final selected = _levelFilter == lvl;
                  return ChoiceChip(
                    label: Text(lvl),
                    selected: selected,
                    selectedColor: const Color(0xFFEAF4FF),
                    backgroundColor: Colors.white,
                    side: BorderSide(
                      color: selected
                          ? const Color(0xFF1769AA)
                          : const Color(0xFFD8E9FA),
                    ),
                    labelStyle: TextStyle(
                      color: selected
                          ? const Color(0xFF1769AA)
                          : const Color(0xFF64748B),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    onSelected: (_) => setState(() => _levelFilter = lvl),
                  );
                },
              ),
            ),
          ),
          Expanded(
            child: _loadingList
                ? const Center(child: CircularProgressIndicator())
                : _filteredTeguran.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 100),
                      Center(
                        child: Text(
                          'Belum ada teguran yang dibuat.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: _filteredTeguran.length,
                    itemBuilder: (context, i) => _TeguranListCard(
                      data: _filteredTeguran[i],
                      currentUserId: _hrdUserId ?? '',
                      onUpdated: _loadTeguranList,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab: Buat Teguran
// ─────────────────────────────────────────────────────────────────────────────

class _CreateTeguranTab extends StatefulWidget {
  final List<EmployeeApiData> allActiveEmployees;
  final bool loadingEmployees;
  final String? hrdUserId;
  final String? hrdUserName;
  final VoidCallback onCreated;

  const _CreateTeguranTab({
    required this.allActiveEmployees,
    required this.loadingEmployees,
    required this.hrdUserId,
    required this.hrdUserName,
    required this.onCreated,
  });

  @override
  State<_CreateTeguranTab> createState() => _CreateTeguranTabState();
}

class _CreateTeguranTabState extends State<_CreateTeguranTab> {
  final _formKey = GlobalKey<FormState>();
  final _searchController = TextEditingController();
  final _judulController = TextEditingController();
  final _deskripsiController = TextEditingController();

  final List<EmployeeApiData> _selectedEmployees = [];
  String _level = 'SP1';
  DateTime _tanggal = DateTime.now();
  bool _submitting = false;

  static const _levels = ['Verbal', 'SP1', 'SP2', 'SP3'];

  @override
  void dispose() {
    _searchController.dispose();
    _judulController.dispose();
    _deskripsiController.dispose();
    super.dispose();
  }

  List<EmployeeApiData> get _filteredEmployees {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return widget.allActiveEmployees;
    return widget.allActiveEmployees.where((e) {
      return e.name.toLowerCase().contains(q) ||
          (e.department ?? '').toLowerCase().contains(q) ||
          (e.jobPosition ?? '').toLowerCase().contains(q);
    }).toList();
  }

  Color _colorForLevel(String level) {
    switch (level) {
      case 'SP1':
        return Colors.orange;
      case 'SP2':
        return Colors.deepOrange;
      case 'SP3':
        return Colors.red;
      default:
        return Colors.blueAccent;
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _tanggal = picked);
  }

  Future<void> _submit() async {
    if (_selectedEmployees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih minimal 1 karyawan yang akan ditegur.'),
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);

    // Buat 1 teguran (1 surat) per karyawan — judul/deskripsi/level/tanggal
    // sama untuk semua, tapi tetap N baris teguran terpisah (N no_surat, N
    // notifikasi, N PDF), bukan 1 surat gabungan.
    final failedNames = <String>[];
    for (final emp in _selectedEmployees) {
      final result = await TeguranService.createTeguran(
        userId: emp.userId,
        level: _level,
        judul: _judulController.text.trim(),
        deskripsi: _deskripsiController.text.trim(),
        tanggal: _tanggal,
        issuedBy: widget.hrdUserId,
        issuedByName: widget.hrdUserName,
      );
      if (!result.success) failedNames.add(emp.name);
    }

    if (!mounted) return;
    setState(() => _submitting = false);

    final total = _selectedEmployees.length;
    final successCount = total - failedNames.length;
    final message = failedNames.isEmpty
        ? (total > 1
              ? 'Berhasil membuat $total teguran.'
              : 'Teguran berhasil dibuat.')
        : '$successCount/$total teguran berhasil dibuat. Gagal: ${failedNames.join(', ')}';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: failedNames.isEmpty ? Colors.green : Colors.orange,
      ),
    );

    if (failedNames.isEmpty) {
      setState(() {
        _selectedEmployees.clear();
        _searchController.clear();
        _judulController.clear();
        _deskripsiController.clear();
        _level = 'SP1';
        _tanggal = DateTime.now();
      });
      widget.onCreated();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1769AA), Color(0xFF124F82)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Buat teguran baru',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Pilih karyawan, tentukan level, lalu lengkapi isi teguran.',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Pilih Karyawan',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Cari nama karyawan...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            if (widget.loadingEmployees)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_selectedEmployees.isNotEmpty) ...[
                Text(
                  '${_selectedEmployees.length} karyawan dipilih — teguran ini akan dibuat terpisah untuk masing-masing (1 surat per orang).',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _selectedEmployees
                      .map(
                        (emp) => Chip(
                          backgroundColor: const Color(0xFFEFF6FF),
                          label: Text(
                            emp.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                          deleteIcon: const Icon(Icons.close, size: 16),
                          onDeleted: () =>
                              setState(() => _selectedEmployees.remove(emp)),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                constraints: const BoxConstraints(maxHeight: 280),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD8E9FA)),
                ),
                child: _filteredEmployees.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Karyawan tidak ditemukan.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: Material(
                          color: Colors.white,
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: _filteredEmployees.length,
                            itemBuilder: (context, i) {
                              final emp = _filteredEmployees[i];
                              final isSelected = _selectedEmployees.any(
                                (e) => e.userId == emp.userId,
                              );
                              return CheckboxListTile(
                                value: isSelected,
                                activeColor: const Color(0xFF1769AA),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 3,
                                ),
                                title: Text(
                                  emp.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF142A44),
                                  ),
                                ),
                                subtitle: Text(
                                  [emp.jobPosition, emp.department]
                                      .where((e) => (e ?? '').isNotEmpty)
                                      .join(' • '),
                                ),
                                onChanged: (checked) => setState(() {
                                  if (checked == true) {
                                    _selectedEmployees.add(emp);
                                  } else {
                                    _selectedEmployees.removeWhere(
                                      (e) => e.userId == emp.userId,
                                    );
                                  }
                                }),
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
            const SizedBox(height: 20),

            const Text(
              'Level Teguran',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _levels.map((lvl) {
                final selected = _level == lvl;
                final color = _colorForLevel(lvl);
                return ChoiceChip(
                  label: Text(lvl),
                  selected: selected,
                  selectedColor: color.withOpacity(0.18),
                  labelStyle: TextStyle(
                    color: selected ? color : Colors.black87,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                  onSelected: (_) => setState(() => _level = lvl),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            const Text(
              'Judul',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _judulController,
              decoration: InputDecoration(
                hintText: 'Contoh: Terlambat Masuk Kerja',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                ),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Judul wajib diisi.' : null,
            ),
            const SizedBox(height: 20),

            const Text(
              'Deskripsi',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deskripsiController,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: 'Jelaskan detail pelanggaran / alasan teguran...',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                ),
              ),
            ),
            const SizedBox(height: 20),

            const Text(
              'Tanggal',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: _pickDate,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD8E9FA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                      color: Colors.grey,
                    ),
                    const SizedBox(width: 10),
                    Text(DateFormat('d MMMM yyyy', 'id_ID').format(_tanggal)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1769AA),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Kirim Teguran',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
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

// ─────────────────────────────────────────────────────────────────────────────
// Card list item
// ─────────────────────────────────────────────────────────────────────────────

class _TeguranListCard extends StatefulWidget {
  final TeguranData data;
  final String currentUserId;
  final VoidCallback onUpdated;

  const _TeguranListCard({
    required this.data,
    required this.currentUserId,
    required this.onUpdated,
  });

  @override
  State<_TeguranListCard> createState() => _TeguranListCardState();
}

class _TeguranListCardState extends State<_TeguranListCard> {
  bool _downloading = false;
  bool _deleting = false;

  TeguranData get data => widget.data;

  Future<void> _showEditSheet() async {
    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) =>
          _EditTeguranSheet(data: data, currentUserId: widget.currentUserId),
    );
    if (updated == true) widget.onUpdated();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus teguran?'),
        content: Text(
          'Teguran "${data.judul}" untuk ${data.userName ?? data.userId} '
          'akan dihapus permanen. Surat teguran ini juga tidak dapat diunduh lagi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    final result = await TeguranService.deleteTeguran(
      id: data.id,
      deletedBy: widget.currentUserId,
    );
    if (!mounted) return;
    setState(() => _deleting = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
    if (result.success) widget.onUpdated();
  }

  Future<void> _downloadAndOpenSurat() async {
    setState(() => _downloading = true);
    try {
      final bytes = await TeguranService.downloadTeguranPdf(
        data.id,
        requestUserId: widget.currentUserId,
      );
      final fileName = TeguranService.buildSuratFileName(
        userName: data.userName,
        userId: data.userId,
        level: data.level,
      );

      if (kIsWeb) {
        downloadFileWeb(fileName, bytes);
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);
        await OpenFile.open(file.path);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal membuka surat: $e')));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Color _colorForLevel(String level) {
    switch (level) {
      case 'SP1':
        return Colors.orange;
      case 'SP2':
        return Colors.deepOrange;
      case 'SP3':
        return Colors.red;
      default:
        return Colors.blueAccent;
    }
  }

  IconData _iconForLevel(String level) {
    switch (level) {
      case 'SP1':
        return Icons.warning_amber_rounded;
      case 'SP2':
        return Icons.error_outline;
      case 'SP3':
        return Icons.report;
      default:
        return Icons.record_voice_over;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _colorForLevel(data.level);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFD8E9FA)),
      ),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withOpacity(0.13),
                  child: Icon(_iconForLevel(data.level), color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.userName ?? data.userId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: Color(0xFF142A44),
                        ),
                      ),
                      if ((data.jobPosition ?? '').isNotEmpty ||
                          (data.department ?? '').isNotEmpty)
                        Text(
                          [
                            data.jobPosition,
                            data.department,
                          ].where((e) => (e ?? '').isNotEmpty).join(' • '),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey[600],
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
                    color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    data.level,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              data.judul,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: Color(0xFF142A44),
              ),
            ),
            if ((data.deskripsi ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                data.deskripsi!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.grey[700], fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 13,
                  color: Colors.grey[500],
                ),
                const SizedBox(width: 4),
                Text(
                  DateFormat('d MMM yyyy', 'id_ID').format(data.tanggal),
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
                ),
                const SizedBox(width: 14),
                Icon(
                  Icons.confirmation_number,
                  size: 13,
                  color: Colors.grey[500],
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    data.noSurat,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(height: 1, color: Color(0xFFD8E9FA)),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: _deleting ? null : _showEditSheet,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                TextButton.icon(
                  onPressed: _deleting ? null : _confirmDelete,
                  icon: _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Hapus'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                _downloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton.icon(
                        onPressed: _downloadAndOpenSurat,
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 16,
                        ),
                        label: const Text('Lihat/Unduh Surat'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Edit teguran (bottom sheet)
// ─────────────────────────────────────────────────────────────────────────────

class _EditTeguranSheet extends StatefulWidget {
  final TeguranData data;
  final String currentUserId;

  const _EditTeguranSheet({required this.data, required this.currentUserId});

  @override
  State<_EditTeguranSheet> createState() => _EditTeguranSheetState();
}

class _EditTeguranSheetState extends State<_EditTeguranSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _judulController;
  late final TextEditingController _deskripsiController;
  late String _level;
  late DateTime _tanggal;
  bool _submitting = false;

  static const _levels = ['Verbal', 'SP1', 'SP2', 'SP3'];

  @override
  void initState() {
    super.initState();
    _judulController = TextEditingController(text: widget.data.judul);
    _deskripsiController = TextEditingController(
      text: widget.data.deskripsi ?? '',
    );
    _level = widget.data.level;
    _tanggal = widget.data.tanggal;
  }

  @override
  void dispose() {
    _judulController.dispose();
    _deskripsiController.dispose();
    super.dispose();
  }

  Color _colorForLevel(String level) {
    switch (level) {
      case 'SP1':
        return Colors.orange;
      case 'SP2':
        return Colors.deepOrange;
      case 'SP3':
        return Colors.red;
      default:
        return Colors.blueAccent;
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _tanggal = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);

    final result = await TeguranService.updateTeguran(
      id: widget.data.id,
      updatedBy: widget.currentUserId,
      level: _level,
      judul: _judulController.text.trim(),
      deskripsi: _deskripsiController.text.trim(),
      tanggal: _tanggal,
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.success ? Colors.green : Colors.red,
      ),
    );

    if (result.success) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit Teguran',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              Text(
                widget.data.userName ?? widget.data.userId,
                style: TextStyle(color: Colors.grey[600], fontSize: 13),
              ),
              const SizedBox(height: 16),

              const Text(
                'Level Teguran',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _levels.map((lvl) {
                  final selected = _level == lvl;
                  final color = _colorForLevel(lvl);
                  return ChoiceChip(
                    label: Text(lvl),
                    selected: selected,
                    selectedColor: color.withOpacity(0.18),
                    labelStyle: TextStyle(
                      color: selected ? color : Colors.black87,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                    onSelected: (_) => setState(() => _level = lvl),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              const Text(
                'Judul',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _judulController,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                  ),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Judul wajib diisi.'
                    : null,
              ),
              const SizedBox(height: 16),

              const Text(
                'Deskripsi',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _deskripsiController,
                maxLines: 4,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              const Text(
                'Tanggal',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: _pickDate,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD8E9FA)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 10),
                      Text(DateFormat('d MMMM yyyy', 'id_ID').format(_tanggal)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1769AA),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Simpan Perubahan',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
