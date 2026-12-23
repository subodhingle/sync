import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';
import '../../widgets/sliders.dart';

bool mayChoose(AppState app) => !app.inSession || app.isHost;
bool mayPlay(AppState app) => (!app.inSession || app.canControl) && !app.busy;

class Cover extends StatelessWidget {
  const Cover(this.track, {super.key, this.size = 46});
  final Track track;
  final double size;
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff293e93), Color(0xff19183e), Color(0xff603091)],
        ),
      ),
      child: size > 100
          ? WaveArtwork(height: size * .45)
          : Icon(
              Icons.music_note_rounded,
              size: size * .57,
              color: Colors.white,
            ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(math.min(28, size * .25)),
      child: track.art == null || track.art!.isEmpty
          ? fallback
          : Image.memory(
              track.art!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              errorBuilder: (context, error, stack) => fallback,
            ),
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final track = app.current;
    if (track == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Panel(
        padding: 0,
        color: context.colors.surfaceContainerHighest,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Cover(track, size: 42),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                track.artist.isEmpty ? app.phase : track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: mayPlay(app)
                  ? IconButton.filled(
                      icon: Icon(
                        app.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      onPressed: app.playing ? app.pause : () => app.play(),
                      tooltip: app.playing ? 'Pause' : 'Play',
                    )
                  : const Icon(Icons.expand_less_rounded),
              onTap: () => context.push('/player'),
            ),
            if (app.durationUs > 0)
              LinearProgressIndicator(
                minHeight: 2.5,
                value: (app.positionUs / app.durationUs).clamp(0, 1).toDouble(),
              ),
          ],
        ),
      ),
    );
  }
}

class MusicLibrary extends StatefulWidget {
  const MusicLibrary(this.app, {super.key});
  final AppState app;
  @override
  State<MusicLibrary> createState() => _MusicLibraryState();
}

