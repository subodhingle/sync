import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';

class Splash extends StatelessWidget {
  const Splash(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const WaveMark(size: 80),
              const SizedBox(height: 16),
              Text('SyncWave', style: context.type.headlineLarge),
              const SizedBox(height: 32),
              if (app.error.isEmpty)
                const CircularProgressIndicator(strokeWidth: 2)
              else ...[
                Text(app.error),
                TextButton(onPressed: app.init, child: const Text('Try again')),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class Welcome extends StatelessWidget {
  const Welcome({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 36),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const WaveMark(size: 40),
                    const SizedBox(width: 12),
                    Text('SyncWave', style: context.type.titleLarge),
                  ],
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xff111632),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const WaveArtwork(height: 172, playing: true),
                ),
                const SizedBox(height: 32),
                Text(
                  'Turn nearby phones into speakers.',
                  style: context.type.headlineLarge,
                ),
                const SizedBox(height: 14),
                Text(
                  'Pick a recording on one phone and listen together on your Wi-Fi or hotspot. No internet or account needed.',
                  style: context.type.bodyLarge,
                ),
                const SizedBox(height: 16),
                Text(
                  'No Wi-Fi? Import the same file on each phone and sync over Bluetooth.',
                  style: context.type.bodyMedium?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 36),
                FilledButton.icon(
                  onPressed: () => context.push('/permissions'),
                  label: const Text('Get started'),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class Permissions extends StatelessWidget {
  const Permissions(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: PageBody(
          children: [
            Text(
              'You choose what to allow.',
              style: context.type.headlineMedium,
            ),
            const SizedBox(height: 12),
            const Text(
              'SyncWave asks for access when you use a feature. You can play files on this phone without pairing.',
            ),
            const SizedBox(height: 16),
            Panel(
              padding: 4,
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.bluetooth_rounded),
                    title: Text('Bluetooth'),
                    subtitle: Text(
                      'Find nearby parties and exchange playback commands. Use local network mode if unavailable.',
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.wifi_rounded),
                    title: const Text('Local network'),
                    subtitle: Text(
                      Platform.isIOS
                          ? 'Allow Local Network when prompted. If denied, enable it for SyncWave in Settings → Privacy & Security.'
                          : 'Connect your phones to the same Wi-Fi or hotspot. Allow nearby device access when requested.',
                    ),
                  ),
                  const ListTile(
                    leading: Icon(Icons.qr_code_scanner_rounded),
                    title: Text('Camera'),
                    subtitle: Text(
                      'Only for scanning a party invitation. You can also enter an address.',
                    ),
                  ),
                  const ListTile(
                    leading: Icon(Icons.mic_none_rounded),
                    title: Text('Microphone'),
                    subtitle: Text(
                      'Optional acoustic calibration. Temporary recordings are processed locally and discarded.',
                    ),
                  ),
                  const ListTile(
                    leading: Icon(Icons.audio_file_outlined),
                    title: Text('Your music'),
                    subtitle: Text(
                      'Choose files with the system picker. Share only music you’re authorized to send to other phones.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            TextButton(
              onPressed: openAppSettings,
              child: const Text('Open system settings'),
            ),
          ],
        ),
      ),
      if (!app.onboarded)
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: app.onboard,
                child: const Text('Continue'),
              ),
            ),
          ),
        ),
    ],
  );
}

class Settings extends StatelessWidget {
  const Settings(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Panel(
        padding: 4,
        child: ListTile(
          leading: const Icon(Icons.phone_iphone_rounded),
          title: Text(app.deviceName),
          subtitle: const Text('Visible to party members'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final value = await askName(
              context,
              'Device name',
              initial: app.deviceName,
            );
            if (value != null) await app.settings(deviceName: value);
          },
        ),
      ),
      const Section('Appearance'),
      Wrap(
        spacing: 10,
        children: [
          for (final entry in const {
            ThemeMode.dark: 'Dark',
            ThemeMode.light: 'Light',
            ThemeMode.system: 'System',
          }.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: app.theme == entry.key,
              onSelected: (_) => app.settings(theme: entry.key),
            ),
        ],
      ),
      const Section('Sound'),
      Panel(
        padding: 2,
        child: Column(
          children: [
            LinkTile(
              Icons.tune_rounded,
              'Audio calibration',
              '/calibrate',
              detail: app.route,
            ),
            const LinkTile(Icons.equalizer_rounded, 'Equalizer & fades', '/eq'),
            const LinkTile(
              Icons.spatial_audio_off_outlined,
              'Speaker arrangement',
              '/speakers',
            ),
          ],
        ),
      ),
      const Section('Connections'),
      Panel(
        padding: 2,
        child: Column(
          children: [
            const LinkTile(Icons.lock_outline, 'Permissions', '/permissions'),
            const LinkTile(Icons.insights_rounded, 'Synchronization', '/sync'),
            const LinkTile(
              Icons.developer_mode_rounded,
              'Developer diagnostics',
              '/diagnostics',
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Refresh device status'),
              onTap: app.busy ? null : app.refresh,
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      const Text(
        'SyncWave is free software under GNU GPL version 3. It comes without warranty.',
      ),
      const SizedBox(height: 8),
      const SelectableText('https://github.com/subodhingle/sync'),
      TextButton(
        onPressed: () => showLicensePage(
          context: context,
          applicationName: 'SyncWave',
          applicationVersion: '0.2.0',
          applicationLegalese: '© 2026 SyncWave contributors · GPL-3.0-only',
          applicationIcon: const WaveMark(size: 58),
        ),
        child: const Text('Open-source licenses'),
      ),
    ],
  );
}
