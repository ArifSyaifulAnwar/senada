import 'package:flutter/material.dart';
import 'intro2.dart';
import 'intro_page.dart';

class IntroScreenOne extends StatelessWidget {
  const IntroScreenOne({super.key});
  @override
  Widget build(BuildContext context) => IntroPage(
    step: 1,
    image: 'assets/images/02_onboarding.png',
    icon: Icons.business_outlined,
    title: 'Platform absensi untuk semua jenis bisnis',
    description:
        'Kelola kehadiran tim Anda dengan mudah — dari perusahaan kecil hingga enterprise. Daftar gratis, langsung bisa digunakan.',
    buttonLabel: 'Selanjutnya',
    onNext: () => Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const IntroScreenTwo()),
    ),
  );
}
