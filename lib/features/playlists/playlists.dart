import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../config/theme.dart';
import '../../providers/app.dart';
import '../../widgets/parts.dart';
import '../player/player.dart';

class Playlists extends StatelessWidget {
  const Playlists(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final edit = mayChoose(app) && !app.busy;
    return PageBody(
      children: [
        if (!mayChoose(app))
          const Text(
            'The host manages playback. Your saved playlists stay on this phone.',
          ),
        Section(
          'Queue · ${app.queue.length}',
          trailing: TextButton.icon(
            onPressed: !edit || app.queue.isEmpty
                ? null
                : () async {
                    final name = await askName(
                      context,
                      'Save queue as playlist',
                    );
                    if (name == null || !context.mounted) return;
                    if (app.playlists.containsKey(name) &&
                        !await confirm(
                          context,
                          'Replace playlist?',
                          name,
                          'Replace',
                        ))
                      return;
                    await app.savePlaylist(name);
                  },
            icon: const Icon(Icons.playlist_add_rounded),
            label: const Text('Save'),
          ),
        ),
        if (app.queue.isEmpty)
          BlankSlate(
            Icons.queue_music_rounded,
            'No tracks queued',
            'Use the menu beside a song in your library to add it.',
            action: OutlinedButton(
              onPressed: () => context.go('/library'),
              child: const Text('Open library'),
            ),
          )
        else ...[
          if (edit)
            Text(
              'Press and hold the artwork to reorder the queue.',
              style: context.type.bodySmall,
            ),
          const SizedBox(height: 8),
          ReorderableListView.builder(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: app.queue.length,
            buildDefaultDragHandles: false,
            onReorderItem: app.reorder,
            itemBuilder: (context, i) {
              final track = app.queue[i];
              return ListTile(
                key: ValueKey('${track.hash}:$i'),
                leading: edit
                    ? ReorderableDelayedDragStartListener(
                        index: i,
                        child: Cover(track, size: 40),
                      )
                    : Cover(track, size: 40),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.artist.isEmpty ? 'Track ${i + 1}' : track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: edit
                    ? IconButton(
                        tooltip: 'Remove from queue',
                        onPressed: () => app.dequeue(i),
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
                selected: track.hash == app.current?.hash,
                onTap: edit ? () => app.play(track) : null,
              );
            },
          ),
        ],
        const Section('Saved playlists'),
        if (app.playlists.isEmpty)
          Text(
            'Save the queue to play it again later.',
            style: context.type.bodySmall,
          ),
        for (final entry in app.playlists.entries)
          ListTile(
            leading: const Icon(Icons.playlist_play_rounded),
            title: Text(entry.key),
            subtitle: Text('${entry.value.length} tracks'),
            onTap: !edit
                ? null
                : () async {
                    if (app.queue.isEmpty ||
                        await confirm(
                          context,
                          'Replace your queue?',
                          'Load “${entry.key}” into the queue.',
                          'Load',
                        )) {
                      await app.loadPlaylist(entry.key);
                    }
                  },
            trailing: IconButton(
              tooltip: 'Delete playlist',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(
                  context,
                  'Delete playlist?',
                  'Your files will stay in the library.',
                  'Delete',
                ))
                  await app.deletePlaylist(entry.key);
              },
            ),
          ),
      ],
    );
  }
}
