// ignore_for_file: library_private_types_in_public_api, use_build_context_synchronously, deprecated_member_use, unused_field

import 'package:absensikaryawan/Screen%20HRD/homehrd.dart';
import 'package:absensikaryawan/Screen%20User/home.dart';
import 'package:absensikaryawan/Screen%20User/signup.dart';
import 'package:absensikaryawan/Screen%20admin/homeadmin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'package:absensikaryawan/Services/config.dart';
import 'package:absensikaryawan/Services/fcm_service.dart';
import 'package:absensikaryawan/Services/token_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  _SignInScreenState createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final _formKey = GlobalKey<FormState>();
  bool _isPasswordVisible = false;

  bool _isLoading = false;
  bool _isOtpMode = false;
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();

  String? _currentEmail;
  bool _isAccountLocked = false;

  @override
  void dispose() {
    _controller.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    );
    _controller.forward();
  }

  Future<void> _onSignInPressed() async {
    if (_formKey.currentState == null) return;

    if (_formKey.currentState!.validate()) {
      final emailOrUserId = _emailController.text.trim();
      final password = _passwordController.text.trim();
      final otpCode = _isOtpMode ? _otpController.text.trim() : null;

      if (emailOrUserId.isEmpty || password.isEmpty) {
        _showDialog('Silakan masukkan Email dan Password');
        return;
      }

      if (_isOtpMode && (otpCode == null || otpCode.isEmpty)) {
        _showDialog('Silakan masukkan kode OTP');
        return;
      }

      setState(() => _isLoading = true);

      try {
        final tokenResponse = await http
            .post(
              Uri.parse('$baseURL/api/auth/token'),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {
                'grant_type': 'password',
                'password':
                    'EE34B6C791EB149C2461F7E3D17B71FCC885855D04394776B4870C3D19D05A10108ABA8BB1E6BC3948E981AD8EF04FC1ABDE600BBB01AE57CA0287C7A04989F0',
              },
            )
            .timeout(const Duration(seconds: 20));

        if (tokenResponse.statusCode == 200) {
          final tokenData = json.decode(tokenResponse.body);
          final accessToken = tokenData['access_token'];
          if (accessToken != null) {
            final loginResponse = await http
                .post(
                  Uri.parse('$baseURL/api/asn/login'),
                  headers: {
                    'Authorization': 'Bearer $accessToken',
                    'Content-Type': 'application/json',
                    'Accept': 'application/json',
                  },
                  body: json.encode({
                    'Email': emailOrUserId,
                    'Password': password,
                    'OtpCode': otpCode,
                  }),
                )
                .timeout(const Duration(seconds: 30));

            // Jangan biarkan body kosong/non-JSON dari IIS berubah menjadi
            // FormatException yang membingungkan pengguna saat login.
            Map<String, dynamic> responseData = <String, dynamic>{};
            if (loginResponse.body.trim().isNotEmpty) {
              try {
                final decoded = json.decode(loginResponse.body);
                if (decoded is Map<String, dynamic>) responseData = decoded;
              } catch (_) {
                responseData = <String, dynamic>{};
              }
            }

            if (loginResponse.statusCode == 200) {
              if (responseData['requireOTP'] == true) {
                setState(() {
                  _isOtpMode = true;
                  _currentEmail = emailOrUserId;
                  _isAccountLocked = responseData['lockedAccount'] ?? false;
                });
                _showDialog(
                  responseData['message'] ??
                      'Silakan masukkan kode OTP yang dikirimkan ke email Anda.',
                );
              } else {
                final prefs = await SharedPreferences.getInstance();
                String email = responseData['Email'] ?? '';
                String role = responseData['Role'] ?? '';

                await prefs.setString('Name', responseData['Name'] ?? '');
                await prefs.setString('Email', email);
                await prefs.setString('UserID', responseData['UserId'] ?? '');
                await prefs.setString(
                  'FotoProfil',
                  responseData['FotoProfil'] ?? '',
                );
                await prefs.setString('Role', role);
                final sessionToken = responseData['AccessToken']?.toString();
                final refreshToken = responseData['RefreshToken']?.toString();
                final expiresIn = responseData['ExpiresIn'];
                if (sessionToken == null || sessionToken.isEmpty) {
                  // Jangan pernah meneruskan sesi sebelumnya: token tersebut
                  // dapat milik akun/PT lain dan akan ditolak endpoint scoped.
                  TokenService.invalidate();
                  _showDialog('Sesi login tidak valid. Silakan login kembali.');
                  return;
                }
                await TokenService.setSessionToken(
                  sessionToken,
                  expiresIn is int
                      ? expiresIn
                      : int.tryParse('$expiresIn') ?? 28800,
                  refreshToken: refreshToken,
                );

                // Upload FCM token ke backend setelah login berhasil
                FcmService.uploadToken();

                _navigateByRole(role);
              }
            } else if (loginResponse.statusCode == 423 ||
                responseData['lockedAccount'] == true ||
                responseData['code'] == 'ACCOUNT_LOCKED') {
              if (mounted) {
                setState(() {
                  _isAccountLocked = true;
                  _isOtpMode = false;
                  _currentEmail = responseData['email']?.toString();
                });
              }
              _showLockedAccountDialog();
            } else if (loginResponse.statusCode == 400 ||
                loginResponse.statusCode == 401) {
              if (responseData['requireOTP'] == true) {
                setState(() {
                  _isOtpMode = true;
                  _currentEmail = emailOrUserId;
                  _isAccountLocked = responseData['lockedAccount'] ?? false;
                });
                _showDialog(
                  responseData['message'] ??
                      'Silakan masukkan kode OTP yang dikirimkan ke email Anda.',
                );
              } else {
                _showDialog(
                  responseData['message'] ??
                      responseData['Message'] ??
                      'Password atau email yang anda masukkan salah.',
                );
              }
            } else if (loginResponse.statusCode == 403) {
              _showDialog(
                responseData['message']?.toString() ??
                    'Akun tidak dapat digunakan. Hubungi administrator.',
              );
            } else {
              _showDialog(
                responseData['message'] ??
                    'Terjadi kesalahan yang tidak diketahui.',
              );
            }
          } else {
            _showDialog('Token tidak valid.');
          }
        } else {
          _showDialog('Gagal mendapatkan token.');
        }
      } on TimeoutException {
        _showDialog(
          'Server login tidak merespons. Periksa koneksi lalu coba lagi.',
        );
      } catch (_) {
        _showDialog(
          'Login tidak dapat diproses. Silakan coba lagi beberapa saat.',
        );
      } finally {
        setState(() => _isLoading = false);
      }
    } else {
      _showDialog('Silakan periksa kembali input Anda.');
    }
  }

  void _navigateByRole(String role) {
    Widget destination;
    switch (role.toLowerCase()) {
      case 'admin':
        destination = const HomePageAdmin();
        break;
      case 'hrd':
        destination = const HomePageHRD();
        break;
      case 'user':
      default:
        destination = const HomePage();
        break;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => destination),
    );
  }

  void _resetOtpMode() {
    setState(() {
      _isOtpMode = false;
      _otpController.clear();
      _currentEmail = null;
      _isAccountLocked = false;
    });
  }

  void _showDialog(String message) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1f4262),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15.0),
          ),
          title: const Text('Informasi', style: TextStyle(color: Colors.white)),
          content: Text(message, style: const TextStyle(color: Colors.white)),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                if (message.contains('kedaluwarsa')) {
                  _resetOtpMode();
                }
              },
              child: const Text(
                'OK',
                style: TextStyle(color: Color(0xFFF4BE42)),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showLockedAccountDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Akun terkunci'),
        content: const Text(
          'Verifikasi alamat email akun Anda dengan OTP, kemudian buat password baru untuk memulihkan akses.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Nanti'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              _showForgotPasswordDialog(
                initialEmail: _currentEmail ?? _emailController.text.trim(),
                lockedRecovery: true,
              );
            },
            icon: const Icon(Icons.lock_reset_rounded),
            label: const Text('Aktifkan Ulang'),
          ),
        ],
      ),
    );
  }

  // ── Dialog Tentang Aplikasi ──────────────────────────────────────────────
  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: const [
            Icon(
              Icons.info_outline_rounded,
              color: Color(0xFF1769AA),
              size: 28,
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Tentang SENADA',
                style: TextStyle(
                  color: Color(0xFF142A44),
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: const Text(
          'SENADA adalah platform manajemen absensi dan kehadiran yang dapat '
          'digunakan oleh perusahaan, UKM, komunitas, maupun tim freelance.\n\n'
          'Siapapun dapat mendaftar secara mandiri menggunakan email dan '
          'langsung menggunakan semua fitur tanpa perlu persetujuan khusus.\n\n'
          'Fitur utama:\n'
          '• Absensi dengan Face Recognition\n'
          '• Manajemen Cuti & Lembur\n'
          '• Reimbursement digital\n'
          '• Live Attendance Tracking\n'
          '• Laporan kehadiran otomatis',
          style: TextStyle(height: 1.6, color: Color(0xFF475569), fontSize: 14),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1769AA),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text(
              'Tutup',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  void _showForgotPasswordDialog({
    String? initialEmail,
    bool lockedRecovery = false,
  }) {
    final candidate = initialEmail ?? _emailController.text.trim();
    final TextEditingController emailController = TextEditingController(
      text: candidate.contains('@') ? candidate : '',
    );

    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF4FF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.lock_reset_rounded,
                    color: Color(0xFF1769AA),
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  lockedRecovery ? 'Aktifkan ulang akun' : 'Lupa kata sandi?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF142A44),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Masukkan email Anda untuk menerima kode verifikasi.',
                  style: TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                    labelText: 'Alamat email',
                    prefixIcon: const Icon(
                      Icons.email_outlined,
                      color: Color(0xFF1769AA),
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF5F9FF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1769AA),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          if (emailController.text.isNotEmpty) {
                            _resetPassword(
                              emailController.text.trim(),
                              lockedRecovery: lockedRecovery,
                            );
                            Navigator.pop(context);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Email tidak boleh kosong'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        },
                        child: const Text('Kirim OTP'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _resetPassword(
    String email, {
    bool lockedRecovery = false,
  }) async {
    try {
      final tokenResponse = await http.post(
        Uri.parse('$baseURL/api/auth/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'password',
          'password':
              'EE34B6C791EB149C2461F7E3D17B71FCC885855D04394776B4870C3D19D05A10108ABA8BB1E6BC3948E981AD8EF04FC1ABDE600BBB01AE57CA0287C7A04989F0',
        },
      );

      if (tokenResponse.statusCode != 200) {
        throw Exception('Gagal mendapatkan token');
      }

      final tokenData = json.decode(tokenResponse.body);
      final accessToken = tokenData['access_token'];
      if (accessToken == null) throw Exception('Token tidak valid');

      final response = await http.post(
        Uri.parse(
          '$baseURL/api/asn/${lockedRecovery ? 'PermintaanPemulihanAkunTerkunci' : 'PermintaanResetPassword'}',
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: json.encode({'Email': email}),
      );

      if (response.statusCode == 200) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                lockedRecovery
                    ? 'Jika email akun terkunci terdaftar, kode pemulihan dikirim. Periksa inbox dan spam.'
                    : 'Kode verifikasi telah dikirim ke email Anda.',
              ),
              backgroundColor: Colors.green,
            ),
          );
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) =>
                const Center(child: CircularProgressIndicator()),
          );
          await Future.delayed(const Duration(seconds: 2));
          Navigator.pop(context);
          _showVerificationDialog(
            email,
            accessToken,
            lockedRecovery: lockedRecovery,
          );
        }
      } else {
        String? apiMessage;
        try {
          final responseData = json.decode(response.body);
          if (responseData is Map<String, dynamic>) {
            apiMessage =
                responseData['message']?.toString() ??
                responseData['Message']?.toString() ??
                responseData['error']?.toString();
          }
        } catch (_) {
          // Gunakan pesan fallback jika server tidak mengembalikan JSON.
        }

        final message = apiMessage?.trim().isNotEmpty == true
            ? apiMessage!.trim()
            : response.statusCode == 404
            ? 'Email tidak terdaftar.'
            : response.statusCode == 400
            ? 'Permintaan reset password tidak dapat diproses.'
            : 'Terjadi kesalahan pada server.';
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message), backgroundColor: Colors.red),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terjadi kesalahan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _verifyCodeAndResetPassword(
    String email,
    String verificationCode,
    String newPassword,
    String confirmPassword,
    String accessToken, {
    bool lockedRecovery = false,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(
          '$baseURL/api/asn/${lockedRecovery ? 'VerifikasiPemulihanAkunTerkunci' : 'VerifikasiResetPassword'}',
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'Email': email,
          'VerificationCode': verificationCode,
          'NewPassword': newPassword,
          'ConfirmPassword': confirmPassword,
        }),
      );

      String message;
      bool isSuccess = false;

      switch (response.statusCode) {
        case 200:
          message = lockedRecovery
              ? 'Akun aktif kembali. Silakan login dengan password baru.'
              : 'Password berhasil direset. Silakan login dengan password baru Anda.';
          isSuccess = true;
          if (lockedRecovery && mounted) {
            setState(() {
              _isAccountLocked = false;
              _isOtpMode = false;
              _otpController.clear();
            });
          }
          break;
        case 400:
          final errorData = json.decode(response.body);
          message =
              errorData['Message'] ??
              'Kode verifikasi atau password baru tidak valid.';
          break;
        case 404:
          message = 'Kode verifikasi tidak ditemukan atau sudah kadaluarsa.';
          break;
        default:
          message = 'Terjadi kesalahan yang tidak diketahui.';
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isSuccess ? Colors.green : Colors.red,
          ),
        );
        if (isSuccess) Navigator.pop(context);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terjadi kesalahan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showVerificationDialog(
    String email,
    String accessToken, {
    bool lockedRecovery = false,
  }) {
    final codeController = TextEditingController();
    final passController = TextEditingController();
    final confirmPassController = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF4FF),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        color: Color(0xFF1769AA),
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Verifikasi OTP',
                      style: TextStyle(
                        color: Color(0xFF142A44),
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Masukkan kode yang dikirim ke $email, lalu buat kata sandi baru.',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: codeController,
                      maxLength: 6,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Kode OTP',
                        prefixIcon: Icon(
                          Icons.security,
                          color: Color(0xFF1769AA),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Password Baru',
                        prefixIcon: Icon(Icons.lock, color: Color(0xFF1769AA)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPassController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Konfirmasi Password',
                        prefixIcon: Icon(
                          Icons.lock_outline,
                          color: Color(0xFF1769AA),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Batal'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1769AA),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              if (codeController.text.isEmpty ||
                                  passController.text.isEmpty ||
                                  confirmPassController.text.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Semua field wajib diisi'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }
                              if (passController.text !=
                                  confirmPassController.text) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Password tidak cocok'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }
                              _verifyCodeAndResetPassword(
                                email,
                                codeController.text,
                                passController.text,
                                confirmPassController.text,
                                accessToken,
                                lockedRecovery: lockedRecovery,
                              );
                            },
                            child: const Text('Reset Password'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isWeb = kIsWeb;
    final screenWidth = size.width;
    final screenHeight = size.height;

    final logoSize = isWeb ? 120.0 : size.width * 0.35;
    final titleFontSize = isWeb ? 36.0 : size.width * 0.08;
    final subtitleFontSize = isWeb ? 16.0 : size.width * 0.045;
    final double maxWidth = isWeb ? 500 : double.infinity;
    final double horizontalPadding = isWeb ? 20.0 : screenWidth * 0.05;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: const Color(0xFFF5F9FF),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Center(
                    child: Container(
                      width: isWeb ? maxWidth : double.infinity,
                      margin: EdgeInsets.symmetric(vertical: isWeb ? 24 : 0),
                      padding: EdgeInsets.symmetric(
                        horizontal: isWeb ? 32 : horizontalPadding,
                        vertical: isWeb ? 32 : screenHeight * 0.05,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(isWeb ? 24 : 0),
                        border: isWeb
                            ? Border.all(color: const Color(0xFFD8E9FA))
                            : null,
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            // Logo
                            Hero(
                              tag: 'app-logo',
                              child: Container(
                                width: logoSize,
                                height: logoSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(
                                        0xFF1769AA,
                                      ).withOpacity(0.12),
                                      blurRadius: 20,
                                      offset: const Offset(0, 10),
                                    ),
                                    BoxShadow(
                                      color: const Color(
                                        0xFF1769AA,
                                      ).withOpacity(0.3),
                                      blurRadius: 40,
                                      offset: const Offset(0, 20),
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: Container(
                                    color: Colors.white,
                                    padding: EdgeInsets.all(logoSize * 0.15),
                                    child: FittedBox(
                                      fit: BoxFit.contain,
                                      child: Image.asset(
                                        'assets/images/logofinal.jpg',
                                        errorBuilder:
                                            (context, error, stackTrace) {
                                              return Icon(
                                                Icons.business,
                                                size: logoSize * 0.5,
                                                color: const Color(0xFF1769AA),
                                              );
                                            },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            SizedBox(height: isWeb ? 32 : size.height * 0.04),

                            Text(
                              'SENADA',
                              style: TextStyle(
                                fontSize: titleFontSize,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF142A44),
                              ),
                            ),

                            SizedBox(height: isWeb ? 12 : size.height * 0.01),

                            Text(
                              _isOtpMode
                                  ? 'Verifikasi OTP'
                                  : 'Halo, login untuk melanjutkan',
                              style: TextStyle(
                                fontSize: subtitleFontSize,
                                color: const Color(0xFF53677E),
                                fontWeight: FontWeight.w500,
                              ),
                            ),

                            // Account locked warning
                            if (_isAccountLocked)
                              Padding(
                                padding: EdgeInsets.only(top: isWeb ? 16 : 12),
                                child: Container(
                                  padding: EdgeInsets.all(isWeb ? 12 : 8),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Akun terkunci. Verifikasi email dan buat password baru.',
                                        style: TextStyle(
                                          color: Colors.red.shade700,
                                          fontSize: isWeb ? 14 : 12,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            _showForgotPasswordDialog(
                                              initialEmail: _currentEmail,
                                              lockedRecovery: true,
                                            ),
                                        child: const Text('Aktifkan Ulang'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                            SizedBox(height: isWeb ? 48 : size.height * 0.06),

                            // Form Fields
                            if (!_isOtpMode) ...[
                              _buildTextField(
                                label: 'Email',
                                icon: Icons.person,
                                isPassword: false,
                                controller: _emailController,
                                isWeb: isWeb,
                              ),
                              SizedBox(height: isWeb ? 16 : size.height * 0.02),

                              _buildTextField(
                                label: 'Password',
                                icon: Icons.lock,
                                isPassword: true,
                                controller: _passwordController,
                                isWeb: isWeb,
                              ),

                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _showForgotPasswordDialog,
                                  child: const Text(
                                    'Lupa Password?',
                                    style: TextStyle(
                                      color: Color(0xFF1769AA),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),

                              SizedBox(
                                height: isWeb ? 20 : size.height * 0.025,
                              ),
                            ] else ...[
                              Text(
                                'Kode OTP telah dikirim ke email anda.',
                                style: TextStyle(
                                  fontSize: isWeb ? 14 : 12,
                                  color: Colors.black54,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: isWeb ? 16 : size.height * 0.02),
                              _buildTextField(
                                label: 'Kode OTP',
                                icon: Icons.security,
                                isPassword: false,
                                controller: _otpController,
                                keyboardType: TextInputType.number,
                                isWeb: isWeb,
                              ),
                            ],

                            // Tombol Login
                            SizedBox(
                              width: double.infinity,
                              height: isWeb ? 56 : 55,
                              child: ElevatedButton(
                                onPressed: _isLoading ? null : _onSignInPressed,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1769AA),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15.0),
                                  ),
                                  elevation: 8,
                                ),
                                child: _isLoading
                                    ? const CircularProgressIndicator(
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      )
                                    : Text(
                                        _isOtpMode ? 'Verifikasi' : 'Login',
                                        style: TextStyle(
                                          fontSize: isWeb ? 18 : 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                              ),
                            ),

                            SizedBox(height: isWeb ? 16 : size.height * 0.02),

                            // Link Daftar
                            if (!_isOtpMode)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'Belum memiliki akun? ',
                                    style: TextStyle(
                                      color: Colors.black87,
                                      fontSize: isWeb ? 16 : 14,
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        PageRouteBuilder(
                                          transitionDuration: const Duration(
                                            milliseconds: 700,
                                          ),
                                          pageBuilder:
                                              (
                                                context,
                                                animation,
                                                secondaryAnimation,
                                              ) => const SignUpScreen(),
                                          transitionsBuilder:
                                              (
                                                context,
                                                animation,
                                                secondaryAnimation,
                                                child,
                                              ) {
                                                const begin = Offset(0.0, -1.0);
                                                const end = Offset.zero;
                                                const curve = Curves.decelerate;
                                                var tween =
                                                    Tween(
                                                      begin: begin,
                                                      end: end,
                                                    ).chain(
                                                      CurveTween(curve: curve),
                                                    );
                                                var offsetAnimation = animation
                                                    .drive(tween);
                                                return FadeTransition(
                                                  opacity: animation,
                                                  child: SlideTransition(
                                                    position: offsetAnimation,
                                                    child: child,
                                                  ),
                                                );
                                              },
                                        ),
                                      );
                                    },
                                    child: Text(
                                      'Daftar',
                                      style: TextStyle(
                                        color: const Color(0xFF1769AA),
                                        fontWeight: FontWeight.bold,
                                        fontSize: isWeb ? 16 : 14,
                                        decoration: TextDecoration.underline,
                                        decorationColor: const Color(
                                          0xFF1769AA,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                            SizedBox(height: isWeb ? 24 : size.height * 0.03),

                            // ── Tentang Aplikasi (ganti footer SDB) ──
                            TextButton.icon(
                              onPressed: _showAboutDialog,
                              icon: const Icon(
                                Icons.info_outline,
                                size: 16,
                                color: Colors.black38,
                              ),
                              label: const Text(
                                'Tentang SENADA',
                                style: TextStyle(
                                  color: Colors.black38,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required IconData icon,
    required bool isPassword,
    required TextEditingController controller,
    required bool isWeb,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: isPassword && !_isPasswordVisible,
      keyboardType: keyboardType,
      style: TextStyle(
        color: Colors.black,
        fontSize: isWeb ? 16 : 14,
        fontWeight: FontWeight.w500,
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Silakan masukkan $label';
        }
        return null;
      },
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: Colors.black54,
          fontWeight: FontWeight.w500,
          fontSize: isWeb ? 14 : 12,
        ),
        prefixIcon: Icon(icon, color: const Color(0xFF1769AA)),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  _isPasswordVisible ? Icons.visibility : Icons.visibility_off,
                  color: const Color(0xFF1769AA),
                ),
                onPressed: () {
                  setState(() {
                    _isPasswordVisible = !_isPasswordVisible;
                  });
                },
              )
            : null,
        contentPadding: EdgeInsets.symmetric(
          vertical: isWeb ? 18 : 16,
          horizontal: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15.0),
          borderSide: BorderSide(color: const Color(0xFFD8E9FA), width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15.0),
          borderSide: const BorderSide(color: Color(0xFF1769AA), width: 2.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15.0),
          borderSide: const BorderSide(color: Colors.red, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15.0),
          borderSide: const BorderSide(color: Colors.red, width: 2.0),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15.0),
          borderSide: const BorderSide(color: Color(0xFFD8E9FA)),
        ),
        filled: true,
        fillColor: Colors.white,
        errorStyle: TextStyle(
          color: Colors.red,
          fontWeight: FontWeight.w500,
          fontSize: isWeb ? 12 : 11,
        ),
      ),
      inputFormatters: keyboardType == TextInputType.number
          ? [LengthLimitingTextInputFormatter(6)]
          : [],
    );
  }
}
