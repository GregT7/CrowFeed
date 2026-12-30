import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// What each setting on the Settings screen does.
class SettingHelp {
  const SettingHelp(this.id, this.title, this.text);

  final String id;
  final String title;
  final String text;

  static const winRate = SettingHelp(
    'win_rate',
    'Win Rate',
    'The percent chance that a spin lands on a winning line. '
        'A win drops one serving of the matching food.',
  );
  static const foods = SettingHelp(
    'foods',
    'Foods',
    'The foods that appear on the reels and can be dispensed. '
        'Pick at least two.',
  );
  static const winningRules = SettingHelp(
    'winning_rules',
    'Winning Rules',
    'The directions in which three matching foods count as a win. '
        'Keep at least one rule on.',
  );
  static const horizontal = SettingHelp(
    'win_horizontal',
    'Horizontal',
    'Three matching foods across any row count as a win.',
  );
  static const vertical = SettingHelp(
    'win_vertical',
    'Vertical',
    'Three matching foods down any column count as a win.',
  );
  static const diagonal = SettingHelp(
    'win_diagonal',
    'Diagonal',
    'Three matching foods from corner to corner count as a win.',
  );
  static const rewardCutoff = SettingHelp(
    'total_reward_cutoff',
    'Reward Cutoff',
    'The most servings the machine dispenses in one session. '
        'The game stops once it reaches this many.',
  );
  static const rollLimit = SettingHelp(
    'roll_limit',
    'Roll Limit',
    'How many spins a crow gets in one session. '
        'Changing it adds or removes that many spins from the current game.',
  );
  static const mute = SettingHelp(
    'mute',
    'Mute Sound',
    'Turns off the game sounds on the machine speaker.',
  );
  static const resolution = SettingHelp(
    'display_resolution',
    'Display Resolution',
    'The width and height of the game screen in pixels. '
        'It takes effect after the game restarts.',
  );
  static const defaultView = SettingHelp(
    'default_view',
    'Default Main View',
    'The camera or game screen that the Live tab opens on.',
  );
  static const wifiName = SettingHelp(
    'wifi_ssid',
    'Wi-Fi Name',
    'The name of the Wi-Fi hotspot the machine creates. '
        'Saving sends it to the machine along with the password.',
  );
  static const wifiPassword = SettingHelp(
    'wifi_password',
    'Wi-Fi Password',
    'The password for the machine hotspot, at least 8 characters. '
        'It is stored on this phone and sent to the machine when saved.',
  );
  static const sshKey = SettingHelp(
    'ssh_private_key',
    'SSH Private Key',
    'The operator key used to open the SSH terminal on the machine. '
        'It stays on this phone.',
  );
  static const restart = SettingHelp(
    'restart',
    'Restart Game After Saving',
    'Restarts the game after saving so startup settings take effect. '
        'The game picks up where it left off.',
  );

  static const options = {
    'spin_ms': SettingHelp(
      'spin_ms',
      'Spin Time',
      'How many seconds the reels spin before the first column stops.',
    ),
    'column_stop_gap_ms': SettingHelp(
      'column_stop_gap_ms',
      'Column Stop Gap',
      'How many seconds pass between each column stopping.',
    ),
    'result_pause_ms': SettingHelp(
      'result_pause_ms',
      'Result Pause',
      'How many seconds the reels rest after the last column stops, '
          'before the result is shown.',
    ),
    'win_highlight_ms': SettingHelp(
      'win_highlight_ms',
      'Win Highlight',
      'How many seconds the winning lines are highlighted. '
          'Several winning lines share this time.',
    ),
    'win_popup_ms': SettingHelp(
      'win_popup_ms',
      'Win Popup',
      'How many seconds the win popup stays on screen after the food drops.',
    ),
    'starting_stock': SettingHelp(
      'starting_stock',
      'Starting Stock',
      'How many servings of each food the machine holds when a game starts. '
          'It takes effect after the game restarts.',
    ),
    'debounce_ms': SettingHelp(
      'debounce_ms',
      'Button Debounce',
      'How many seconds the arcade button ignores repeat presses, so one '
          'peck counts once. It takes effect after the game restarts.',
    ),
  };
}

/// Explains [help] in a popup that any tap closes.
Future<void> showSettingHelp(BuildContext context, SettingHelp help) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showDialog<void>(
    context: context,
    builder: (context) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: SizedBox.expand(
        child: PixelDialog(
          key: const Key('setting-help'),
          title: Text(help.title),
          content: Text(help.text),
          accent: Pixel.teal,
        ),
      ),
    ),
  );
}

/// Wraps a setting so tapping its label or empty space explains it.
///
/// Inputs inside [child] still get their own taps.
class SettingHelpArea extends StatelessWidget {
  const SettingHelpArea({super.key, required this.help, required this.child});

  final SettingHelp help;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showSettingHelp(context, help),
      child: child,
    );
  }
}

/// A small info icon that explains [help].
class SettingInfo extends StatelessWidget {
  const SettingInfo(this.help, {super.key});

  final SettingHelp help;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'About ${help.title}',
      child: Semantics(
        button: true,
        child: GestureDetector(
          key: Key('info-${help.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => showSettingHelp(context, help),
          child: const Padding(
            padding: EdgeInsets.all(6),
            child: PixelIcon(Icons.info_outline, size: 16, color: Pixel.teal),
          ),
        ),
      ),
    );
  }
}

/// A setting's label followed by its info icon.
class SettingLabel extends StatelessWidget {
  const SettingLabel(this.help, {super.key, this.text});

  final SettingHelp help;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return SettingHelpArea(
      help: help,
      child: Row(
        children: [
          Flexible(
            child: Text(
              text ?? help.title,
              style: const TextStyle(fontSize: 18, height: 1),
            ),
          ),
          SettingInfo(help),
        ],
      ),
    );
  }
}
