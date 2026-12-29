import 'package:material_ui/material_ui.dart';

import '../placeholder_screen.dart';

/// Story US-L12 in `spec/stories.md`.
class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlaceholderScreen(
    title: 'Logs',
    plan:
        'Live events from the machine, with its temperature and free memory, '
        'and filters.',
  );
}
