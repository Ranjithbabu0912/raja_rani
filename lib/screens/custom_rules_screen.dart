import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';

/// Placeholder screen for Screen 3 "Custom game".
class CustomRulesScreen extends StatelessWidget {
  const CustomRulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NotebookStage(
      children: [
        TopBar(onBack: () => Navigator.of(context).pop()),
        Positioned(
          left: 202,
          top: 108,
          width: 440,
          height: 190,
          child: NotebookCard(
            width: 440,
            height: 190,
            hatch: NotebookHatchStyle.yellow,
            rotationDegrees: -0.6,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Custom rules coming soon',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.kalam(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Classic Raja -> Rani -> Manthiri -> Sippai -> Police -> Thirudan rules are active in standard rooms.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.caveat(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.captionGrey,
                  ),
                ),
                const SizedBox(height: 18),
                NotebookCard(
                  width: 140,
                  height: 44,
                  backgroundColor: AppColors.cardWhite,
                  onTap: () => Navigator.of(context).pop(),
                  child: Center(
                    child: Text(
                      'Back',
                      style: GoogleFonts.kalam(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkNavy,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
