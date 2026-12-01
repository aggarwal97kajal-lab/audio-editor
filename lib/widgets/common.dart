import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/ff.dart';
import '../core/theme.dart';

class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 12, color: C.muted, fontWeight: FontWeight.w600, letterSpacing: 1)),
      );
}

class Box extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color, this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: color ?? C.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: C.surface2),
            ),
            child: child,
          ),
        ),
      );
}

class Btn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  const Btn(this.text, {super.key, this.onTap, this.primary = true, this.icon});
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = !enabled ? C.muted : (primary ? Colors.white : C.text);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 54,
      decoration: BoxDecoration(
        gradient: enabled && primary ? C.accentGrad : null,
        color: enabled && primary ? null : (primary ? C.border : C.surface2),
        borderRadius: BorderRadius.circular(16),
        border: primary ? null : Border.all(color: C.border),
        boxShadow: enabled && primary
            ? [BoxShadow(color: C.accent.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8))]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 6)],
              Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

class ChoiceRow<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  const ChoiceRow(
      {super.key, required this.values, required this.selected, required this.label, required this.onChanged});
  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: values.map((v) {
          final on = v == selected;
          return GestureDetector(
            onTap: () => onChanged(v),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: on ? C.accent : C.surface2,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: on ? C.accent : C.border),
              ),
              child: Text(label(v),
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : C.text)),
            ),
          );
        }).toList(),
      );
}

class SwitchRow extends StatelessWidget {
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SwitchRow(this.text, this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        Switch(value: value, onChanged: onChanged),
      ]);
}

class SliderRow extends StatelessWidget {
  final String text;
  final String valueText;
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  const SliderRow(
      {super.key,
      required this.text,
      required this.valueText,
      required this.value,
      required this.min,
      required this.max,
      this.divisions,
      required this.onChanged});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: C.muted))),
          Text(valueText, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ]),
        Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
      ]);
}

Future<List<String>> pickAudio({bool multi = false}) async {
  final r = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: multi);
  if (r == null) return [];
  return r.files.where((f) => f.path != null).map((f) => f.path!).toList();
}

/// Shows a progress dialog while an ffmpeg job runs.
Future<FFResult> runJob(BuildContext context, String title,
    Future<FFResult> Function(void Function(double) onProgress) job) async {
  final progress = ValueNotifier<double>(0);
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: C.surface,
        title: Text(title, style: const TextStyle(fontSize: 18)),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v > 0 ? v : null, color: C.accent, backgroundColor: C.border),
            const SizedBox(height: 12),
            Text(v > 0 ? '${(v * 100).round()}%' : 'Working…', style: const TextStyle(color: C.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => FF.cancel(), child: const Text('Cancel', style: TextStyle(color: C.muted))),
        ],
      ),
    ),
  );
  FFResult r;
  try {
    r = await job((v) => progress.value = v);
  } catch (e) {
    r = FFResult(false, e.toString());
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  return r;
}

void showError(BuildContext context, String msg, [String log = '']) {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: C.surface,
      title: const Text('Something went wrong'),
      content: SingleChildScrollView(
        child: Text(
          log.isEmpty ? msg : '$msg\n\n${log.length > 1500 ? log.substring(log.length - 1500) : log}',
          style: const TextStyle(fontSize: 12, color: C.muted),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
}

void showSaved(BuildContext context, List<String> paths) {
  if (paths.isEmpty) return;
  final where = File(paths.first).parent.path.replaceFirst('/storage/emulated/0/', '');
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    duration: const Duration(seconds: 6),
    content: Text(paths.length == 1
        ? 'Saved ${fileName(paths.first)}\nin $where'
        : 'Saved ${paths.length} files in $where'),
    action: SnackBarAction(
      label: 'Share',
      textColor: C.accent,
      onPressed: () => Share.shareXFiles(paths.map((p) => XFile(p)).toList()),
    ),
  ));
}

Future<void> shareFiles(List<String> paths) => Share.shareXFiles(paths.map((p) => XFile(p)).toList());

/// Bottom sheet: file name, format, quality. Returns null if cancelled.
Future<ExportOpts?> showSaveSheet(BuildContext context, String defaultName, {String title = 'Save audio'}) {
  final ctrl = TextEditingController(text: defaultName);
  String format = 'mp3';
  String quality = '320';
  return showModalBottomSheet<ExportOpts>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final lossless = format == 'wav' || format == 'flac';
      return Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, 24 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(
              child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(color: C.border, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          const Label('File name'),
          TextField(
            controller: ctrl,
            decoration: InputDecoration(
              filled: true,
              fillColor: C.bg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.border)),
              enabledBorder:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.border)),
            ),
          ),
          const Label('Format'),
          ChoiceRow<String>(
            values: const ['mp3', 'wav', 'm4a', 'aac', 'flac', 'ogg'],
            selected: format,
            label: (v) => v.toUpperCase(),
            onChanged: (v) => set(() => format = v),
          ),
          if (!lossless) ...[
            const Label('Quality'),
            ChoiceRow<String>(
              values: const ['128', '192', '320', 'same'],
              selected: quality,
              label: (v) => v == 'same' ? 'Best' : '${v}k',
              onChanged: (v) => set(() => quality = v),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: Btn('Save', onTap: () => Navigator.pop(ctx, ExportOpts(ctrl.text, format, quality))),
          ),
        ]),
      );
    }),
  );
}

/// Simple top bar used by the tool screens.
PreferredSizeWidget topBar(BuildContext context, String title, {List<Widget> actions = const []}) => AppBar(
      title: Text(title),
      actions: [...actions, const SizedBox(width: 8)],
    );
