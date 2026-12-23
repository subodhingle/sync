import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';

const modeLabels = {
  'hybrid': 'Hybrid',
  'lan': 'Local network',
  'ble': 'Bluetooth only',
};

class CreateParty extends StatefulWidget {
  const CreateParty(this.app, {super.key});
  final AppState app;

  @override
  State<CreateParty> createState() => _CreatePartyState();
}

class _CreatePartyState extends State<CreateParty> {
  String name = 'House party';
  String mode = 'hybrid';

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      TextFormField(
        initialValue: name,
        onChanged: (s) => setState(() => name = s),
        decoration: const InputDecoration(labelText: 'Party name'),
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
      ),
      const Section('Connection'),
      for (final (type, icon, detail) in const [
        (
          'hybrid',
          Icons.hub_outlined,
          'Recommended. Find phones over Bluetooth and share music on Wi-Fi or a hotspot.',
        ),
        (
          'lan',
          Icons.wifi,
          'Use a QR code, local discovery or an address. All phones need the same network.',
        ),
        (
          'ble',
          Icons.bluetooth,
          'Each phone must import an identical copy of the file. Timing and group size depend on the phones.',
        ),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            padding: 4,
            color: mode == type ? context.colors.surfaceContainerHighest : null,
            child: Semantics(
              selected: mode == type,
              child: ListTile(
                leading: Icon(icon),
                title: Text(modeLabels[type]!),
                subtitle: Text(detail),
                trailing: Icon(
                  mode == type ? Icons.check_circle : Icons.circle_outlined,
                ),
                onTap: () => setState(() => mode = type),
              ),
            ),
          ),
        ),
      const SizedBox(height: 10),
      Text(
        'Approved devices can receive a copy of your selection in network modes. Only share recordings you have permission to distribute.',
        style: context.type.bodySmall,
      ),
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed:
            name.trim().isEmpty || widget.app.busy || widget.app.inSession
            ? null
            : () => widget.app.create(name.trim(), mode),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Create Party'),
      ),
      if (widget.app.busy) Text(widget.app.phase),
    ],
  );
}

class JoinParty extends StatefulWidget {
  const JoinParty(this.app, {super.key});
  final AppState app;

  @override
  State<JoinParty> createState() => _JoinPartyState();
}

class _JoinPartyState extends State<JoinParty> {
  final _address = TextEditingController();
  final _pin = TextEditingController();
  bool ble = false;
  String? nearbyName;
  bool connecting = false;

