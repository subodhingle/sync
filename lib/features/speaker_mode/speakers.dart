import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';
import '../../widgets/sliders.dart';

const channels = {
  'full': 'Full stereo',
  'left': 'Front left',
  'right': 'Front right',
  'center': 'Center',
  'rearLeft': 'Rear left',
  'rearRight': 'Rear right',
  'sub': 'Subwoofer',
};
const _modes = {
  'party': 'Party',
  'stereo': 'Stereo',
  'rooms': 'Multi-room',
  'surround': 'Surround',
  'custom': 'Custom',
};
const _channelShort = {
  'full': 'L+R',
  'left': 'L',
  'right': 'R',
  'center': 'C',
  'rearLeft': 'RL',
  'rearRight': 'RR',
  'sub': 'LFE',
};

class ChannelSelector extends StatelessWidget {
  const ChannelSelector(this.app, this.peer, {super.key});
  final AppState app;
  final Peer peer;
  @override
  Widget build(BuildContext context) => DropdownButton<String>(
    isExpanded: true,
    hint: const Text('Assign channel'),
    value: channels.containsKey(peer.channel) ? peer.channel : null,
    items: [
      for (final e in channels.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: app.isHost ? (v) => app.assign(peer.id, channel: v) : null,
  );
}

class Speakers extends StatelessWidget {
  const Speakers(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    if (!app.inSession)
      return const PageBody(
        children: [
          BlankSlate(
            Icons.speaker_group_outlined,
            'No party yet',
            'Create a party to place speakers and assign channels.',
          ),
          LinkTile(Icons.add_circle_outline_rounded, 'Create Party', '/create'),
        ],
      );
    final rooms = <String, List<Peer>>{};
    for (final speaker in app.peers) {
      (rooms[speaker.room.trim().isEmpty ? 'Unassigned' : speaker.room] ??= [])
          .add(speaker);
    }
    final mode = app.speakerMode;
    return PageBody(
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final e in _modes.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: mode == e.key,
                onSelected: app.isHost
                    ? (_) => app.setSpeakerMode(e.key)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(switch (mode) {
          'party' => 'Every phone plays the full mix.',
          'stereo' => 'Assign a left or right channel to each phone.',
          'rooms' => 'Name each room to control its volume independently.',
          'surround' when (app.current?.channels ?? 0) >= 6 =>
            'Using the recording’s multichannel layout.',
          'surround' => 'Simulated surround. Discrete surround needs a source with six or more decoded channels.',
          _ => 'Choose a channel for each speaker. Stereo sources use simulated surround.',
        }),
        const SizedBox(height: 18),
        _FloorPlan(app),
        const SizedBox(height: 8),
        Text(
          app.isHost
              ? 'Drag speakers to match the room. Use the list to set audio channels.'
              : 'The host arranges the speakers.',
          style: context.type.bodySmall,
        ),
        if (mode == 'rooms') ...[
          const Section('Room volumes'),
          for (final room in rooms.entries)
            CommitSlider(
              label: room.key,
              value:
                  room.value.map((p) => p.gain).reduce((a, b) => a + b) /
                  room.value.length,
              onCommit: !app.isHost
                  ? null
                  : (v) async {
                      for (final p in room.value) {
                        await app.assign(p.id, gain: v);
                      }
                    },
            ),
        ],
        const Section('Assignments'),
        for (final (index, p) in app.peers.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(radius: 16, child: Text('${index + 1}')),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(p.name, style: context.type.titleMedium),
                      ),
                    ],
                  ),
                  ChannelSelector(app, p),
                  if (mode == 'rooms')
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.room.isEmpty ? 'Name the room' : p.room),
                      trailing: app.isHost
                          ? const Icon(Icons.edit_outlined)
                          : null,
                      onTap: !app.isHost
                          ? null
                          : () async {
                              final name = await askName(
                                context,
                                'Room name',
                                initial: p.room,
                              );
                              if (name != null)
                                await app.assign(p.id, room: name);
                            },
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _FloorPlan extends StatefulWidget {
  const _FloorPlan(this.app);
  final AppState app;
  @override
  State<_FloorPlan> createState() => _FloorPlanState();
}

class _FloorPlanState extends State<_FloorPlan> {
  String? dragging;
  Offset location = Offset.zero;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = math.max(230.0, math.min(360.0, width * .95));
      final peers = widget.app.peers;
      const diameter = 46.0;
      final dx = width - diameter;
      final dy = height - diameter;
      return Container(
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: context.colors.surfaceContainerLow,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RoomGrid(context.colors.outlineVariant),
              ),
            ),
            Center(
              child: Icon(
                Icons.person_pin_circle_outlined,
                color: context.colors.secondary,
                size: 36,
              ),
            ),
            for (final (index, p) in peers.indexed)
              Builder(
                builder: (context) {
                  // Local positions are normalized so the plan fits other screen sizes.
                  final theta =
                      2 * math.pi * index / peers.length - math.pi / 2;
                  final position = dragging == p.id
                      ? location
                      : p.x == .5 && p.y == .5
                      ? Offset(
                          .5 + .425 * math.cos(theta),
                          .5 + .425 * math.sin(theta),
                        )
                      : Offset(p.x, p.y);
                  return Positioned(
                    key: ValueKey(p.id),
                    left: position.dx.clamp(0.0, 1.0).toDouble() * dx,
                    top: position.dy.clamp(0.0, 1.0).toDouble() * dy,
                    child: Semantics(
                      label:
                          'Speaker ${index + 1}, ${p.name}, ${channels[p.channel]}',
                      child: GestureDetector(
                        onPanStart: !widget.app.isHost
                            ? null
                            : (_) => setState(() {
                                dragging = p.id;
                                location = position;
                              }),
                        onPanUpdate: !widget.app.isHost
                            ? null
                            : (d) => setState(() {
                                location = Offset(
                                  (location.dx + d.delta.dx / dx)
                                      .clamp(0, 1)
                                      .toDouble(),
                                  (location.dy + d.delta.dy / dy)
                                      .clamp(0, 1)
                                      .toDouble(),
                                );
                              }),
                        onPanEnd: !widget.app.isHost
                            ? null
                            : (_) {
                                widget.app.assign(
                                  p.id,
                                  x: location.dx,
                                  y: location.dy,
                                );
                                setState(() => dragging = null);
                              },
                        onPanCancel: () => setState(() => dragging = null),
                        child: AnimatedScale(
                          scale: dragging == p.id ? 1.12 : 1,
                          duration: const Duration(milliseconds: 150),
                          child: Container(
                            width: diameter,
                            height: diameter,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: waveGradient,
                            ),
                            padding: const EdgeInsets.all(6),
                            child: FittedBox(
                              child: Text(
                                '${index + 1}\n${_channelShort[p.channel] ?? '—'}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class _RoomGrid extends CustomPainter {
  const _RoomGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    for (double x = 16; x < size.width; x += 24) {
      for (double y = 16; y < size.height; y += 24) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
    for (final fraction in const [.16, .32, .48]) {
      canvas.drawCircle(
        size.center(Offset.zero),
        size.shortestSide * fraction,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RoomGrid oldDelegate) => oldDelegate.color != color;
}
