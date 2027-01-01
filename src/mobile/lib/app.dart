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
      bottomNavigationBar: PixelTabBar(
        selected: _selected,
        onSelected: (index) => setState(() => _selected = index),
        tabs: [
          for (final (i, (icon, label)) in const [
            (Icons.videocam, 'Live'),
            (Icons.folder, 'Recordings'),
            (Icons.list_alt, 'Logs'),
            (Icons.calendar_month, 'Days'),
            (Icons.health_and_safety, 'Health'),
            (Icons.settings, 'Settings'),
          ].indexed)
            PixelTab(icon: icon, label: label, color: _tabColors[i]),
        ],
      ),
    );
  }
}

class PixelTab {
  const PixelTab({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;
}

/// The footer, held clear of the phone's rounded corners.
class PixelTabBar extends StatelessWidget {
  const PixelTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<PixelTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Pixel.background,
        border: Border(top: BorderSide(color: Pixel.border, width: 3)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 7, 14, inset > 0 ? 14 : 6),
        child: Row(
          children: [
            for (final (i, tab) in tabs.indexed)
              Expanded(
                // Longer labels get a little more room.
                flex: 10 + tab.label.length,
                child: _item(i, tab),
              ),
          ],
        ),
      ),
    );
  }

  Widget _item(int i, PixelTab tab) {
    final on = i == selected;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        key: Key('tab-${tab.label}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelected(i),
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: on ? PixelFill.tint(tab.color, 0.5) : Colors.transparent,
            border: Border.all(
              color: on ? tab.color : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PixelIcon(
                tab.icon,
                size: 24,
                color: on ? Pixel.cream : tab.color,
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: pixelFont,
                    fontSize: 15,
                    height: 1,
                    color: on ? Pixel.cream : Pixel.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
