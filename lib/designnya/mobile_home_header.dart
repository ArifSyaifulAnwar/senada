import 'package:flutter/material.dart';

/// Header bersama untuk beranda ponsel semua peran.
class MobileHomeHeader extends StatelessWidget {
  final String role;
  final Widget profile;
  final Widget attendanceStatus;

  const MobileHomeHeader({
    super.key,
    required this.role,
    required this.profile,
    required this.attendanceStatus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEAF4FF), Color(0xFFF5F9FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFD8E9FA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.dashboard_rounded,
                size: 17,
                color: Color(0xFF1769AA),
              ),
              const SizedBox(width: 7),
              Text(
                'BERANDA ${role.toUpperCase()}',
                style: const TextStyle(
                  color: Color(0xFF1769AA),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          profile,
          const SizedBox(height: 16),
          attendanceStatus,
        ],
      ),
    );
  }
}
