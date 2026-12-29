import 'package:material_ui/material_ui.dart';

import '../placeholder_screen.dart';

/// Stories US-L04 to US-L07 and US-L09 in `spec/stories.md`.
class RecordingsScreen extends StatelessWidget {
  const RecordingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlaceholderScreen(
    title: 'Recordings',
    plan: 'Saved recordings to watch, rename, sort and export.',
  );
}
