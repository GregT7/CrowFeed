import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'presets.dart';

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
        'Pick at least one. With one food, blanks fill the other reel cells.',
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
  static const mode = SettingHelp(
    'mode',
    'Preset',
    'Fills the mapped settings for a training step. '
        'You can still edit every field afterward. '
        'A later edit shows Custom.',
  );

  static SettingHelp modeFor(String name) {
    return SettingHelp('mode_$name', presetLabel(name), presetInfoText(name));
  }
  static const buttonAction = SettingHelp(
    'button_action',
    'Button Action',
    'What happens when the crow presses the arcade button.',
  );
  static const payFood = SettingHelp(
    'pay_food',
    'Pay Food',
    'With Pay, this is the food every press drops. '
        'With None, it is only the picture on the machine screen.\n\n'
        '$payFoodNote',
  );
  static const playStart = SettingHelp(
    'play_start',
    'Start Animation & Sound',
    'Plays the intro animation and its sound together when a session '
        'starts. Turning it off skips both.',
  );
  static const playCount = SettingHelp(
    'play_count',
    'Roll Count Animation & Sound',
    'Plays the animation and sound that count out the rolls left, '
        'at the start of a session and after each round. '
        'Turning it off skips both.',
  );
  static const playEnd = SettingHelp(
    'play_end',
    'End Animation & Sound',
    'Plays the ending animation and its sound together when the session '
        'is over. Turning it off skips both.',
  );
  static const sounds = {
    'sound_start': SettingHelp(
      'sound_start',
      'Start Sound',
      'Plays the start cue when Start Animation & Sound is on.',
    ),
    'sound_count': SettingHelp(
      'sound_count',
      'Count Sound',
      'Plays the count cue while Roll Count Animation & Sound shows the '
          'rolls left.',
    ),
    'sound_spin': SettingHelp(
      'sound_spin',
      'Spin Sound',
      'Plays the reel spin cue.',
    ),
    'sound_column_stop': SettingHelp(
      'sound_column_stop',
      'Column Stop Sound',
      'Plays each time a reel column stops.',
    ),
    'sound_win': SettingHelp(
      'sound_win',
      'Win Sound',
      'Plays when a spin lands a winning line.',
    ),
    'sound_lose': SettingHelp(
      'sound_lose',
      'Lose Sound',
      'Plays when a spin has no winning line.',
    ),
    'sound_drop': SettingHelp(
      'sound_drop',
      'Drop Sound',
      'Plays when the machine drops food.',
    ),
    'sound_busy': SettingHelp(
      'sound_busy',
      'Busy Sound',
      'Plays when the button is pressed during a round.',
    ),
    'sound_out_of_food': SettingHelp(
      'sound_out_of_food',
      'Out Of Food Sound',
      'Plays when the chosen hopper is empty.',
    ),
    'sound_end': SettingHelp(
      'sound_end',
      'End Sound',
      'Plays the end cue when End Animation & Sound is on.',
    ),
  };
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
    'debounce_ms': SettingHelp(
      'debounce_ms',
      'Button Debounce',
      'How many seconds the arcade button ignores repeat presses, so one '
          'peck counts once. It takes effect after the game restarts.',
    ),
  };
}

const payFoodNote =
    'The crow earns Pay Food by pressing the button, which uses a roll. '
    'Feed Now is you dropping any food from your phone without using a roll.';

/// The icon and color that mark each preset.
(IconData, Color) presetStyle(String name) => switch (name) {
  'tray' => (Icons.inventory_2, Pixel.teal),
  'button_pay' => (Icons.monetization_on, Pixel.green),
  'short_slot' => (Icons.school, Pixel.orange),
  'full' => (Icons.casino, Pixel.pink),
  _ => (Icons.tune, Pixel.purple),
};

/// The icon and color that mark each button action.
(IconData, Color) actionStyle(String action) => switch (action) {
  'none' => (Icons.block, Pixel.edgeLight),
  'pay' => (Icons.monetization_on, Pixel.green),
  _ => (Icons.casino, Pixel.pink),
};

