import 'package:flutter_hbb/neoview/tailscale.dart';
import 'package:flutter_test/flutter_test.dart';

const _running = '''
{
  "Version": "1.106.6",
  "BackendState": "Running",
  "CurrentTailnet": {"Name": "example", "MagicDNSSuffix": "tail0000.ts.net", "MagicDNSEnabled": true},
  "Self": {
    "HostName": "HomePC", "DNSName": "homepc.tail0000.ts.net.", "OS": "windows",
    "TailscaleIPs": ["100.64.0.1", "fd7a:115c:a1e0::1"], "Online": true
  },
  "Peer": {
    "nodekey:aaa": {
      "HostName": "MacBook-Pro", "DNSName": "macbook.tail0000.ts.net.", "OS": "macOS",
      "TailscaleIPs": ["fd7a:115c:a1e0::3", "100.64.0.3"], "Online": false
    },
    "nodekey:bbb": {
      "HostName": "WORK-LAPTOP", "DNSName": "work-laptop.tail0000.ts.net.", "OS": "windows",
      "TailscaleIPs": ["100.64.0.2"], "Online": true
    },
    "nodekey:ccc": {
      "HostName": "phone", "DNSName": "phone.tail0000.ts.net.", "OS": "android",
      "TailscaleIPs": ["100.64.0.4"]
    }
  }
}
''';

const _loggedOut = '''
{"BackendState": "NeedsLogin", "AuthURL": "", "TailscaleIPs": null,
 "Self": {"HostName": "HomePC", "DNSName": "", "TailscaleIPs": null, "Online": false},
 "Peer": null, "CurrentTailnet": null}
''';

void main() {
  group('TailscaleStatus.tryParse', () {
    test('reads self and peers, online peers first', () {
      final s = TailscaleStatus.tryParse(_running)!;
      expect(s.isRunning, isTrue);
      expect(s.magicDnsEnabled, isTrue);
      expect(s.self!.shortName, 'homepc');
      expect(s.self!.isSelf, isTrue);
      expect(s.peers.map((p) => p.shortName),
          ['work-laptop', 'macbook', 'phone']);
      final mac = s.peers[1];
      expect(mac.ipv4, '100.64.0.3');
      expect(mac.dnsName, 'macbook.tail0000.ts.net');
      expect(mac.online, isFalse);
      expect(s.peers[2].online, isFalse, reason: 'missing Online = offline');
    });

    test('logged out status has no devices', () {
      final s = TailscaleStatus.tryParse(_loggedOut)!;
      expect(s.isRunning, isFalse);
      expect(s.self, isNull);
      expect(s.peers, isEmpty);
    });

    test('non-JSON output gives null', () {
      expect(TailscaleStatus.tryParse('failed to connect'), isNull);
      expect(TailscaleStatus.tryParse(''), isNull);
    });
  });

  group('neoResolveTailscaleId', () {
    final s = TailscaleStatus.tryParse(_running)!;

    test('device names resolve to MagicDNS host:port', () {
      expect(neoResolveTailscaleId('work-laptop', s),
          'work-laptop.tail0000.ts.net:21118');
      expect(neoResolveTailscaleId('WORK-LAPTOP', s),
          'work-laptop.tail0000.ts.net:21118');
      expect(neoResolveTailscaleId('MacBook-Pro', s),
          'macbook.tail0000.ts.net:21118');
      expect(neoResolveTailscaleId('macbook.tail0000.ts.net', s),
          'macbook.tail0000.ts.net:21118');
    });

    test('without MagicDNS names resolve to the IPv4 address', () {
      final noDns = TailscaleStatus.tryParse(_running
          .replaceFirst('"MagicDNSEnabled": true', '"MagicDNSEnabled": false'))!;
      expect(neoResolveTailscaleId('work-laptop', noDns), '100.64.0.2');
    });

    test('RustDesk IDs, IPs, host:port and unknown names are unchanged', () {
      for (final id in [
        '123456789',
        '100.64.0.2',
        'work-laptop.tail0000.ts.net:21118',
        '123456789/r',
        'someone-else',
        '',
      ]) {
        expect(neoResolveTailscaleId(id, s), id);
      }
    });

    test('nothing is resolved when Tailscale is not running', () {
      final out = TailscaleStatus.tryParse(_loggedOut)!;
      expect(neoResolveTailscaleId('homepc', out), 'homepc');
    });
  });
}
