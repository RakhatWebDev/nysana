import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_providers.dart';

/// The fewest steps the editor keeps (the spec's 3–8).
const _minSteps = 3;

/// The routine for a bow without a sight, the first time: stance; arrow on
/// the string; breathe in, shoulders down; full draw; aim; release; hold.
List<RoutineStep> routineTemplate(NysanaAppLocalizations l10n) => [
  RoutineStep(title: l10n.trainingRoutineTpl1),
  RoutineStep(title: l10n.trainingRoutineTpl2),
  RoutineStep(title: l10n.trainingRoutineTpl3),
  RoutineStep(title: l10n.trainingRoutineTpl4),
  RoutineStep(title: l10n.trainingRoutineTpl5),
  RoutineStep(title: l10n.trainingRoutineTpl6),
  RoutineStep(title: l10n.trainingRoutineTpl7),
];

/// «Мой ритуал» (`/training/routine`, T29): 3–8 steps with a title and,
/// optionally, seconds — moved by dragging, deleted, added; the anchor
/// phrase for the reset between match ends; whether the end timer shows
/// the steps.
class RoutineScreen extends ConsumerWidget {
  const RoutineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final async = ref.watch(trainingRoutineProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trainingRoutine)),
      body: async.isLoading && !async.hasValue
          ? const Center(child: CircularProgressIndicator())
          : _RoutineEditor(
              initial: async.value,
              template: routineTemplate(l10n),
            ),
    );
  }
}

/// A step being edited; [id] keeps its row while steps move.
final class _Step {
  _Step(this.id, RoutineStep s)
    : title = TextEditingController(text: s.title),
      seconds = TextEditingController(text: s.seconds?.toString() ?? '');

  final int id;
  final TextEditingController title;
  final TextEditingController seconds;

  RoutineStep get value => RoutineStep(
    title: title.text.trim(),
    seconds: int.tryParse(seconds.text),
  );

  bool get valid {
    final t = title.text.trim();
    final s = seconds.text.isEmpty ? null : int.tryParse(seconds.text);
    return t.isNotEmpty &&
        t.length <= maxRoutineStepTitleLength &&
        (seconds.text.isEmpty ||
            (s != null && s >= 1 && s <= maxRoutineStepSeconds));
  }

  void dispose() {
    title.dispose();
    seconds.dispose();
  }
}

class _RoutineEditor extends ConsumerStatefulWidget {
  const _RoutineEditor({required this.initial, required this.template});

  final Routine? initial;
  final List<RoutineStep> template;

  @override
  ConsumerState<_RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends ConsumerState<_RoutineEditor> {
  var _next = 0;
  late final List<_Step> _steps = [
    for (final s
        in (widget.initial?.steps.isNotEmpty ?? false)
            ? widget.initial!.steps
            : widget.template)
      _Step(_next++, s),
  ];
  late final _anchor = TextEditingController(
    text: widget.initial?.anchorPhrase ?? '',
  );

  @override
  void dispose() {
    for (final s in _steps) {
      s.dispose();
    }
    _anchor.dispose();
    super.dispose();
  }

  bool get _valid =>
      _steps.length >= _minSteps &&
      _steps.length <= maxRoutineSteps &&
      _steps.every((s) => s.valid);

  Future<void> _save() async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    try {
      await diary.saveRoutine([for (final s in _steps) s.value], _anchor.text);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trainingRoutineSaved)),
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.trainingSaveError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final show = ref.watch(trainingShowRoutineProvider);
    return Column(
      children: [
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            buildDefaultDragHandles: false,
            onReorder: (from, to) => setState(() {
              final s = _steps.removeAt(from);
              _steps.insert(to > from ? to - 1 : to, s);
            }),
            header: Padding(
              padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
              child: Text(
                l10n.trainingRoutineHint,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NysanaButton(
                  key: const ValueKey('routine-add'),
                  label: l10n.trainingRoutineAddStep,
                  icon: Icons.add,
                  variant: NysanaButtonVariant.text,
                  onPressed: _steps.length < maxRoutineSteps
                      ? () => setState(
                          () => _steps.add(
                            _Step(_next++, const RoutineStep(title: '')),
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: NysanaSpacing.md),
                TextField(
                  key: const ValueKey('routine-anchor'),
                  controller: _anchor,
                  maxLength: maxAnchorPhraseLength,
                  decoration: InputDecoration(
                    labelText: l10n.trainingRoutineAnchor,
                    helperText: l10n.trainingRoutineAnchorHint,
                  ),
                ),
                SwitchListTile(
                  key: const ValueKey('routine-show-on-timer'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.trainingRoutineShowOnTimer),
                  value: show,
                  onChanged: (v) =>
                      ref.read(trainingShowRoutineProvider.notifier).set(v),
                ),
              ],
            ),
            children: [
              for (final (i, s) in _steps.indexed)
                Padding(
                  key: ValueKey('routine-step-${s.id}'),
                  padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(NysanaSpacing.sm),
                          child: Icon(Icons.drag_indicator),
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: TextField(
                          key: ValueKey('routine-title-$i'),
                          controller: s.title,
                          maxLength: maxRoutineStepTitleLength,
                          decoration: InputDecoration(
                            labelText: l10n.trainingRoutineStep(i + 1),
                            counterText: '',
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: NysanaSpacing.sm),
                      SizedBox(
                        width: NysanaSpacing.xxxl + NysanaSpacing.md,
                        child: TextField(
                          key: ValueKey('routine-seconds-$i'),
                          controller: s.seconds,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: InputDecoration(
                            labelText: l10n.trainingRoutineSeconds,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('routine-delete-$i'),
                        tooltip: l10n.trainingRoutineDeleteStep,
                        onPressed: _steps.length > _minSteps
                            ? () {
                                final gone = _steps[i];
                                setState(() => _steps.removeAt(i));
                                // Its fields go with this frame.
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => gone.dispose(),
                                );
                              }
                            : null,
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: NysanaButton(
              key: const ValueKey('routine-save'),
              label: l10n.trainingSave,
              expanded: true,
              onPressed: _valid ? _save : null,
            ),
          ),
        ),
      ],
    );
  }
}
