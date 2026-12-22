import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'zones_draft.dart';

/// Score entry pads shared by trainings, matches and club competitions.
/// Lays [count] equal buttons out in rows that fill the width: one row up
/// to 6, two rows up to 12, then rows of 6.
Widget _padGrid(int count, Widget Function(int i) button) => LayoutBuilder(
  builder: (context, c) {
    final perRow = count <= 6 ? count : (count <= 12 ? (count + 1) ~/ 2 : 6);
    const gap = NysanaSpacing.sm;
    final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            width: w,
            height: NysanaSizes.minTouchTarget + NysanaSpacing.md,
            child: button(i),
          ),
      ],
    );
  },
);

/// A tap this soon after a recorded end is the second half of a double tap,
/// not the next end: an end takes longer than that to shoot and to read.
const _doubleTapGap = Duration(milliseconds: 400);

/// When the last end was recorded, on any pad: after a tap the next pad (or
/// the sheet below) can already be under the finger.
DateTime? _lastEndAt;

/// Each widget test has its own clock: an end of the previous one is not a
/// recent tap.
@visibleForTesting
void resetDoubleTapGuard() => _lastEndAt = null;

/// For a button by the pads that changes ends («Отменить подход»): false
/// for the second half of a double tap.
bool claimEndTap() {
  if (_isDoubleTap()) return false;
  _lastEndAt = clock.now();
  return true;
}

bool _isDoubleTap() {
  final last = _lastEndAt;
  if (last == null) return false;
  final gap = clock.now().difference(last);
  return !gap.isNegative && gap < _doubleTapGap;
}

/// «Сколько попал»: one button per possible count, one tap records it.
class HitsPad extends StatelessWidget {
  const HitsPad({
    super.key,
    required this.arrows,
    required this.onPick,
    this.selected,
  });

  final int arrows;
  final int? selected;
  final ValueChanged<int> onPick;

  void _pick(int hits) {
    if (_isDoubleTap()) return;
    _lastEndAt = clock.now();
    onPick(hits);
  }

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      padding: EdgeInsets.zero,
      textStyle: Theme.of(context).textTheme.titleLarge,
    );
    return _padGrid(
      arrows + 1,
      (h) => h == selected
          ? FilledButton(
              key: ValueKey('training-hits-$h'),
              style: style,
              onPressed: () => _pick(h),
              child: Text('$h'),
            )
          : FilledButton.tonal(
              key: ValueKey('training-hits-$h'),
              style: style,
              onPressed: () => _pick(h),
              child: Text('$h'),
            ),
    );
  }
}

/// The zones of the target («М 1 2», «М 1 2 3 4 5»; old blocks 10…1 М):
/// a score per arrow, the end is recorded by itself when every arrow has a
/// score. Shows which arrow is next and the running total.
class ZonesPad extends ConsumerStatefulWidget {
  const ZonesPad({
    super.key,
    required this.arrows,
    required this.zones,
    required this.onDone,
    this.initial,
    this.draftKey,
  });

  final int arrows;

  /// Scores from 0 (miss) up.
  final List<int> zones;
  final List<int>? initial;
  final ValueChanged<List<int>> onDone;

  /// Keeps an unfinished end under this key ([ZonesDrafts]); null — not
  /// kept (correcting an end starts empty).
  final String? draftKey;

  @override
  ConsumerState<ZonesPad> createState() => _ZonesPadState();
}

class _ZonesPadState extends ConsumerState<ZonesPad> {
  // Correcting an end starts empty: the old scores are shown above.
  late final List<int> _scores = switch (widget.draftKey) {
    null => [],
    final key => _drafts.read(key, arrows: widget.arrows, zones: widget.zones),
  };

  ZonesDrafts get _drafts => ref.read(zonesDraftsProvider);

  void _keep() {
    if (widget.draftKey case final key?) _drafts.write(key, _scores);
  }

  void _undo() {
    setState(_scores.removeLast);
    _keep();
  }

  void _tap(int s) {
    if (_scores.length >= widget.arrows) return;
    if (_scores.isEmpty && _isDoubleTap()) return;
    setState(() => _scores.add(s));
    if (_scores.length == widget.arrows) {
      final done = List<int>.of(_scores);
      setState(_scores.clear);
      _lastEndAt = clock.now();
      _keep();
      widget.onDone(done);
    } else {
      _keep();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = FilledButton.styleFrom(
      padding: EdgeInsets.zero,
      textStyle: theme.textTheme.titleLarge,
    );
    Widget key(int s, {String? label}) => FilledButton.tonal(
      key: ValueKey('training-zone-$s'),
      style: style,
      onPressed: () => _tap(s),
      child: Text(label ?? '$s'),
    );
    final old = widget.initial;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (old != null)
          Text(
            l10n.trainingWas(old.join(' ')),
            style: theme.textTheme.bodySmall,
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.trainingArrowOf(
                  (_scores.length + 1).clamp(1, widget.arrows),
                  widget.arrows,
                ),
                key: const ValueKey('training-arrow-of'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              l10n.trainingEndSum(_scores.fold(0, (a, b) => a + b)),
              key: const ValueKey('training-end-sum'),
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  for (var i = 0; i < widget.arrows; i++)
                    i < _scores.length
                        ? (_scores[i] == 0
                              ? l10n.trainingMissShort
                              : '${_scores[i]}')
                        : '·',
                ].join('  '),
                key: const ValueKey('training-zones-entered'),
                style: theme.textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: l10n.trainingUndoArrow,
              onPressed: _scores.isEmpty ? null : _undo,
              icon: const Icon(Icons.backspace_outlined),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.sm),
        // Few zones go М 1 2 …, the way the target is read; the old 0–10
        // scale keeps 10 9 … 1 М, the high zones first.
        _padGrid(widget.zones.length, (i) {
          final few = widget.zones.length <= 6;
          final s = few ? widget.zones[i] : widget.zones.reversed.elementAt(i);
          return s == 0 ? key(0, label: l10n.trainingMissShort) : key(s);
        }),
      ],
    );
  }
}
