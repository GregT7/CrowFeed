import 'package:material_ui/material_ui.dart';

import '../placeholder_screen.dart';

/// Stories US-L08 and US-L10 in `spec/stories.md`.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlaceholderScreen(
    title: 'Settings',
    plan:
        'Win rate, foods, winning rules, the reward cutoff, and the connection '
        'to the machine.',
  );
}
