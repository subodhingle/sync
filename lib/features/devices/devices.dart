import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';
import '../../widgets/sliders.dart';
import '../session/session.dart';
import '../speaker_mode/speakers.dart';

class Devices extends StatelessWidget {
  const Devices(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    if (!app.inSession) {
      return PageBody(
        children: [
          BlankSlate(
            Icons.speaker_group_outlined,
            'Start listening together',
            'Create a party to invite speakers, or join one nearby. The host controls playback.',
            action: Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(
                  onPressed: () => context.push('/create'),
                  child: const Text('Create Party'),
                ),
                OutlinedButton(
                  onPressed: () => context.push('/join'),
                  child: const Text('Join Party'),
                ),
              ],
            ),
          ),
          const Section('This phone'),
          Panel(
            padding: 0,
            child: LinkTile(
              Icons.tune_rounded,
              app.deviceName,
              '/calibrate',
              detail: app.route,
            ),
          ),
        ],
      );
    }
    final host = app.isHost;
    return PageBody(
      children: [
        Text(app.sessionName, style: context.type.headlineMedium),
        Text(
          '${host
              ? 'Host'
              : app.canControl
              ? 'Playback controller'
              : 'Speaker'} • ${modeLabels[app.mode] ?? app.mode}',
          style: TextStyle(color: context.colors.primary),
        ),
        const SizedBox(height: 10),
        Text(app.phase),
        if (app.pending.isNotEmpty && host) ...[
          const Section('Join requests'),
          for (final peer in app.pending)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                color: context.colors.surfaceContainerHighest,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(peer.name, style: context.type.titleMedium),
                    Text(
                      '${peer.os} • ${peer.transport}',
                      style: context.type.bodySmall,
                    ),
                    if (app.check(peer.id) case final String code) ...[
                      const SizedBox(height: 8),
                      Text(
                        code,
                        style: context.type.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Text('Compare with the code on their phone.'),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => app.approve(peer.id, true),
                          child: const Text('Approve'),
                        ),
                        OutlinedButton(
                          onPressed: () => app.approve(peer.id, false),
                          child: const Text('Reject'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 14),
        if (host) ...[
          Panel(
            padding: 4,
            child: Column(
              children: [
                if (!app.locked)
                  ExpansionTile(
                    key: PageStorageKey('invite-${app.sessionName}'),
                    initiallyExpanded: app.peers.length < 2,
                    leading: const Icon(Icons.person_add_alt_1_outlined),
                    title: const Text('Invite speakers'),
                    childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    children: [
                      if (app.mode != 'ble' && app.invite.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: QrImageView(
                            data: app.invite,
                            size: 184,
                            backgroundColor: Colors.white,
                            semanticsLabel:
                                'Invitation code for ${app.sessionName}',
                          ),
                        ),
                        const SizedBox(height: 12),
                        SelectableText(app.endpoint),
                      ],
                      const SizedBox(height: 12),
                      const Text('Temporary PIN'),
                      SelectableText(
                        app.pin,
                        style: context.type.headlineMedium?.copyWith(
                          letterSpacing: 5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        app.mode == 'ble'
                            ? 'Choose this party in Nearby and enter the PIN. Import the same file on every phone.'
                            : 'On another phone connected to this network, tap Join Party and scan this code. Approve only people you know.',
                        textAlign: TextAlign.center,
                        style: context.type.bodySmall,
                      ),
                    ],
                  ),
                SwitchListTile(
                  title: const Text('Lock party'),
                  subtitle: const Text('Block new requests'),
                  value: app.locked,
                  onChanged: app.lock,
                ),
                SwitchListTile(
                  title: const Text('Synchronize playback'),
                  value: app.syncing,
                  onChanged: app.setSync,
                ),
                if (app.peers.length > 1)
                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: const Text('Return playback control to host'),
                    onTap: () => app.transfer(app.id),
                  ),
                if (app.mode != 'ble')
                  SwitchListTile(
                    title: const Text('Use Opus for new transfers'),
                    subtitle: const Text(
                      'Compress stereo 48 kHz, 16-bit PCM WAV before playback. Other files are sent unchanged.',
                    ),
                    value: app.opus,
                    onChanged: app.setOpus,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          CommitSlider(
            label: 'Master volume',
            value: app.master,
            icon: Icons.volume_up_rounded,
            onCommit: app.setMaster,
          ),
        ] else if (app.mode == 'ble') ...[
          OutlinedButton.icon(
            onPressed: app.busy ? null : app.importMusic,
            icon: const Icon(Icons.audio_file_outlined),
            label: const Text('Select matching file'),
          ),
          const SizedBox(height: 12),
        ],
        Panel(
          padding: 2,
          child: Column(
            children: [
              const LinkTile(
                Icons.speaker_group_outlined,
                'Speaker arrangement',
                '/speakers',
              ),
              LinkTile(
                Icons.spatial_audio_off_rounded,
                'Audio calibration',
                '/calibrate',
                detail: app.route,
              ),
              const LinkTile(Icons.insights_rounded, 'Sync dashboard', '/sync'),
            ],
          ),
        ),
        Section('Speakers · ${app.peers.length}'),
        for (final peer in app.peers)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Device(app, peer, key: ValueKey(peer.id)),
          ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout_rounded),
          label: Text(host ? 'End party' : 'Leave party'),
          onPressed: () async {
            if (host &&
                !await confirm(
                  context,
                  'End party?',
                  'All speakers will disconnect.',
                  'End party',
                ))
              return;
            await app.leave();
            if (context.mounted) context.go('/home');
          },
        ),
      ],
    );
  }
}

class _Device extends StatelessWidget {
  const _Device(this.app, this.peer, {super.key});
  final AppState app;
  final Peer peer;

  @override
  Widget build(BuildContext context) {
    final self = peer.id == app.id;
    final label = '${peer.name}${self ? " (you)" : ""}';
    return Panel(
      padding: 2,
      child: ExpansionTile(
        leading: Icon(
          peer.muted
              ? Icons.volume_off_rounded
              : peer.ready
              ? Icons.speaker_rounded
              : Icons.hourglass_empty_rounded,
        ),
        title: Text(label),
        subtitle: Text(
          '${peer.os} • ${peer.transport}\n${peer.ready ? "Ready" : "Waiting"} • ${channels[peer.channel] ?? peer.channel}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        children: [
          Text(peer.route),
          if (peer.rttMs != null)
            Text('Round trip ${peer.rttMs!.toStringAsFixed(1)} ms'),
          if (peer.battery != null) Text('Battery ${peer.battery}%'),
          if (app.isHost) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mute'),
              value: peer.muted,
              onChanged: (v) => app.assign(peer.id, muted: v),
            ),
            CommitSlider(
              label: 'Speaker gain',
              value: peer.gain,
              onCommit: (v) => app.assign(peer.id, gain: v),
            ),
            CommitSlider(
              label: 'Delay',
              min: -1000,
              max: 1000,
              divisions: 2000,
              value: peer.delayMs.toDouble(),
              format: (v) => '${v.round()} ms',
              onCommit: (v) => app.assign(peer.id, delayMs: v.round()),
            ),
            ChannelSelector(app, peer),
            if (!self) ...[
              TextButton.icon(
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Delegate playback controls'),
                onPressed: () async {
                  if (await confirm(
                    context,
                    'Delegate playback?',
                    '${peer.name} can control playback while you keep hosting and managing the party.',
                    'Delegate',
                  )) {
                    await app.transfer(peer.id);
                  }
                },
              ),
              TextButton.icon(
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Remove speaker'),
                onPressed: () async {
                  if (await confirm(
                    context,
                    'Remove speaker?',
                    'Disconnect ${peer.name} and revoke access.',
                    'Remove',
                  )) {
                    await app.remove(peer.id);
                  }
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}
