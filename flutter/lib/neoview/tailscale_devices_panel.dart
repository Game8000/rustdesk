// NeoView: "My devices" panel shown beside the remote ID box.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../common.dart';
import '../common/formatter/id_formatter.dart';
import 'tailscale.dart';

/// Lays out the remote ID box with the devices panel to its right. Without
/// Tailscale, or when there is no room, it is exactly the original layout:
/// the ID box alone in a `Flexible`.
class NeoIdBoxWithDevices extends StatelessWidget {
  static const double _idBoxWidth = 360;
  static const double _minPanelWidth = 240;

  final Widget idBox;
  const NeoIdBoxWithDevices({Key? key, required this.idBox}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = isDesktop && TailscaleService.instance.cliAvailable;
    return LayoutBuilder(builder: (context, constraints) {
      final room = constraints.maxWidth >= _idBoxWidth + 12 + _minPanelWidth;
      if (!enabled || !room) {
        return Row(children: [Flexible(child: idBox)]);
      }
      return Row(children: [
        idBox,
        const Expanded(child: TailscaleDevicesPanel()),
      ]);
    });
  }
}

class TailscaleDevicesPanel extends StatefulWidget {
  const TailscaleDevicesPanel({Key? key}) : super(key: key);

  @override
  State<TailscaleDevicesPanel> createState() => _TailscaleDevicesPanelState();
}

class _TailscaleDevicesPanelState extends State<TailscaleDevicesPanel> {
  static const double _height = 176;

  final _service = TailscaleService.instance;
  late final bool _enabled = isDesktop && _service.cliAvailable;

  @override
  void initState() {
    super.initState();
    if (_enabled) _service.attach();
  }

  @override
  void dispose() {
    if (_enabled) _service.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    return Container(
        height: _height,
        margin: const EdgeInsets.only(left: 12, right: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(13)),
          border: Border.all(color: Theme.of(context).colorScheme.background),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(context),
            const SizedBox(height: 6),
            Expanded(child: Obx(() => _body(context))),
          ],
        ),
      );
  }

  Widget _header(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    return Row(
      children: [
        Text('My devices', style: style),
        const SizedBox(width: 6),
        Text('Tailscale',
            style: TextStyle(
                fontSize: 11, color: style?.color?.withOpacity(0.5))),
        const Spacer(),
        IconButton(
          tooltip: 'Refresh',
          iconSize: 18,
          splashRadius: 16,
          visualDensity: VisualDensity.compact,
          onPressed: _service.refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final status = _service.status.value;
    if (status == null) {
      return _note(context,
          _service.loaded.value ? 'Tailscale is not responding.' : 'Loading…');
    }
    if (!status.isRunning) {
      return _note(context,
          'Tailscale is not connected (${status.backendState}). Open Tailscale and log in.');
    }
    final devices = [if (status.self != null) status.self!, ...status.peers];
    if (status.peers.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...devices.map((d) => _row(context, d, status)),
          _note(context, 'No other devices yet. Log in to Tailscale on them.'),
        ],
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: devices.map((d) => _row(context, d, status)).toList(),
    );
  }

  Widget _note(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 8),
      child: Text(text,
          style: TextStyle(
              fontSize: 12,
              color: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.color
                  ?.withOpacity(0.6))),
    );
  }

  Widget _row(
      BuildContext context, TailscaleDevice device, TailscaleStatus status) {
    final textColor = Theme.of(context).textTheme.bodyMedium?.color;
    final dim = textColor?.withOpacity(device.online ? 0.6 : 0.4);
    final canConnect = !device.isSelf &&
        device.address(magicDns: status.magicDnsEnabled) != null;
    final detail = device.isSelf
        ? 'this PC'
        : device.online
            ? (device.ipv4 ?? '')
            : 'offline';

    final row = Row(
      children: [
        Icon(Icons.circle,
            size: 9,
            color: device.online ? Colors.green : Colors.grey.withOpacity(0.6)),
        const SizedBox(width: 8),
        Icon(_osIcon(device.os), size: 16, color: dim),
        const SizedBox(width: 6),
        Expanded(
          child: Text(device.shortName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  color: textColor?.withOpacity(device.online ? 1 : 0.5))),
        ),
        Text(detail, style: TextStyle(fontSize: 11, color: dim)),
        SizedBox(
          width: 30,
          child: canConnect
              ? IconButton(
                  tooltip: 'Connect',
                  iconSize: 18,
                  splashRadius: 14,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _connect(device),
                  icon: const Icon(Icons.arrow_forward, color: MyTheme.accent),
                )
              : null,
        ),
      ],
    );

    if (!canConnect) {
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4), child: row);
    }
    return Tooltip(
      message: 'Click to select, double-click to connect',
      waitDuration: const Duration(milliseconds: 800),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _select(device),
        onDoubleTap: () => _connect(device),
        onSecondaryTapDown: (d) =>
            _showMenu(context, device, status, d.globalPosition),
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 1), child: row),
      ),
    );
  }

  IconData _osIcon(String os) {
    switch (os.toLowerCase()) {
      case 'windows':
        return Icons.desktop_windows_outlined;
      case 'macos':
        return Icons.laptop_mac_outlined;
      case 'linux':
        return Icons.computer_outlined;
      case 'android':
        return Icons.phone_android_outlined;
      case 'ios':
        return Icons.phone_iphone_outlined;
      default:
        return Icons.devices_other_outlined;
    }
  }

  void _select(TailscaleDevice device) {
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.find<IDTextEditingController>().id = device.shortName;
    }
    if (Get.isRegistered<TextEditingController>()) {
      Get.find<TextEditingController>().text = device.shortName;
    }
  }

  void _connect(TailscaleDevice device, {bool isFileTransfer = false}) {
    connect(context, device.shortName, isFileTransfer: isFileTransfer);
  }

  Future<void> _showMenu(BuildContext context, TailscaleDevice device,
      TailscaleStatus status, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
          position & const Size(1, 1), Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: 'connect', child: Text('Connect')),
        PopupMenuItem(value: 'file', child: Text('Transfer file')),
        PopupMenuItem(value: 'copy', child: Text('Copy address')),
      ],
    );
    switch (choice) {
      case 'connect':
        _connect(device);
        break;
      case 'file':
        _connect(device, isFileTransfer: true);
        break;
      case 'copy':
        final address = device.address(magicDns: status.magicDnsEnabled);
        if (address != null) {
          await Clipboard.setData(ClipboardData(text: address));
          showToast('Copied');
        }
        break;
    }
  }
}
