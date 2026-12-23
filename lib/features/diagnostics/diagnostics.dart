import 'package:material_ui/material_ui.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';
import '../../widgets/sliders.dart';

String _ms(num? v) => v == null ? '—' : '${v.toStringAsFixed(2)} ms';
String _adjustment(int v) => '${v > 0 ? '+' : ''}$v ms';

class _Readings extends StatelessWidget {
  const _Readings(this.values);
  final Map<String, String> values;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final item in values.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.key,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class SyncDashboard extends StatelessWidget {
  const SyncDashboard(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              app.inSession ? app.sessionName : app.deviceName,
              style: context.type.titleLarge,
            ),
            Text(app.phase),
            if (app.isHost)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sync enabled'),
                value: app.syncing,
                onChanged: app.setSync,
              ),
            if (app.busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'Timing estimates compare clocks and playback positions. They cannot measure what you hear. A dash means no reading is available.',
      ),
      const LinkTile(Icons.tune_rounded, 'Audio calibration', '/calibrate'),
      if (!app.inSession)
        const BlankSlate(
          Icons.hub_outlined,
          'No active party',
          'Connect another speaker to compare timing.',
        ),
      if (app.inSession)
        for (final p in app.peers) ...[
          Section('${p.name}${p.id == app.id ? ' (you)' : ''}'),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${p.os} • ${p.transport}',
                  style: context.type.titleMedium,
                ),
                const SizedBox(height: 12),
                if (p.confidence != null)
                  LinearProgressIndicator(
                    borderRadius: BorderRadius.circular(5),
                    minHeight: 6,
                    value: p.confidence!.clamp(0, 1).toDouble(),
                  ),
                const SizedBox(height: 8),
                _Readings({
                  'Sync confidence': p.confidence == null
                      ? '—'
                      : '${(p.confidence! * 100).round()}%',
                  'Ready': p.ready ? 'Yes' : 'No',
                  'Round trip': _ms(p.rttMs),
                  'Clock offset': _ms(p.offsetMs),
                  'Jitter': _ms(p.jitterMs),
                  'Clock skew': p.skewPpm == null
                      ? '—'
                      : '${p.skewPpm!.toStringAsFixed(2)} ppm',
                  'Estimated error': _ms(p.errorMs),
                  'Playback': clockText(p.positionUs),
                  'Buffer': _ms(p.bufferUs / 1000),
                  'Output latency': _ms(p.latencyUs / 1000),
                  'Output route': p.route,
                  'Bluetooth RSSI': p.rssi == null ? '—' : '${p.rssi} dBm',
                  'Battery': p.battery == null ? '—' : '${p.battery}%',
                }),
              ],
            ),
          ),
        ],
      const SizedBox(height: 14),
      const LinkTile(
        Icons.developer_mode_rounded,
        'Developer diagnostics',
        '/diagnostics',
      ),
    ],
  );
}

class Diagnostics extends StatelessWidget {
  const Diagnostics(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Panel(
        child: _Readings({
          'This phone': app.deviceName,
          'Bluetooth': app.bluetoothStatus,
          'Wi-Fi': app.wifiStatus,
          'Session': app.inSession ? app.sessionName : 'None',
          'Role': app.inSession
              ? app.isHost
                    ? 'Host'
                    : 'Client'
              : 'Local player',
          'Route': app.route,
          'Latency estimate': _ms(app.latencyUs / 1000),
          'Buffer': _ms(app.bufferUs / 1000),
          'Underruns': '${app.underruns}',
          'Channels': app.current?.channels.toString() ?? '—',
          'Position': clockText(app.positionUs),
        }),
      ),
      Section(
        'Activity',
        trailing: IconButton(
          onPressed: app.busy ? null : app.refresh,
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
      if (app.logs.isEmpty)
        Text('No events yet.', style: context.type.bodySmall)
      else
        Panel(
          child: SelectableText(
            app.logs.join('\n'),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.6,
            ),
          ),
        ),
    ],
  );
}

class Calibration extends StatelessWidget {
  const Calibration(this.app, {super.key});
  final AppState app;

  void _adjust(int step) =>
      app.setDelay((app.delayMs + step).clamp(-1000, 1000).toInt());

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Current output', style: context.type.bodySmall),
            Text(app.route, style: context.type.titleLarge),
            const SizedBox(height: 12),
            Text('Estimated output latency · ${_ms(app.latencyUs / 1000)}'),
            const SizedBox(height: 8),
            Text(
              'For an external speaker, connect it in system Bluetooth settings and select it as the audio output. Check the delay again when you change outputs.',
              style: context.type.bodySmall,
            ),
          ],
        ),
      ),
      const Section('Manual delay'),
      Panel(
        child: Column(
          children: [
            Text(_adjustment(app.delayMs), style: context.type.headlineLarge),
            CommitSlider(
              min: -1000,
              max: 1000,
              value: app.delayMs.toDouble(),
              divisions: 2000,
              format: (v) => _adjustment(v.round()),
              onCommit: (v) => app.setDelay(v.round()),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final step in const [-10, -5, -1, 1, 5, 10])
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.all(5),
                    ),
                    onPressed:
                        (step < 0 && app.delayMs == -1000) ||
                            (step > 0 && app.delayMs == 1000)
                        ? null
                        : () => _adjust(step),
                    child: Text('${step > 0 ? '+' : ''}$step'),
                  ),
              ],
            ),
            TextButton(
              onPressed: () => app.setDelay(0),
              child: const Text('Reset delay'),
            ),
            Text(
              'Adjustments are saved for this output. Positive values delay this phone.',
              style: context.type.bodySmall,
            ),
          ],
        ),
      ),
      const Section('Measure at the listening position'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Keep the host where you listen. Use a quiet space and a short, distinctive recording you own. Each speaker plays in turn while the host microphone measures its arrival.',
            ),
            const SizedBox(height: 12),
            Text(
              'These acoustic measurements depend on microphone position, echoes and the recording. Review the suggestions before applying them.',
              style: context.type.bodySmall,
            ),
            const SizedBox(height: 18),
            if (app.isHost && app.peers.length > 1)
              FilledButton.icon(
                icon: const Icon(Icons.mic_none_rounded),
                onPressed: app.busy
                    ? null
                    : () async {
                        final consent = await confirm(
                          context,
                          'Allow a local measurement?',
                          'Select your reference recording. During playback, the host records nearby sound through its microphone, processes it locally and discards the recording. Make sure everyone nearby agrees.',
                          'Choose recording',
                        );
                        if (consent) await app.calibrate();
                      },
                label: const Text('Measure speakers'),
              )
            else
              const Text(
                'Start this measurement on the host with at least two connected phones.',
              ),
            if (app.busy) ...[const SizedBox(height: 10), Text(app.phase)],
          ],
        ),
      ),
      if (app.suggestions.isNotEmpty || app.suggestionMs != null) ...[
        const Section('Suggested adjustments'),
        Panel(
          child: Column(
            children: [
              _Readings({
                if (app.suggestions.isEmpty && app.suggestionMs != null)
                  app.deviceName: _adjustment(app.suggestionMs!),
                for (final (i, p) in app.peers.indexed)
                  if (app.suggestions[p.id] != null)
                    '${i + 1}. ${p.name}': _adjustment(app.suggestions[p.id]!),
              }),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => app.acceptCalibration(true),
                    child: const Text('Apply'),
                  ),
                  OutlinedButton(
                    onPressed: () => app.acceptCalibration(false),
                    child: const Text('Discard'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
