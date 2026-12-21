// NeoView: Tailscale device list and name resolution for the connection page.

import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';

import 'tailscale_cli_io.dart'
    if (dart.library.html) 'tailscale_cli_stub.dart' as cli;

/// RustDesk's default direct-access port (`direct-server`).
const int kNeoDirectPort = 21118;

class TailscaleDevice {
  final String hostName;

  /// MagicDNS FQDN without the trailing dot, e.g. `nampc.tail1234.ts.net`.
  final String dnsName;
  final String? ipv4;
  final String os;
  final bool online;
  final bool isSelf;

  const TailscaleDevice({
    required this.hostName,
    required this.dnsName,
    required this.ipv4,
    required this.os,
    required this.online,
    required this.isSelf,
  });

  String get shortName {
    final first = dnsName.split('.').first;
    return first.isNotEmpty ? first : hostName.toLowerCase();
  }

  bool matches(String input) {
    final s = input.trim().toLowerCase();
    final fqdn = s.endsWith('.') ? s.substring(0, s.length - 1) : s;
    return s == shortName.toLowerCase() ||
        s == hostName.toLowerCase() ||
        (dnsName.isNotEmpty && fqdn == dnsName.toLowerCase());
  }

  /// What RustDesk should connect to, or null when the device has no address.
  String? address({required bool magicDns}) {
    if (magicDns && dnsName.isNotEmpty) return '$dnsName:$kNeoDirectPort';
    return ipv4;
  }

  factory TailscaleDevice.fromJson(Map<String, dynamic> j,
      {required bool isSelf}) {
    final ips = j['TailscaleIPs'];
    String? ipv4;
    if (ips is List) {
      for (final ip in ips) {
        if (ip is String && ip.contains('.')) {
          ipv4 = ip;
          break;
        }
      }
    }
    final dns = (j['DNSName'] as String?) ?? '';
    return TailscaleDevice(
      hostName: (j['HostName'] as String?) ?? '',
      dnsName: dns.endsWith('.') ? dns.substring(0, dns.length - 1) : dns,
      ipv4: ipv4,
      os: (j['OS'] as String?) ?? '',
      online: j['Online'] == true,
      isSelf: isSelf,
    );
  }
}

class TailscaleStatus {
  /// "Running", "NeedsLogin", "Stopped", "Starting", ...
  final String backendState;
  final bool magicDnsEnabled;
  final TailscaleDevice? self;

  /// Online first, then by name.
  final List<TailscaleDevice> peers;

  const TailscaleStatus({
    required this.backendState,
    required this.magicDnsEnabled,
    required this.self,
    required this.peers,
  });

  bool get isRunning => backendState == 'Running';

  /// Parses `tailscale status --json`; null when the text is not that JSON.
  static TailscaleStatus? tryParse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final state = decoded['BackendState'];
    if (state is! String) return null;

    final tailnet = decoded['CurrentTailnet'];
    final magicDns = tailnet is Map && tailnet['MagicDNSEnabled'] == true;

    final selfJson = decoded['Self'];
    final self = state == 'Running' && selfJson is Map<String, dynamic>
        ? TailscaleDevice.fromJson(selfJson, isSelf: true)
        : null;

    final peers = <TailscaleDevice>[];
    final peerJson = decoded['Peer'];
    if (peerJson is Map) {
      for (final p in peerJson.values) {
        if (p is Map<String, dynamic>) {
          peers.add(TailscaleDevice.fromJson(p, isSelf: false));
        }
      }
    }
    peers.sort((a, b) {
      if (a.online != b.online) return a.online ? -1 : 1;
      return a.shortName.compareTo(b.shortName);
    });

    return TailscaleStatus(
      backendState: state,
      magicDnsEnabled: magicDns,
      self: self,
      peers: peers,
    );
  }

  TailscaleDevice? find(String input) {
    for (final d in [if (self != null) self!, ...peers]) {
      if (d.matches(input)) return d;
    }
    return null;
  }
}

/// Maps a Tailscale device name typed or picked by the user to an address
/// RustDesk can connect to directly. Anything else is returned unchanged, so
/// RustDesk IDs, IPs and `host:port` keep their normal behaviour.
String neoResolveTailscaleId(String id, [TailscaleStatus? status]) {
  status ??= TailscaleService.instance.status.value;
  if (status == null || !status.isRunning) return id;
  if (id.isEmpty || id.contains(':') || id.contains('/')) return id;
  if (RegExp(r'^\d+$').hasMatch(id)) return id;
  final device = status.find(id);
  return device?.address(magicDns: status.magicDnsEnabled) ?? id;
}

/// Polls `tailscale status --json` while at least one panel is shown.
class TailscaleService {
  TailscaleService._();
  static final TailscaleService instance = TailscaleService._();

  static const _interval = Duration(seconds: 5);

  final Rx<TailscaleStatus?> status = Rx<TailscaleStatus?>(null);

  /// False until the first refresh has finished.
  final RxBool loaded = false.obs;

  Timer? _timer;
  int _users = 0;
  bool _busy = false;

  bool get cliAvailable => cli.tailscaleCliPath() != null;

  void attach() {
    _users++;
    if (_users == 1) {
      refresh();
      _timer = Timer.periodic(_interval, (_) => refresh());
    }
  }

  void detach() {
    if (_users == 0) return;
    _users--;
    if (_users == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final out = await cli.runTailscaleStatusJson();
      status.value = out == null ? null : TailscaleStatus.tryParse(out);
    } finally {
      _busy = false;
      loaded.value = true;
    }
  }
}
