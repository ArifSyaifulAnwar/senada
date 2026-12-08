// ignore_for_file: library_private_types_in_public_api, deprecated_member_use

import 'package:flutter/material.dart';
import 'package:absensikaryawan/Services/attendance_reminder_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PengingatAbsenScreen extends StatefulWidget {
  const PengingatAbsenScreen({super.key});

  @override
  _PengingatAbsenScreenState createState() => _PengingatAbsenScreenState();
}

class _PengingatAbsenScreenState extends State<PengingatAbsenScreen> {
  bool _enabled = true;
  bool _isLoadingInitial = true;
  bool _isSaving = false;
  String _userId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('UserID') ?? '';
    final enabled = await AttendanceReminderService.isEnabled(userId);
    if (!mounted) return;
    setState(() {
      _userId = userId;
      _enabled = enabled;
      _isLoadingInitial = false;
    });
  }

  Future<void> _onToggle(bool value) async {
    if (_userId.isEmpty) return;
    setState(() => _isSaving = true);
    await AttendanceReminderService.setEnabled(_userId, value);
    if (!mounted) return;
    setState(() {
      _enabled = value;
      _isSaving = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isSmallScreen = screenWidth < 360;
    final padding = isSmallScreen ? 12.0 : 16.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pengingat Absen',
          style: TextStyle(
            fontSize: isSmallScreen ? 16 : 18,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF142A44),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF142A44),
        elevation: 0,
        centerTitle: false,
      ),
      backgroundColor: const Color(0xFFF5F9FF),
      body: _isLoadingInitial
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1769AA),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.notifications_active_outlined,
                            color: Colors.white,
                            size: 28,
                          ),
                          SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tetap tepat waktu',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Kelola notifikasi pengingat absensi Anda.',
                                  style: TextStyle(
                                    color: Color(0xFFEAF4FF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      color: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: const BorderSide(color: Color(0xFFD8E9FA)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4.0,
                          horizontal: 4.0,
                        ),
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: isSmallScreen ? 8.0 : 12.0,
                            vertical: 4.0,
                          ),
                          title: Text(
                            'Aktifkan Pengingat Absen',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF142A44),
                              fontSize: isSmallScreen ? 13 : 14,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 2.0),
                            child: Text(
                              _enabled
                                  ? 'Aktif - Anda akan diingatkan lewat notifikasi'
                                  : 'Nonaktif - Tidak ada notifikasi pengingat',
                              style: TextStyle(
                                color: Colors.grey[600],
                                fontSize: isSmallScreen ? 11 : 12,
                              ),
                            ),
                          ),
                          value: _enabled,
                          onChanged: _isSaving ? null : _onToggle,
                          activeColor: const Color(0xFF1769AA),
                          secondary: _isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _enabled
                                      ? Icons.notifications_active_outlined
                                      : Icons.notifications_off_outlined,
                                  color: _enabled
                                      ? const Color(0xFF1769AA)
                                      : Colors.grey,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF4FF),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFD8E9FA)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline,
                            color: Color(0xFF1769AA),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Pengingat aktif secara default. Jika Anda belum '
                              'absen masuk sampai 10 menit setelah jam masuk '
                              'perusahaan, aplikasi akan '
                              'mengirim notifikasi pengingat satu kali di '
                              'hari itu. Jam masuk mengikuti pengaturan PT Anda. '
                              'Tidak muncul di hari libur/weekend '
                              'atau di luar jadwal kerja Anda.',
                              style: TextStyle(
                                color: const Color(0xFF142A44),
                                fontSize: isSmallScreen ? 11 : 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
