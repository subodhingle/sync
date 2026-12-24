import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'config/theme.dart';
import 'features/devices/devices.dart';
import 'features/devices/outputs.dart';
import 'features/diagnostics/diagnostics.dart';
import 'features/home/home.dart';
import 'features/player/player.dart';
import 'features/playlists/playlists.dart';
import 'features/session/session.dart';
import 'features/settings/settings.dart';
import 'features/speaker_mode/speakers.dart';
import 'providers/app.dart';
import 'widgets/parts.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'SyncWave',
    ], await rootBundle.loadString('LICENSE'));
    yield LicenseEntryWithLineBreaks(const [
      'Google Oboe',
      'ZXing core',
    ], await rootBundle.loadString('licenses/Apache-2.0.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Android NDK libc++',
    ], await rootBundle.loadString('licenses/LLVM.txt'));
  });
  runApp(const ProviderScope(child: SyncWave()));
}

const _tabs = ['/home', '/library', '/devices', '/settings'];
typedef _Page = (String, String, Widget Function(AppState));
final _pages = <_Page>[
  ('/home', 'SyncWave', Dashboard.new),
  ('/library', 'Music library', MusicLibrary.new),
  ('/devices', 'Devices', Devices.new),
  ('/outputs', 'Bluetooth speakers', BluetoothSpeakers.new),
  ('/settings', 'Settings', Settings.new),
  ('/permissions', 'Permissions', Permissions.new),
  ('/create', 'Create Party', CreateParty.new),
  ('/join', 'Join Party', JoinParty.new),
  ('/scan', 'Scan party code', (_) => const QrScanner()),
  ('/nearby', 'Nearby parties', Nearby.new),
  ('/player', 'Now playing', Player.new),
  ('/playlists', 'Queue & playlists', Playlists.new),
  ('/speakers', 'Speaker arrangement', Speakers.new),
  ('/calibrate', 'Audio calibration', Calibration.new),
  ('/eq', 'Equalizer', Equalizer.new),
  ('/sync', 'Synchronization', SyncDashboard.new),
  ('/diagnostics', 'Developer diagnostics', Diagnostics.new),
];

class SyncWave extends ConsumerStatefulWidget {
  const SyncWave({super.key});
  @override
  ConsumerState<SyncWave> createState() => _SyncWaveState();
}

class _SyncWaveState extends ConsumerState<SyncWave>
    with WidgetsBindingObserver {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final app = ref.read(appProvider);
    _router = GoRouter(
      initialLocation: !app.loaded
          ? '/'
          : app.onboarded
          ? '/home'
          : '/welcome',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Consumer(
            builder: (context, ref, child) => Splash(ref.watch(appProvider)),
          ),
        ),
        GoRoute(path: '/welcome', builder: (context, state) => const Welcome()),
        for (final page in _pages)
          GoRoute(
            path: page.$1,
            pageBuilder: (context, state) {
              final child = _Frame(page);
              return _tabs.contains(page.$1)
                  ? NoTransitionPage(key: state.pageKey, child: child)
                  : MaterialPage(key: state.pageKey, child: child);
            },
          ),
      ],
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final app = ref.read(appProvider);
      if (app.loaded && !app.busy) app.refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<(bool, bool, bool)>(
      appProvider.select((a) => (a.loaded, a.onboarded, a.inSession)),
      (old, next) {
        if (!next.$1) return;
        if (old?.$1 != true || old?.$2 != next.$2) {
          _router.go(next.$2 ? '/home' : '/welcome');
        } else if (old?.$3 != true && next.$3) {
          _router.go('/devices');
        }
      },
    );
    return MaterialApp.router(
      title: 'SyncWave',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      theme: waveTheme(Brightness.light),
      darkTheme: waveTheme(Brightness.dark),
      themeMode: ref.watch(appProvider.select((a) => a.theme)),
    );
  }
}

class _Frame extends ConsumerWidget {
  const _Frame(this.page);
  final _Page page;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appProvider);
    final tab = _tabs.indexOf(page.$1);
    final canBack = context.canPop() && tab < 0;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: canBack,
        title: tab == 0
            ? Row(
                children: [
                  const WaveMark(size: 34),
                  const SizedBox(width: 10),
                  Flexible(child: Text(page.$2)),
                ],
              )
            : Text(page.$2),
        actions: [
          if (tab == 2 || page.$1 == '/player')
            IconButton(
              icon: const Icon(Icons.speaker_group_outlined),
              tooltip: 'Bluetooth speakers',
              onPressed: () => context.push('/outputs'),
            ),
          if (tab == 0)
            IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Settings',
              onPressed: () => context.go('/settings'),
            ),
          if (tab == 2)
            IconButton(
              icon: const Icon(Icons.insights_rounded),
              tooltip: 'Synchronization',
              onPressed: () => context.push('/sync'),
            ),
          if (tab == 1)
            IconButton(
              icon: const Icon(Icons.queue_music_rounded),
              tooltip: 'Queue',
              onPressed: () => context.push('/playlists'),
            ),
          if (page.$1 == '/player')
            IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Audio calibration',
              onPressed: () => context.push('/calibrate'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (app.busy) const LinearProgressIndicator(minHeight: 2),
          if (app.error.isNotEmpty)
            Material(
              color: context.colors.errorContainer,
              child: ListTile(
                title: Text(
                  app.error,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.onErrorContainer),
                ),
                trailing: IconButton(
                  onPressed: app.clearError,
                  icon: const Icon(Icons.close),
                  tooltip: 'Dismiss',
                ),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('SyncWave'),
                    content: SingleChildScrollView(child: Text(app.error)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: page.$3(app)),
        ],
      ),
      bottomNavigationBar: tab < 0
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (MediaQuery.viewInsetsOf(context).bottom == 0)
                  MiniPlayer(app),
                NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (i) => context.go(_tabs[i]),
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.library_music_outlined),
                      selectedIcon: Icon(Icons.library_music_rounded),
                      label: 'Library',
                    ),
                    NavigationDestination(
                      icon: Badge.count(
                        count: app.pending.length,
                        isLabelVisible: app.pending.isNotEmpty,
                        child: const Icon(Icons.speaker_group_outlined),
                      ),
                      label: 'Devices',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: 'Settings',
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
