import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _timeout = Duration(seconds: 3);

String? tailscaleCliPath() {
  final String path;
  if (Platform.isWindows) {
    path = r'C:\Program Files\Tailscale\tailscale.exe';
  } else if (Platform.isMacOS) {
    path = '/Applications/Tailscale.app/Contents/MacOS/Tailscale';
  } else {
    return null;
  }
  return File(path).existsSync() ? path : null;
}

/// stdout of `tailscale status --json`, or null when it cannot be run.
/// The exit code is ignored: the JSON is printed in states such as NeedsLogin too.
Future<String?> runTailscaleStatusJson() async {
  final path = tailscaleCliPath();
  if (path == null) return null;
  Process? process;
  try {
    process = await Process.start(path, ['status', '--json']);
    final stdoutText = process.stdout.transform(utf8.decoder).join();
    process.stderr.drain<void>();
    await process.exitCode.timeout(_timeout);
    return await stdoutText;
  } on TimeoutException {
    process?.kill();
    return null;
  } catch (_) {
    return null;
  }
}
