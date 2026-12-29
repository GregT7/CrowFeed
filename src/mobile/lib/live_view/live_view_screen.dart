import 'package:material_ui/material_ui.dart';

import '../placeholder_screen.dart';

/// Stories US-L01 to US-L03 in `spec/stories.md`.
class LiveViewScreen extends StatelessWidget {
  const LiveViewScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlaceholderScreen(
    title: 'Live view',
    plan: 'The machine\'s camera and microphone, live, with a record button.',
  );
}
