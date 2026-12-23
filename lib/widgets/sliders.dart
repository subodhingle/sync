import 'package:material_ui/material_ui.dart';

import '../config/theme.dart';

/// Keeps the slider under the user's finger while network updates arrive.
/// Remote mix and seek commands are issued once, on release.
class CommitSlider extends StatefulWidget {
  const CommitSlider({
    super.key,
    required this.value,
    required this.onCommit,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.format,
    this.icon,
  });
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onCommit;
  final String? label;
  final String Function(double)? format;
  final IconData? icon;

  @override
  State<CommitSlider> createState() => _CommitSliderState();
}

class _CommitSliderState extends State<CommitSlider> {
  double? local;

  @override
  Widget build(BuildContext context) {
    final value = (local ?? widget.value)
        .clamp(widget.min, widget.max)
        .toDouble();
    String describe(double v) =>
        widget.format?.call(v) ?? '${(v * 100).round()}%';
    return Column(
      children: [
        if (widget.label != null)
          Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 20),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(widget.label!, style: context.type.titleSmall),
              ),
              Text(
                describe(value),
                style: TextStyle(
                  color: context.colors.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        Slider(
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          value: value,
          semanticFormatterCallback: describe,
          label: describe(value),
          onChanged: widget.onCommit == null
              ? null
              : (v) => setState(() => local = v),
          onChangeEnd: widget.onCommit == null
              ? null
              : (v) {
                  setState(() => local = null);
                  widget.onCommit?.call(v);
                },
        ),
      ],
    );
  }
}
