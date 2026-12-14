import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/program_access.dart';

/// Fortschrittsbalken der laufenden Sendung.
class ProgramProgress extends StatelessWidget {
  const ProgramProgress(this.program, {super.key, required this.now});

  final EpgProgram program;
  final DateTime now;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: const BorderRadius.all(Radius.circular(2)),
    child: LinearProgressIndicator(
      value: program.progressAt(now),
      minHeight: 3,
      color: AppColors.accentBright,
      backgroundColor: AppColors.outline,
    ),
  );
}
