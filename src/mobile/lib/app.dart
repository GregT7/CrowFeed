import 'package:material_ui/material_ui.dart';

import 'days/days_screen.dart';
import 'health/health_screen.dart';
import 'live_view/live_view_screen.dart';
import 'logs/logs_screen.dart';
import 'recordings/recordings_screen.dart';
import 'settings/settings_screen.dart';
import 'theme.dart';

/// The app's theme, with [HomeShell] as its only page.
class CrowFeedApp extends StatelessWidget {
  const CrowFeedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CrowFeed',
      debugShowCheckedModeBanner: false,
      theme: pixelTheme(),
      home: const HomeShell(),
    );
  }
}

/// The bottom navigation bar and the screen picked in it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _tabColors = [
    Pixel.green,
    Pixel.orange,
    Pixel.blue,
    Pixel.pink,
    Pixel.teal,
    Pixel.purple,
  ];

  final _live = LiveConnection();
  int _selected = 0;
  String _logsPart = '';

  void _filterLogs(String part) {
    setState(() {
      _logsPart = part;
      _selected = 2;
    });
  }

  Widget _screen() {
    switch (_selected) {
      case 1:
        return const RecordingsScreen();
      case 2:
        return LogsScreen(
          partFilter: _logsPart,
          onPartChanged: (part) => _logsPart = part,
        );
      case 3:
        return const DaysScreen();
      case 4:
        return HealthScreen(onFilterLogs: _filterLogs);
      case 5:
        return SettingsScreen(
          onDefaultView: (id) {
            final views = _live.views;
            if (views != null) _live.viewId = views.pick(id);
          },
        );
      default:
        return LiveViewScreen(connection: _live);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screen(),
      bottomNavigationBar: DecoratedBox(
        decoration: const WoodDecoration(frame: null),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Pixel.gold, width: 3)),
          ),
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: NavigationBar(
              indicatorColor: _tabColors[_selected],
              selectedIndex: _selected,
              onDestinationSelected: (index) =>
                  setState(() => _selected = index),
              destinations: const [
                NavigationDestination(
                  icon: PixelIcon(Icons.videocam),
                  label: 'Live',
                ),
                NavigationDestination(
                  icon: PixelIcon(Icons.folder),
                  label: 'Recordings',
                ),
                NavigationDestination(
                  icon: PixelIcon(Icons.list_alt),
                  label: 'Logs',
                ),
                NavigationDestination(
                  icon: PixelIcon(Icons.calendar_month),
                  label: 'Days',
                ),
                NavigationDestination(
                  icon: PixelIcon(Icons.health_and_safety),
                  label: 'Health',
                ),
                NavigationDestination(
                  icon: PixelIcon(Icons.settings),
                  label: 'Settings',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
