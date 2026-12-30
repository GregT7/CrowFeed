import 'package:shared_preferences/shared_preferences.dart';

const _ssidKey = 'wifi_ssid';
const _passwordKey = 'wifi_password';
const _sshKey = 'ssh_private_key';

/// Values the operator last saved on this phone. Empty strings when unset.
class OperatorSecrets {
  const OperatorSecrets({
    this.wifiSsid = '',
    this.wifiPassword = '',
    this.sshPrivateKey = '',
  });

  final String wifiSsid;
  final String wifiPassword;
  final String sshPrivateKey;
}

Future<OperatorSecrets> loadOperatorSecrets() async {
  final prefs = SharedPreferencesAsync();
  return OperatorSecrets(
    wifiSsid: await prefs.getString(_ssidKey) ?? '',
    wifiPassword: await prefs.getString(_passwordKey) ?? '',
    sshPrivateKey: await prefs.getString(_sshKey) ?? '',
  );
}

Future<void> saveOperatorSecrets(OperatorSecrets secrets) async {
  final prefs = SharedPreferencesAsync();
  await prefs.setString(_ssidKey, secrets.wifiSsid);
  await prefs.setString(_passwordKey, secrets.wifiPassword);
  await prefs.setString(_sshKey, secrets.sshPrivateKey);
}
