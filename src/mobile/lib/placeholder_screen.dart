import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A title and a note on what the screen will do. Goes away once every screen is built.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.title, required this.plan});

  final String title;
  final String plan;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: Text(title),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text('Not built yet', style: text.titleMedium),
              const SizedBox(height: 8),
              Text(plan, style: text.bodyLarge, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
