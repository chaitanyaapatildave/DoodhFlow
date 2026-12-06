import 'package:flutter/material.dart';

class DoodhFlowLogo extends StatelessWidget {
  final double size;

  const DoodhFlowLogo({super.key, this.size = 110});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF398AFF), Color(0xFF155EEF), Color(0xFF1246C4)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.25),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF155EEF).withValues(alpha: 0.30),
            blurRadius: 25,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Icon(
        Icons.water_drop_rounded,
        size: size * 0.65,
        color: Colors.white,
      ),
    );
  }
}
