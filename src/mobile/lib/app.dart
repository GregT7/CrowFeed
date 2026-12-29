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
  int _selected = 0;
  String? _logsPart;

  void _filterLogs(String part) {
    setState(() {
      _logsPart = part;
      _selected = 2;
    });
  }

  void _clearLogsFilter() {
    setState(() => _logsPart = null);
  }

  Widget _screen() {
    switch (_selected) {
      case 1:
        return const RecordingsScreen();
      case 2:
        return LogsScreen(
          key: ValueKey(_logsPart ?? ''),
          partFilter: _logsPart,
          onClearFilter: _logsPart == null ? null : _clearLogsFilter,
        );
      case 3:
        return HealthScreen(onFilterLogs: _filterLogs);
      case 4:
        return const SettingsScreen();
      default:
        return const LiveViewScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screen(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        onDestinationSelected: (index) => setState(() => _selected = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.videocam), label: 'Live'),
          NavigationDestination(icon: Icon(Icons.folder), label: 'Recordings'),
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'Logs'),
          NavigationDestination(
            icon: Icon(Icons.health_and_safety),
            label: 'Health',
          ),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
