import '../schema/field_spec.dart';

const ObjectSpec protestWindowSpec = ObjectSpec(
  required: {
    'duration_s': IntSpec(min: 0, max: 86400),
    'anchor': EnumSpec([
      'unit_submitted',
      'match_completed',
      'stage_completed',
    ]),
  },
);

/// Окно протеста этапа (§2.5): длительность и момент отсчёта.
final class ProtestWindow {
  final int durationS;
  final String anchor;
  const ProtestWindow({required this.durationS, required this.anchor});

  factory ProtestWindow.fromJson(Map<String, Object?> j) => ProtestWindow(
    durationS: j['duration_s'] as int,
    anchor: j['anchor'] as String,
  );
}
