import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class RadiusSelector extends StatelessWidget {
  final double selectedRadius;
  final Function(double) onRadiusChanged;

  const RadiusSelector({
    super.key,
    required this.selectedRadius,
    required this.onRadiusChanged,
  });

  static const List<double> _radii = [1, 2, 3, 5, 8, 10];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _radii.length,
        itemBuilder: (context, index) {
          final radius = _radii[index];
          final isSelected = radius == selectedRadius;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text(
                '${radius.toInt()} km',
                style: GoogleFonts.poppins(
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected ? Colors.white : Colors.grey[700],
                  fontSize: 14,
                ),
              ),
              selected: isSelected,
              selectedColor: const Color(0xFF2E7D32),
              backgroundColor: Colors.grey[100],
              onSelected: (_) => onRadiusChanged(radius),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
          );
        },
      ),
    );
  }
}
