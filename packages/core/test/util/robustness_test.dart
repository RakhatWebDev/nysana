import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

/// Долг полировки ядра (issue #2), «надёжность входных данных»: поведение
/// на границе JSON и в проверках, одинаковое на VM и в JS.
void main() {
  group('checkedInt', () {
    test('passes safe integers and fails beyond 2^53 in every build', () {
      expect(checkedInt(maxSafeInt), maxSafeInt);
      expect(checkedInt(-maxSafeInt), -maxSafeInt);
      expect(() => checkedInt(maxSafeInt + 1), throwsStateError);
      expect(() => checkedInt(-maxSafeInt - 1), throwsStateError);
    });
  });

  group('canonicalJson', () {
    test('an integer beyond 2^53 is refused, not silently rounded on JS', () {
      expect(() => canonicalJson({'n': maxSafeInt + 1}), throwsStateError);
    });

    test('an integral double is written as an integer (as on JS); a '
        'fractional one is refused', () {
      expect(canonicalJson({'a': 1.0, 'b': 2}), '{"a":1,"b":2}');
      expect(() => canonicalJson({'a': 1.5}), throwsArgumentError);
    });

    test('a string-keyed map of any static type is accepted; non-string '
        'keys are refused', () {
      final loose = <Object?, Object?>{'b': 1, 'a': 2};
      expect(canonicalJson(loose), '{"a":2,"b":1}');
      expect(
        () => canonicalJson(<Object?, Object?>{1: 'x'}),
        throwsArgumentError,
      );
    });

    test('non-BMP strings and keys sort and encode the same everywhere', () {
      expect(canonicalJson({'😀': 'лук 🏹', 'z': 1}), '{"z":1,"😀":"лук 🏹"}');
    });
  });

  group('normalizeJson', () {
    test('integral doubles become ints, deeply; the copy is independent', () {
      final nested = <String, Object?>{
        'a': 1.0,
        'b': <Object?>[
          2.0,
          <String, Object?>{'c': 3.0, 'd': 0.5},
        ],
      };
      final out = normalizeJson(nested)! as Map<String, Object?>;
      expect(out, {
        'a': 1,
        'b': [
          2,
          {'c': 3, 'd': 0.5},
        ],
      });
      expect(out['a'], isA<int>());
      ((nested['b']! as List)[1] as Map)['c'] = 99;
      expect(((out['b']! as List)[1] as Map)['c'], 3);
    });
  });

  group('Event.fromJson', () {
    Map<String, Object?> json() => {
      'event_id': 'e1',
      'type': 'score.entered',
      'stage_id': 's1',
      'unit_id': 'u1',
      'author_person_id': 'p1',
      'source': 'device',
      'effective_at_ms': 1000,
      'payload': {
        'value': {'kind': 'total', 'total': 7.0},
        'list': [1],
      },
    };

    test('a malformed field is a FormatException naming the field', () {
      final bad = json()..['effective_at_ms'] = 'soon';
      expect(
        () => Event.fromJson(bad),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('effective_at_ms'),
          ),
        ),
      );
      final missing = json()..remove('type');
      expect(() => Event.fromJson(missing), throwsFormatException);
    });

    test('the payload is copied deeply and normalized', () {
      final j = json();
      final e = Event.fromJson(j);
      ((j['payload']! as Map)['list'] as List).add(2);
      expect(e.payload['list'], [1]);
      expect((e.payload['value']! as Map)['total'], isA<int>());
    });
  });

  group('FieldSpec', () {
    test('string length counts code points, like JSON Schema', () {
      const one = StringSpec(maxLength: 1);
      expect(one.validate('😀'), isEmpty); // 2 UTF-16 units, 1 code point
      expect(one.validate('ab'), ['\$: too long']);
    });

    test('an object map with string keys of a loose static type is checked; '
        'a non-string key is reported', () {
      const spec = ObjectSpec(required: {'a': IntSpec(min: 0, max: 9)});
      expect(spec.validate(<Object?, Object?>{'a': 1}), isEmpty);
      expect(spec.validate(<Object?, Object?>{1: 1}), [
        '\$: object keys must be strings',
      ]);
      expect(spec.validate(42), ['\$: must be an object']);
    });

    test('NullableSpec(NullableSpec(x)) has the same schema as '
        'NullableSpec(x): null satisfies exactly one branch', () {
      const inner = IntSpec(min: 0, max: 1);
      expect(
        const NullableSpec(NullableSpec(inner)).toJsonSchema(),
        const NullableSpec(inner).toJsonSchema(),
      );
      expect(const NullableSpec(NullableSpec(inner)).validate(null), isEmpty);
    });

    test('a union variant that redeclares its discriminator is a '
        'programming error', () {
      const bad = UnionSpec('kind', {
        'a': ObjectSpec(required: {'kind': StringSpec()}),
      });
      expect(() => bad.validate({'kind': 'a'}), throwsStateError);
    });

    test('pattern, bool and list bounds', () {
      const code = StringSpec(pattern: r'^[a-z]+$');
      expect(code.validate('abc'), isEmpty);
      expect(code.validate('ABC'), ['\$: does not match pattern']);
      expect(code.validate('abc'), isEmpty); // cached pattern, same answer
      expect(const BoolSpec().validate('yes'), ['\$: must be a boolean']);
      const list = ListSpec(IntSpec(min: 0, max: 9), minItems: 1, maxItems: 2);
      expect(list.validate(<Object?>[]), ['\$: at least 1 items']);
      expect(list.validate([1, 2, 3]), ['\$: at most 2 items']);
    });
  });

  group('flags and statuses', () {
    test('sortedFlags drops duplicates and orders by code, then ref', () {
      final out = sortedFlags(const [
        StageFlag('b', '2'),
        StageFlag('a', '9'),
        StageFlag('b', '1'),
        StageFlag('a', '9'),
      ]);
      expect(out.map((f) => '$f'), ['a(9)', 'b(1)', 'b(2)']);
    });

    test('EntryStatus.parse knows every status and refuses others', () {
      for (final s in EntryStatus.values) {
        expect(EntryStatus.parse(s.name), s);
      }
      expect(() => EntryStatus.parse('banned'), throwsArgumentError);
    });

    test('DsqEffect.parse knows both effects and refuses others', () {
      expect(DsqEffect.parse('annul_all'), DsqEffect.annulAll);
      expect(DsqEffect.parse('forfeit_remaining'), DsqEffect.forfeitRemaining);
      expect(() => DsqEffect.parse('annul'), throwsArgumentError);
    });
  });

  group('checkValue and sameValue', () {
    test('range, arrow count, allowed values and input mode', () {
      expect(
        checkValue(const TotalValue(19), arrows: 2, allowed: [0, 9]),
        'total_out_of_range',
      );
      expect(
        checkValue(const TotalValue(18), arrows: 2, allowed: [0, 9]),
        isNull,
      );
      expect(
        checkValue(const ArrowsValue([1, 1, 1]), arrows: 2, allowed: [0, 1]),
        'too_many_arrows',
      );
      expect(
        checkValue(const ArrowsValue([2]), arrows: 2, allowed: [0, 1]),
        'arrow_value_not_allowed',
      );
      expect(
        checkValue(
          const TotalValue(1),
          arrows: 2,
          allowed: [0, 1],
          input: 'per_arrow',
        ),
        'input_mode_mismatch',
      );
      expect(
        checkValue(
          const ArrowsValue([1]),
          arrows: 2,
          allowed: [0, 1],
          input: 'end_total',
        ),
        'input_mode_mismatch',
      );
      expect(
        checkValue(
          const ArrowsValue([1, null]),
          arrows: 2,
          allowed: [0, 1],
          input: 'per_arrow',
        ),
        isNull,
      );
    });

    test('an arrows value and a total value are compared by total', () {
      expect(sameValue(const ArrowsValue([1, 2]), const TotalValue(3)), isTrue);
      expect(
        sameValue(const ArrowsValue([1, 2]), const TotalValue(2)),
        isFalse,
      );
      expect(
        sameValue(const ArrowsValue([1, 2]), const ArrowsValue([2, 1])),
        isFalse,
      );
    });
  });

  test('ParamError.fromSchema splits at the last ": " (keys may hold one)', () {
    final e = ParamError.fromSchema(r'$.a: b: must be an integer');
    expect(e.path, r'$.a: b');
    expect(e.message, 'must be an integer');
    expect(e.code, 'schema');
  });
}
