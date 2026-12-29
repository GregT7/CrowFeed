import 'package:shared_preferences/shared_preferences.dart';

const _key = 'machine_address';

/// The address the user last watched, or an empty string.
Future<String> loadMachineAddress() async =>
    await SharedPreferencesAsync().getString(_key) ?? '';

Future<void> saveMachineAddress(String address) =>
    SharedPreferencesAsync().setString(_key, address);
