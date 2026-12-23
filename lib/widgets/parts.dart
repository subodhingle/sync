import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../config/theme.dart';

class WaveMark extends StatelessWidget {
  const WaveMark({super.key, this.size = 38});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: waveGradient,
        borderRadius: BorderRadius.circular(size * .31),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final h in const [.2, .45, .64, .33, .53, .28])
            Container(
              width: size * .059,
              height: h * size,
              margin: EdgeInsets.symmetric(horizontal: size * .026),
              decoration: const ShapeDecoration(
                shape: StadiumBorder(),
                color: Colors.white,
              ),
            ),
        ],
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = 16,
    this.onTap,
    this.color,
  });
  final double padding;
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.colors.surfaceContainerLow,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: EdgeInsets.all(padding), child: child),
    ),
  );
}

class Section extends StatelessWidget {
  const Section(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 24, 0, 12),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: context.type.titleMedium),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 700});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
          children: children,
        ),
      ),
    ),
  );
}

class BlankSlate extends StatelessWidget {
  const BlankSlate(
    this.icon,
    this.title,
    this.description, {
    super.key,
    this.action,
  });
  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Panel(
    padding: 22,
    child: Column(
      children: [
        Icon(icon, size: 38, color: context.colors.primary),
        const SizedBox(height: 14),
        Text(
          title,
          style: context.type.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 5),
        Text(
          description,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
        if (action != null) const SizedBox(height: 16),
        ?action,
      ],
    ),
  );
}

class LinkTile extends StatelessWidget {
  const LinkTile(this.icon, this.title, this.route, {super.key, this.detail});
  final IconData icon;
  final String title;
  final String route;
  final String? detail;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: detail == null ? null : Text(detail!),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => context.push(route),
  );
}

String clockText(int us) {
  final seconds = math.max(0, us ~/ 1000000);
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${seconds >= 3600 ? "${seconds ~/ 3600}:" : ""}${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
}

Future<String?> askName(
  BuildContext context,
  String title, {
  String initial = '',
  String action = 'Save',
}) {
  String value = initial;
  return showDialog<String>(
    context: context,
    builder: (dialog) {
      void submit() {
        if (value.trim().isNotEmpty) Navigator.pop(dialog, value.trim());
      }

      return AlertDialog(
        title: Text(title),
        content: TextFormField(
          autofocus: true,
          initialValue: initial,
          maxLength: 40,
          onChanged: (v) => value = v,
          onFieldSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: submit, child: Text(action)),
        ],
      );
    },
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

// Artwork follows playback state. This is decorative, not an audio level meter.
class WaveArtwork extends StatefulWidget {
  const WaveArtwork({
    super.key,
    this.playing = false,
    this.height = 128,
    this.progress,
  });
  final bool playing;
  final double height;
  final double? progress;

  @override
  State<WaveArtwork> createState() => _WaveArtworkState();
}

class _WaveArtworkState extends State<WaveArtwork>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  void updateMotion() {
    final play = widget.playing && !MediaQuery.disableAnimationsOf(context);
    if (play && !_animation.isAnimating) _animation.repeat();
    if (!play) _animation.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    updateMotion();
  }

  @override
  void didUpdateWidget(WaveArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateMotion();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: double.infinity,
      height: widget.height,
      child: CustomPaint(painter: _WavePainter(_animation, widget.progress)),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.phase, this.progress) : super(repaint: phase);
  final Animation<double> phase;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    const tau = 2 * math.pi;
    final beat = phase.value * tau;
    final paint = Paint()..strokeCap = StrokeCap.round;
    final colors = const LinearGradient(
      colors: [
        Color(0xff4af0ff),
        Color(0xff6693ff),
        Color(0xffa87bff),
        Color(0xffedb8ff),
      ],
    ).createShader(Offset.zero & size);
    final count = math.max(14, (size.width / 5.5).round());
    paint.strokeWidth = size.width / count * 0.56;
    for (int i = 0; i < count; i++) {
      final u = (i + .5) / count;
      final x = size.width * u;
      final envelope = math.pow(math.sin(u * math.pi), .7);
      final level =
          (.56 +
                  .23 * math.sin(beat + u * tau * 3) +
                  .19 * math.sin(u * tau * 11 - beat * 2))
              .abs();
      final y = size.height * (.5 + math.sin(beat - u * tau * 1.5) * .065);
      final half = size.height * (.018 + level * envelope * .405);
      paint.shader = progress == null || u <= progress! ? colors : null;
      paint.color = paint.shader == null
          ? const Color(0x66899aca)
          : Colors.white;
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.phase != phase;
}
