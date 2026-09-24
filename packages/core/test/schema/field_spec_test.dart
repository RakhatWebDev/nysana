import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final spec = ObjectSpec(
    required: {
      'n': IntSpec(min: 0, max: 9),
      'kind': EnumSpec(['a', 'b']),
      'items': ListSpec(NullableSpec(IntSpec(min: 0, max: 1)), maxItems: 3),
    },
    optional: {'id': uuidSpec},
  );

  test('accepts a valid object', () {
    expect(
      spec.validate({
        'n': 3,
        'kind': 'a',
        'items': [0, null, 1],
      }),
      isEmpty,
    );
  });

  test('rejects extra fields, missing fields and wrong types', () {
    expect(
      spec.validate(<String, Object?>{
        'n': 3,
        'kind': 'a',
        'items': <Object?>[],
        'x': 1,
      }),
      contains('\$.x: unexpected field'),
    );
    expect(
      spec.validate(<String, Object?>{'kind': 'a', 'items': <Object?>[]}),
      contains('\$.n: required'),
    );
    expect(
      spec.validate({
        'n': 10,
        'kind': 'c',
        'items': [2, 0, 0, 0],
      }),
      [
        '\$.n: must be <= 9',
        '\$.kind: must be one of [a, b]',
        '\$.items: at most 3 items',
        '\$.items[0]: must be <= 1',
      ],
    );
    expect(
      spec.validate(<String, Object?>{
        'n': 'x',
        'kind': 'a',
        'items': <Object?>[],
      }),
      contains('\$.n: must be an integer'),
    );
    expect(
      spec.validate(<String, Object?>{
        'n': 1,
        'kind': 'a',
        'items': <Object?>[],
        'id': 'nope',
      }),
      contains('\$.id: does not match pattern'),
    );
  });

  test('rejects non-integral numbers as integers', () {
    expect(IntSpec(min: 0, max: 9).validate(1.5), ['\$: must be an integer']);
  });

  test('union dispatches on discriminator', () {
    final u = UnionSpec('subject', {
      'end': ObjectSpec(required: {'end': IntSpec(min: 1, max: 50)}),
      'round': ObjectSpec(required: {'round': IntSpec(min: 1, max: 20)}),
    });
    expect(u.validate({'subject': 'end', 'end': 2}), isEmpty);
    expect(
      u.validate({'subject': 'round', 'end': 2}),
      containsAll(['\$.round: required', '\$.end: unexpected field']),
    );
    expect(u.validate({'subject': 'zzz'}), [
      '\$.subject: must be one of [end, round]',
    ]);
  });

  test('generates JSON Schema with additionalProperties false', () {
    final schema = spec.toJsonSchema();
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], false);
    expect(schema['required'], ['items', 'kind', 'n']);
    expect((schema['properties'] as Map)['n'], {
      'type': 'integer',
      'minimum': 0,
      'maximum': 9,
    });
    final u = UnionSpec('subject', {
      'end': ObjectSpec(required: {'end': IntSpec(min: 1, max: 50)}),
    }).toJsonSchema();
    final variant = (u['oneOf'] as List).single as Map;
    expect((variant['properties'] as Map)['subject'], {'const': 'end'});
    expect(variant['required'], ['end', 'subject']);
  });
}
