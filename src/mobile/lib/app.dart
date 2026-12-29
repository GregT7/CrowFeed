import 'package:material_ui/material_ui.dart';

import 'health/health_screen.dart';
import 'live_view/live_view_screen.dart';
import 'logs/logs_screen.dart';
import 'recordings/recordings_screen.dart';
import 'settings/settings_screen.dart';

/// The app's theme, with [HomeShell] as its only page.
class CrowFeedApp extends StatelessWidget {
  const CrowFeedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CrowFeed',
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const HomeShell(),
    );
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.amber,
      brightness: brightness,
    ),
  );
}

/// The bottom navigation bar and the screen picked in it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _tabs = <({String label, IconData icon, Widget screen})>[
    (label: 'Live', icon: Icons.videocam, screen: LiveViewScreen()),
    (label: 'Recordings', icon: Icons.folder, screen: RecordingsScreen()),
    (label: 'Logs', icon: Icons.list_alt, screen: LogsScreen()),
    (label: 'Health', icon: Icons.health_and_safety, screen: HealthScreen()),
    (label: 'Settings', icon: Icons.settings, screen: SettingsScreen()),
  ];

  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _tabs[_selected].screen,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        onDestinationSelected: (index) => setState(() => _selected = index),
        destinations: [
          for (final tab in _tabs)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }
}
