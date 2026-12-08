import 'package:flutter/material.dart';
import 'intro3.dart';
import 'intro_page.dart';

class IntroScreenTwo extends StatelessWidget {
  const IntroScreenTwo({super.key});
  @override
  Widget build(BuildContext context) => IntroPage(
    step: 2,
    image: 'assets/images/03_onboarding.png',
    icon: Icons.how_to_reg_outlined,
    title: 'Daftar dan mulai dalam hitungan menit',
    description:
        'Buat akun dengan email Anda, undang anggota tim, dan langsung mulai mencatat kehadiran hari ini juga. Tanpa perlu pelatihan khusus.',
    buttonLabel: 'Selanjutnya',
    onNext: () => Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const IntroScreenThree()),
    ),
  );
}