const actionHelp = {
  'none': (
    'None',
    'Pressing the arcade button does nothing. You hand out food with Feed Now.',
  ),
  'pay': (
    'Pay',
    'Every press instantly drops one serving of the Pay Food you pick. '
        'There are no reels and no losing.',
  ),
  'slot': (
    'Slot',
    'A press spins the reels. Food drops only when three matching foods '
        'line up.',
  ),
};

(IconData, Color) _rowStyle(String key, String mode) => switch (key) {
  'button_action' => actionStyle('${presetMaps[mode]?['button_action']}'),
  'foods' => (Icons.restaurant, Pixel.green),
  'pay_food' => (Icons.monetization_on, Pixel.gold),
  'win_rate' => (Icons.percent, Pixel.teal),
  'spin_ms' => (Icons.timer, Pixel.blue),
  'column_stop_gap_ms' => (Icons.skip_next, Pixel.blue),
  'result_pause_ms' => (Icons.pause, Pixel.blue),
  'win_highlight_ms' => (Icons.star, Pixel.gold),
  'win_popup_ms' => (Icons.emoji_events, Pixel.gold),
  'roll_limit' => (Icons.casino, Pixel.pink),
  'total_reward_cutoff' => (Icons.flag, Pixel.orange),
  'play_start' => (Icons.play_arrow, Pixel.green),
  'play_count' => (Icons.animation, Pixel.orange),
  'play_end' => (Icons.stop, Pixel.red),
  _ => (Icons.volume_up, Pixel.purple),
};

Widget _helpContent(SettingHelp help) {
  if (help.id == SettingHelp.buttonAction.id) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(help.text),
        for (final MapEntry(key: action, value: (name, text))
            in actionHelp.entries)
          _ActionRow(action: action, name: name, text: text),
      ],
    );
  }
  if (help.id.startsWith('mode_')) {
    final mode = help.id.substring(5);
    final rows = presetRows(mode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FoodText(presetPurpose(mode)),
        if (rows.isNotEmpty) const SizedBox(height: 10),
        for (final (i, (key, label, value)) in rows.indexed)
          Container(
            color: i.isEven ? Pixel.field : Pixel.panelAlt,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                PixelIcon(
                  _rowStyle(key, mode).$1,
                  size: 18,
                  color: _rowStyle(key, mode).$2,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FoodText(
                    '$label: $value',
                    style: const TextStyle(fontSize: 17, height: 1.1),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
  return FoodText(help.text);
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.action,
    required this.name,
    required this.text,
  });

  final String action;
  final String name;
  final String text;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = actionStyle(action);
    return Container(
      key: Key('action-help-$action'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(8),
      decoration: PixelFill(fill: PixelFill.tint(color, 0.25), frame: color),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PixelIcon(icon, size: 28, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.1,
                    color: Color.lerp(color, Colors.white, 0.3),
                  ),
                ),
                Text(text, style: const TextStyle(fontSize: 17, height: 1.15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Explains [help] in a popup that any tap closes.
Future<void> showSettingHelp(BuildContext context, SettingHelp help) {
  FocusManager.instance.primaryFocus?.unfocus();
  final (IconData? icon, Color accent) = help.id.startsWith('mode_')
      ? presetStyle(help.id.substring(5))
      : (null, Pixel.teal);
  return showDialog<void>(
    context: context,
    builder: (context) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: SizedBox.expand(
        child: PixelDialog(
          key: const Key('setting-help'),
          title: Text(help.title),
          content: _helpContent(help),
          accent: accent,
          icon: icon,
        ),
      ),
    ),
  );
}

/// A labeled chip that explains one preset.
class PresetChip extends StatelessWidget {
  const PresetChip(this.mode, {super.key});

  final String mode;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = presetStyle(mode);
    final help = SettingHelp.modeFor(mode);
    return Semantics(
      button: true,
      label: 'About ${help.title}',
      child: GestureDetector(
        key: Key('info-${help.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => showSettingHelp(context, help),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: PixelFill(
            fill: PixelFill.tint(color, 0.3),
            frame: color,
            width: 2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PixelIcon(
                icon,
                size: 16,
                color: Color.lerp(color, Colors.white, 0.25),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  help.title,
                  style: const TextStyle(fontSize: 16, height: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
