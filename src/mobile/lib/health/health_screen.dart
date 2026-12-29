import 'package:material_ui/material_ui.dart';

import '../demo/dummy_data.dart';

/// Dummy per-part health so the phone can show green checks and a red X.
class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Health')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Dummy data. The Pi is not required for this screen.'),
          const SizedBox(height: 8),
          for (final part in dummyHealth)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                part.ok ? Icons.check_circle : Icons.cancel,
                color: part.ok ? Colors.green : Colors.red,
              ),
              title: Text(part.name),
              subtitle: Text(part.detail),
            ),
        ],
      ),
    );
  }
}
