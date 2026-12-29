import 'package:material_ui/material_ui.dart';

import '../placeholder_screen.dart';

/// Story US-L13 in `spec/stories.md`.
class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlaceholderScreen(
    title: 'Health',
    plan: 'A startup check of every part, with a green check or a red X.',
  );
}