  @override
  void dispose() {
    _address.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _join([String? invite]) async {
    if (connecting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => connecting = true);
    try {
      await widget.app.join(
        invite ?? _address.text.trim(),
        invite == null ? _pin.text.trim() : '',
        ble: invite == null && ble,
      );
    } finally {
      if (mounted) setState(() => connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = !widget.app.inSession && widget.app.check('host') != null;
    final blocked = connecting || widget.app.busy || widget.app.inSession;
    if (pending || blocked) {
      return PopScope(
        canPop: !connecting,
        onPopInvokedWithResult: (popped, _) {
          if (popped &&
              !widget.app.inSession &&
              widget.app.check('host') != null)
            widget.app.leave();
        },
        child: PageBody(
          children: [
            Panel(
              child: Column(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: context.colors.primary,
                    size: 44,
                  ),
                  const SizedBox(height: 18),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.app.phase,
                      textAlign: TextAlign.center,
                      style: context.type.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Compare the verification code with the host before they approve your phone.',
                    textAlign: TextAlign.center,
                  ),
                  if (pending && !connecting)
                    TextButton(
                      onPressed: widget.app.leave,
                      child: const Text('Cancel request'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return PageBody(
      children: [
        Panel(
          padding: 2,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.qr_code_scanner_rounded),
                title: const Text('Scan a party code'),
                subtitle: const Text('On the same Wi-Fi or hotspot'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: blocked
                    ? null
                    : () async {
                        final result = await context.push<String>('/scan');
                        if (mounted && result != null) await _join(result);
                      },
              ),
              ListTile(
                leading: const Icon(Icons.radar_rounded),
                title: const Text('Nearby parties'),
                subtitle: const Text('Bluetooth and local network'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: blocked
                    ? null
                    : () async {
                        final selection = await context
                            .push<(String, String, bool)>('/nearby');
                        if (!mounted || selection == null) return;
                        setState(() {
                          _address.text = selection.$1;
                          nearbyName = selection.$2;
                          ble = selection.$3;
                          _pin.clear();
                        });
                      },
              ),
            ],
          ),
        ),
        Section(
          nearbyName ?? 'Enter an address',
          trailing: nearbyName == null
              ? null
              : TextButton(
                  onPressed: blocked
                      ? null
                      : () => setState(() {
                          _address.clear();
                          _pin.clear();
                          nearbyName = null;
                          ble = false;
                        }),
                  child: const Text('Clear'),
                ),
        ),
        if (!ble)
          TextField(
            controller: _address,
            enabled: !blocked && nearbyName == null,
            decoration: const InputDecoration(
              labelText: 'Host IP and port',
              hintText: '192.168.1.12:8000',
            ),
            autocorrect: false,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
          ),
        const SizedBox(height: 14),
        TextField(
          controller: _pin,
          enabled: !blocked,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: const InputDecoration(
            labelText: '6-digit PIN',
            prefixIcon: Icon(Icons.lock_outline),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed:
              blocked || _address.text.trim().isEmpty || _pin.text.length != 6
              ? null
              : () => _join(),
          child: const Text('Ask to join'),
        ),
        const SizedBox(height: 16),
        Text(widget.app.phase, style: context.type.titleMedium),
        const SizedBox(height: 8),
        Text(
          'The host must approve your phone. For Bluetooth only, add the same audio file in Library.',
          style: context.type.bodySmall,
        ),
      ],
    );
  }
}

class Nearby extends StatefulWidget {
  const Nearby(this.app, {super.key});
  final AppState app;
  @override
  State<Nearby> createState() => _NearbyState();
}

class _NearbyState extends State<Nearby> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.app.scan();
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return PageBody(
      children: [
        Text(
          'Keep the host nearby with its party open. Allow Bluetooth and local network access when prompted.',
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: app.busy ? null : app.scan,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Scan again'),
        ),
        for (final (isBle, entries) in [
          (false, app.nearby),
          (true, app.bleNearby),
        ]) ...[
          Section(isBle ? 'Bluetooth' : 'Local network'),
          if (entries.isEmpty)
            Text(
              isBle
                  ? 'No nearby parties yet. ${app.bluetoothStatus}'
                  : 'No parties found. ${app.wifiStatus}',
              style: context.type.bodySmall,
            ),
          for (final e in entries.entries)
            ListTile(
              leading: Icon(
                isBle ? Icons.bluetooth_rounded : Icons.wifi_rounded,
              ),
              title: Text(e.value),
              subtitle: Text(isBle ? 'Connect with PIN' : e.key),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.pop((e.key, e.value, isBle)),
            ),
        ],
        const SizedBox(height: 20),
        const LinkTile(
          Icons.settings_outlined,
          'Check permissions',
          '/permissions',
        ),
      ],
    );
  }
}

class QrScanner extends StatefulWidget {
  const QrScanner({super.key});
  @override
  State<QrScanner> createState() => _QrScannerState();
}

class _QrScannerState extends State<QrScanner> {
  bool done = false;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AspectRatio(
          aspectRatio: 1,
          child: MobileScanner(
            onDetect: (capture) {
              for (final code in capture.barcodes) {
                if (!done &&
                    code.format == BarcodeFormat.qrCode &&
                    code.rawValue != null) {
                  done = true;
                  context.pop(code.rawValue);
                }
              }
            },
            errorBuilder: (_, _) => Center(
              child: SingleChildScrollView(
                child: BlankSlate(
                  Icons.no_photography_outlined,
                  'Camera unavailable',
                  'Allow camera access in settings, or return to enter the host address.',
                  action: OutlinedButton(
                    onPressed: openAppSettings,
                    child: const Text('Open settings'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      const Text(
        'Point your camera at the invitation on the host’s Devices screen. Only scan codes from someone you trust.',
      ),
    ],
  );
}
