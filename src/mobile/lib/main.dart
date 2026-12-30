import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'cache.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppCache.instance.openDisk();
  runApp(const CrowFeedApp());
}
