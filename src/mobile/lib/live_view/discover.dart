import 'dart:async';
import 'dart:io';

import 'live_session.dart';

/// Looks for CrowFeed on the phone's current IPv4 networks, port 5000.
Future<String?> discoverLocalMachine({
  Future<List<String>> Function()? localHosts,
  Future<bool> Function(String host)? probe,
}) async {
  if (localHosts == null &&
      probe == null &&
      Platform.environment.containsKey('FLUTTER_TEST')) {
    return null;
  }
  final hosts = await (localHosts ?? localIpv4Hosts)();
  final check = probe ?? probeMachine;
  for (final self in hosts) {
    final parts = self.split('.');
    if (parts.length != 4) continue;
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    final candidates = [
      for (var i = 1; i <= 254; i++)
        if ('$prefix.$i' != self) '$prefix.$i',
    ];
    const batch = 40;
    for (var i = 0; i < candidates.length; i += batch) {
      final slice = candidates.sublist(
        i,
        i + batch > candidates.length ? candidates.length : i + batch,
      );
      final hits = await Future.wait([
        for (final host in slice) check(host),
      ]);
      for (var j = 0; j < slice.length; j++) {
        if (hits[j]) return slice[j];
      }
    }
  }
  return null;
}

/// Private IPv4 addresses on this phone, skipping loopback.
Future<List<String>> localIpv4Hosts() async {
  final found = <String>[];
  for (final iface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
  )) {
    for (final addr in iface.addresses) {
      if (_isPrivateV4(addr.address)) found.add(addr.address);
    }
  }
  return found;
}

/// True when [host] answers CrowFeed `/health` on port 5000.
Future<bool> probeMachine(String host) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(milliseconds: 250);
  try {
    final request = await client.getUrl(
      Uri.parse('http://$host:$defaultPort/health'),
    );
    final response = await request.close().timeout(
      const Duration(milliseconds: 250),
    );
    await response.drain<void>();
    return response.statusCode == HttpStatus.ok;
  } on Exception {
    return false;
  } finally {
    client.close(force: true);
  }
}

bool _isPrivateV4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]);
  final b = int.tryParse(parts[1]);
  if (a == null || b == null) return false;
  if (a == 10) return true;
  if (a == 192 && b == 168) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  return false;
}
