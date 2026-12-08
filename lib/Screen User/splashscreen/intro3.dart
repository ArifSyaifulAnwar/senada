import 'package:flutter/material.dart';
import 'package:absensikaryawan/Screen%20User/signin.dart';
import 'intro_page.dart';

class IntroScreenThree extends StatelessWidget {
  const IntroScreenThree({super.key});
  @override
  Widget build(BuildContext context) => IntroPage(
    step: 3,
    image: 'assets/images/04_onboarding.png',
    icon: Icons.people_outline,
    title: 'Tersedia untuk siapa saja, di mana saja',
    description:
        'SENADA dapat digunakan oleh perusahaan, UKM, komunitas, maupun tim freelance. Siapa pun bisa mendaftar secara mandiri dan langsung menggunakan semua fitur.',
    buttonLabel: 'Mulai Sekarang',
    onNext: () => Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const SignInScreen()),
    ),
  );
}
