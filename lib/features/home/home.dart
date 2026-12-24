import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';

class Dashboard extends StatelessWidget {
  const Dashboard(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final connected = app.inSession;
    final count = app.peers.length;
    final quality = app.peers
        .map((p) => p.confidence)
        .whereType<double>()
        .toList();
    return PageBody(
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _Status(Icons.bluetooth_rounded, 'Bluetooth', app.bluetoothStatus),
            _Status(Icons.wifi_rounded, 'Wi-Fi', app.wifiStatus),
          ],
        ),
        const SizedBox(height: 22),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff152756), Color(0xff101736), Color(0xff372269)],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 18,
                        color: Color(0xff89caff),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          connected
                              ? (app.isHost ? 'HOSTING' : 'CONNECTED')
                              : 'LOCAL PLAYBACK',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            letterSpacing: 1.9,
                            color: Color(0xffb5ceff),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    connected ? app.sessionName : 'One song.\nEvery speaker.',
                    style: context.type.headlineLarge?.copyWith(
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                  if (connected) ...[
                    const SizedBox(height: 8),
                    Text(app.phase),
                    _Orbit(app),
                    FilledButton.icon(
                      onPressed: () => context.go('/devices'),
                      icon: Icon(
                        app.isHost
                            ? Icons.person_add_alt_1_rounded
                            : Icons.speaker_group_outlined,
                      ),
                      label: Text(
                        app.isHost ? 'Invite & manage' : 'View speakers',
                      ),
                    ),
                  ] else ...[
                    WaveArtwork(playing: app.playing),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow =
                            constraints.maxWidth <
                            285 * MediaQuery.textScalerOf(context).scale(1);
                        final width = narrow
                            ? constraints.maxWidth
                            : (constraints.maxWidth - 10) / 2;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            SizedBox(
                              width: width,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xff172769),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                onPressed: () => context.push('/create'),
                                child: const Text('Create Party'),
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white54),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                onPressed: () => context.push('/join'),
                                child: const Text('Join Party'),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
          const Panel(
            padding: 0,
            child: LinkTile(
              Icons.speaker_group_outlined,
              'Bluetooth speakers',
              '/outputs',
              detail: 'Play one song on several speakers',
            ),
          ),
          const SizedBox(height: 12),
        Panel(
          padding: 0,
          onTap: () => context.push('/sync'),
          child: IntrinsicHeight(
            child: Row(
              children: [
                _Metric('Active devices', connected ? '$count' : '0'),
                const VerticalDivider(indent: 16, endIndent: 16),
                _Metric(
                  'Sync confidence',
                  !connected || quality.isEmpty || !app.syncing
                      ? '—'
                      : '${(100 * quality.reduce(math.min)).round()}%',
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 14),
                  child: Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
        Section(
          'Music',
          trailing: TextButton(
            onPressed: () => context.go('/library'),
            child: const Text('Library'),
          ),
        ),
        Panel(
          padding: 0,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.library_music_outlined),
                title: const Text('Add local music'),
                subtitle: Text('${app.library.length} saved on this phone'),
                onTap: app.busy ? null : app.importMusic,
                trailing: const Icon(Icons.add_circle_outline),
              ),
              const LinkTile(
                Icons.queue_music_rounded,
                'Queue & playlists',
                '/playlists',
              ),
            ],
          ),
        ),
        const Section('Recent sessions'),
        if (app.history.isEmpty)
          Text(
            'Parties you create or join appear here.',
            style: context.type.bodySmall,
          )
        else
          Panel(
            padding: 0,
            child: Column(
              children: [
                for (final name in app.history.take(5))
                  ListTile(
                    title: Text(name),
                    leading: const Icon(Icons.history_rounded),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.icon, this.label, this.status);
  final IconData icon;
  final String label;
  final String status;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: context.colors.primary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            status.isEmpty ? '$label unchecked' : status,
            style: context.type.bodySmall,
          ),
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: context.type.titleLarge),
          const SizedBox(height: 3),
          Text(label, style: context.type.bodySmall),
        ],
      ),
    ),
  );
}

class _Orbit extends StatelessWidget {
  const _Orbit(this.app);
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final group = app.peers.where((p) => p.id != app.id).toList();
    return Center(
      child: SizedBox.square(
        dimension: 206,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final radius in const [152.0, 110.0, 72.0])
              Container(
                width: radius,
                height: radius,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x555f88ff)),
                ),
              ),
            Tooltip(message: app.deviceName, child: const WaveMark(size: 46)),
            for (int i = 0; i < group.length; i++)
              Transform.translate(
                offset: Offset.fromDirection(
                  2 * math.pi * i / group.length - math.pi / 2,
                  76,
                ),
                child: Tooltip(
                  message: group[i].name,
                  child: CircleAvatar(
                    radius: 17,
                    backgroundColor: group[i].ready
                        ? const Color(0xff87f5e5)
                        : const Color(0xffc5ceef),
                    child: const Icon(
                      Icons.speaker_rounded,
                      color: Color(0xff101736),
                      size: 18,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