class _MusicLibraryState extends State<MusicLibrary> {
  String filter = 'All';
  String query = '';
  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final source = filter == 'Recent' ? app.recent : app.library;
    final tracks = source
        .where(
          (track) =>
              (filter != 'Favorites' || track.favorite) &&
              '${track.title} ${track.artist}'.toLowerCase().contains(query),
        )
        .toList();
    final top = [
      FilledButton.icon(
        onPressed: app.busy ? null : app.importMusic,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add local music'),
      ),
      const SizedBox(height: 8),
      const LinkTile(
        Icons.queue_music_rounded,
        'Queue & playlists',
        '/playlists',
      ),
      if (!mayChoose(app))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            app.mode == 'ble'
                ? 'Import the exact file selected by the host. SyncWave checks for a match.'
                : 'The host selects music. Leave the party to play your own library.',
          ),
        ),
      if (app.library.isNotEmpty) ...[
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Find a title or artist',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Wrap(
            spacing: 8,
            children: [
              for (final value in const ['All', 'Favorites', 'Recent'])
                ChoiceChip(
                  selected: filter == value,
                  label: Text(value),
                  onSelected: (_) => setState(() => filter = value),
                ),
            ],
          ),
        ),
      ],
      if (tracks.isEmpty)
        BlankSlate(
          Icons.library_music_outlined,
          app.library.isEmpty ? 'Your library is empty' : 'No matches',
          app.library.isEmpty
              ? 'Choose an audio file you have permission to play and share.'
              : 'Try a different search or select All.',
        ),
    ];
    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
            itemCount: top.length + tracks.length,
            itemBuilder: (context, index) {
              if (index < top.length) return top[index];
              final track = tracks[index - top.length];
              return ListTile(
                contentPadding: const EdgeInsets.only(left: 4),
                selected: track.hash == app.current?.hash,
                leading: Cover(track),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.artist.isEmpty ? 'Local file' : track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: !mayChoose(app) || app.busy
                    ? null
                    : () async {
                        await app.play(track);
                        if (context.mounted && app.current?.hash == track.hash)
                          context.push('/player');
                      },
                trailing: PopupMenuButton<String>(
                  tooltip: 'Track options',
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'favorite',
                      child: Text(
                        track.favorite ? 'Remove favorite' : 'Add to favorites',
                      ),
                    ),
                    if (mayChoose(app))
                      const PopupMenuItem(
                        value: 'enqueue',
                        child: Text('Add to queue'),
                      ),
                  ],
                  onSelected: (value) => value == 'favorite'
                      ? app.favorite(track)
                      : app.enqueue(track),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class Player extends StatelessWidget {
  const Player(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final track = app.current;
    final control = mayPlay(app);
    final choose = mayChoose(app);
    if (track == null) {
      return PageBody(
        children: [
          BlankSlate(
            Icons.album_rounded,
            'Nothing playing',
            'Pick a recording in the library to begin.',
            action: FilledButton(
              onPressed: () => context.go('/library'),
              child: const Text('Open library'),
            ),
          ),
        ],
      );
    }
    final duration = app.durationUs;
    return PageBody(
      maxWidth: 520,
      children: [
        LayoutBuilder(
          builder: (context, box) => Center(
            child: Cover(
              track,
              size: math.min(
                box.maxWidth * .84,
                math.max(140.0, MediaQuery.sizeOf(context).height * .32),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    style: context.type.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (track.artist.isNotEmpty)
                    Text(
                      track.artist,
                      style: TextStyle(color: context.colors.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (app.library.any((e) => e.hash == track.hash))
              IconButton(
                tooltip: track.favorite
                    ? 'Remove favorite'
                    : 'Add to favorites',
                onPressed: () => app.favorite(track),
                icon: Icon(
                  track.favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_outline_rounded,
                ),
                color: context.colors.primary,
              ),
          ],
        ),
        const SizedBox(height: 15),
        WaveArtwork(
          height: 46,
          playing: app.playing,
          progress: duration > 0 ? app.positionUs / duration : 0,
        ),
        CommitSlider(
          value: app.positionUs.toDouble(),
          max: math.max(1, duration).toDouble(),
          onCommit: control && duration > 0 ? (v) => app.seek(v.round()) : null,
          format: (v) => clockText(v.round()),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(clockText(app.positionUs), style: context.type.bodySmall),
            Text(clockText(duration), style: context.type.bodySmall),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              onPressed: choose ? app.toggleShuffle : null,
              isSelected: app.shuffle,
              tooltip: 'Shuffle',
              color: app.shuffle
                  ? context.colors.primary
                  : context.colors.onSurfaceVariant,
              icon: const Icon(Icons.shuffle_rounded),
            ),
            IconButton(
              onPressed: control ? app.previous : null,
              tooltip: 'Previous',
              icon: const Icon(Icons.skip_previous_rounded),
              iconSize: 34,
            ),
            IconButton.filled(
              tooltip: app.playing ? 'Pause' : 'Play',
              onPressed: !control
                  ? null
                  : app.playing
                  ? app.pause
                  : () => app.play(),
              padding: const EdgeInsets.all(14),
              iconSize: 36,
              icon: Icon(
                app.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
            ),
            IconButton(
              onPressed: control ? app.next : null,
              tooltip: 'Next',
              icon: const Icon(Icons.skip_next_rounded),
              iconSize: 34,
            ),
            IconButton(
              onPressed: choose ? app.toggleRepeat : null,
              isSelected: app.repeat,
              tooltip: 'Repeat',
              color: app.repeat
                  ? context.colors.primary
                  : context.colors.onSurfaceVariant,
              icon: const Icon(Icons.repeat_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          app.phase,
          textAlign: TextAlign.center,
          style: context.type.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            IconButton(
              onPressed: control ? () => app.seek(0) : null,
              tooltip: 'Restart',
              icon: const Icon(Icons.replay_rounded),
            ),
            IconButton(
              onPressed: control ? app.stop : null,
              tooltip: 'Stop',
              icon: const Icon(Icons.stop_rounded),
            ),
            IconButton(
              onPressed: () => context.push('/eq'),
              tooltip: 'Equalizer',
              icon: const Icon(Icons.equalizer_rounded),
            ),
            IconButton(
              onPressed: () => context.push('/playlists'),
              tooltip: 'Queue',
              icon: const Icon(Icons.queue_music_rounded),
            ),
            IconButton(
              onPressed: () => context.go('/devices'),
              tooltip: 'Devices',
              icon: const Icon(Icons.speaker_group_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (choose)
          CommitSlider(
            label: 'Master volume',
            icon: Icons.volume_up_outlined,
            value: app.master,
            onCommit: app.setMaster,
          ),
        Center(child: Text(app.route, style: context.type.bodySmall)),
      ],
    );
  }
}

class Equalizer extends StatelessWidget {
  const Equalizer(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      const Text('Shape the sound on this phone.'),
      const SizedBox(height: 20),
      Panel(
        child: Column(
          children: [
            for (final (label, value, save)
                in <(String, double, ValueChanged<double>)>[
                  ('Bass', app.bass, (v) => app.setEq(bass: v)),
                  ('Midrange', app.mid, (v) => app.setEq(mid: v)),
                  ('Treble', app.treble, (v) => app.setEq(treble: v)),
                ])
              CommitSlider(
                label: label,
                value: value,
                min: -12,
                max: 12,
                divisions: 24,
                format: (v) => '${v > 0 ? '+' : ''}${v.round()} dB',
                onCommit: save,
              ),
            OutlinedButton(
              onPressed: () => app.setEq(bass: 0, mid: 0, treble: 0),
              child: const Text('Reset to flat'),
            ),
          ],
        ),
      ),
      const Section('Transitions'),
      Panel(
        child: CommitSlider(
          label: 'Fade in and out',
          value: app.fadeMs.toDouble(),
          max: 5000,
          divisions: 500,
          format: (v) => '${v.round()} ms',
          onCommit: (v) => app.setEq(fadeMs: v.round()),
        ),
      ),
    ],
  );
}
