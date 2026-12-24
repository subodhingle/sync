import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, setEquals;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../services/audio/outputs.dart';
import '../../widgets/parts.dart';

class BluetoothSpeakers extends StatefulWidget {
  const BluetoothSpeakers(
    this.app, {
    super.key,
    this.routes = const SpeakerRoutes(),
  });
  final AppState app;
  final SpeakerRoutes routes;

  @override
  State<BluetoothSpeakers> createState() => _BluetoothSpeakersState();
}

class _BluetoothSpeakersState extends State<BluetoothSpeakers>
    with WidgetsBindingObserver {
  OutputSnapshot? snapshot;
  Set<String> chosen = {};
  String? error;
  Timer? timer;
  bool busy = false;
  bool reading = false;
  bool edited = false;
  int revision = 0;
  bool get android => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watch();
  }

  void _watch() {
    timer?.cancel();
    _refresh();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _watch();
    } else {
      timer?.cancel();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String _explain(Object e) => e is PlatformException && e.message != null
      ? e.message!
      : 'Could not reach the phone’s audio controls. Check your connections, then refresh.';

  Future<void> _refresh({bool manual = false}) async {
    if (busy || reading) return;
    reading = true;
    final ticket = revision;
    try {
      final data = await widget.routes.list();
      if (!mounted || ticket != revision) return;
      setState(() {
        if (manual || snapshot == null) error = null;
        snapshot = data;
        chosen = (edited ? chosen : data.selected).intersection(
          data.candidates,
        );
      });
    } catch (e) {
      if (mounted && ticket == revision) setState(() => error = _explain(e));
    } finally {
      reading = false;
    }
  }

  Future<void> _configure(Set<String> ids) async {
    if (busy || widget.app.playing || widget.app.busy) return;
    revision++;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.routes.configure(ids);
      if (!mounted) return;
      setState(() {
        edited = false;
        snapshot = result;
        chosen = result.selected.intersection(result.candidates);
        if (!setEquals(ids, result.selected)) {
          error = 'The phone did not accept this group. Try the system audio controls.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = _explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _open({bool pairing = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final opened = await widget.routes.open(pairing: pairing);
      if (!opened && mounted) {
        setState(
          () => error = 'Open Bluetooth in your phone’s settings to connect the speakers.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = _explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _output(SpeakerOutput output, OutputSnapshot data) {
    final selectable = data.candidates.contains(output.id);
    final selected = chosen.contains(output.id);
    final configured = data.selected.contains(output.id);
    final subtitle = output.active
        ? 'Active audio route'
        : configured
        ? 'In group • awaiting playback'
        : 'Connected';
    final duplicate =
        data.outputs.where((other) => other.name == output.name).length > 1;
    final label = duplicate
        ? '${output.name} · ${data.outputs.indexOf(output) + 1}'
        : output.name;
    if (!selectable) {
      return ListTile(
        leading: Icon(
          output.kind == 'bluetooth'
              ? Icons.bluetooth_connected
              : Icons.volume_up_outlined,
        ),
        title: Text(label),
        subtitle: Text(subtitle),
      );
    }
    return CheckboxListTile(
      key: ValueKey('speaker-${output.id}'),
      title: Text(label),
      subtitle: Text(subtitle),
      value: selected,
      onChanged: busy || (!selected && chosen.length >= 4)
          ? null
          : (value) {
              setState(() {
                edited = true;
                error = null;
                if (value == true) {
                  chosen.add(output.id);
                } else {
                  chosen.remove(output.id);
                }
              });
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final data = snapshot ?? const OutputSnapshot();
    final grouped = data.selected.isNotEmpty;
    final canEdit = !busy && !app.busy && !app.playing;
    final different = !setEquals(chosen, data.selected);
    final ready =
        data.direct && chosen.length >= 2 && (different || !data.groupActive);
    final active = data.outputs
        .where((o) => o.active && o.kind == 'bluetooth')
        .length;
    final status = data.groupActive
        ? '${data.selected.length} speakers routed'
        : grouped
        ? '${data.selected.length} speakers selected'
        : active > 1
        ? '$active Bluetooth outputs active'
        : 'One song, multiple speakers';
    return PageBody(
      children: [
        Panel(
          color: context.colors.surfaceContainerHighest,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.speaker_group_rounded,
                size: 34,
                color: context.colors.primary,
              ),
              const SizedBox(height: 12),
              Text(status, style: context.type.titleLarge),
              const SizedBox(height: 8),
              Text(
                grouped
                    ? 'If a speaker disconnects, reconnect it and recheck the group or switch back to system audio.'
                    : android
                    ? 'Connect both speakers in Bluetooth settings. If your phone supports Dual Audio or Audio Sharing, select both in Media output and play a song.'
                    : 'Connect speakers in Bluetooth settings. Use the audio picker for supported groups. iPhone cannot send audio to two arbitrary Bluetooth speakers.',
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (android)
                    FilledButton.icon(
                      onPressed: busy ? null : () => _open(pairing: true),
                      icon: const Icon(Icons.bluetooth_searching),
                      label: const Text('Pair speakers'),
                    ),
                  if (data.systemPicker || !android)
                    OutlinedButton.icon(
                      onPressed: busy || grouped ? null : () => _open(),
                      icon: const Icon(Icons.speaker_outlined),
                      label: Text(
                        android ? 'Media output' : 'Choose audio output',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (busy || (snapshot == null && error == null))
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: context.colors.error),
              ),
            ),
          ),
        Section(
          android ? 'Connected speakers' : 'Current output',
          trailing: IconButton(
            onPressed: busy ? null : () => _refresh(manual: true),
            tooltip: 'Refresh speakers',
            icon: const Icon(Icons.refresh),
          ),
        ),
        if (data.outputs.isNotEmpty)
          Panel(
            padding: 0,
            child: Column(
              children: [
                for (final output in data.outputs) _output(output, data),
              ],
            ),
          )
        else if (snapshot != null)
          Text(
            android
                ? 'No Bluetooth media speakers detected.'
                : 'No active audio route reported.',
          ),
        if (data.message case final String message when message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(message),
          ),
        if (android && (data.candidates.length >= 2 || grouped)) ...[
          const SizedBox(height: 16),
          Text('Direct group • experimental', style: context.type.titleMedium),
          const SizedBox(height: 6),
          const Text(
            'Select two to four speakers. SyncWave checks that Android can route a separate stream to each one. Only use this when system audio sharing is off.',
          ),
          if (app.playing)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Pause playback before changing the group.'),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (data.candidates.length >= 2)
                FilledButton(
                  onPressed: canEdit && ready
                      ? () => _configure({...chosen})
                      : null,
                  child: Text(
                    grouped
                        ? different
                              ? 'Update group'
                              : 'Recheck group'
                        : 'Use selected speakers',
                  ),
                ),
              if (grouped)
                OutlinedButton(
                  onPressed: canEdit ? () => _configure({}) : null,
                  child: const Text('Use system audio'),
                ),
            ],
          ),
        ],
        if (!grouped && android && data.candidates.length < 2)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Some phones expose only one Bluetooth output, even with two devices paired. Check your phone’s media controls.',
            ),
          ),
        const SizedBox(height: 18),
        Panel(
          padding: 0,
          child: LinkTile(
            Icons.library_music_outlined,
            'Choose a song',
            '/library',
            detail: 'Play your own recording',
          ),
        ),
        const Section('If your phone only plays on one speaker'),
        const Text(
          'Pair each speaker to a different phone. Connect the phones to the same Wi-Fi or hotspot, create a party on one and join from the others.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (app.inSession)
              OutlinedButton(
                onPressed: () => context.go('/devices'),
                child: const Text('Manage party'),
              )
            else ...[
              OutlinedButton(
                onPressed: () => context.push('/create'),
                child: const Text('Create Party'),
              ),
              OutlinedButton(
                onPressed: () => context.push('/join'),
                child: const Text('Join Party'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
