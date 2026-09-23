import '../schema/field_spec.dart';
import 'payloads.dart';

final class EventTypeSpec {
  final String type;

  /// Версия схемы payload. Любое изменение схемы — новая версия (§8.1).
  final int version;
  final ObjectSpec payload;

  /// false — функция «после v1» (§11); триггер отвечает not_enabled_in_v1.
  final bool enabledInV1;

  /// Только для роли nysana_import и source: legacy_import (§2.2).
  final bool legacyOnly;

  const EventTypeSpec({
    required this.type,
    required this.version,
    required this.payload,
    this.enabledInV1 = true,
    this.legacyOnly = false,
  });
}

const _notInV1 = {'appeal.filed', 'appeal.decided'};
const _legacyOnly = {
  'stage.legacy_certified',
  'match.legacy_result',
  'protest.legacy_decided',
};

final Map<String, EventTypeSpec> eventCatalog = {
  for (final e in payloadSpecs.entries)
    e.key: EventTypeSpec(
      type: e.key,
      version: 1,
      payload: e.value,
      enabledInV1: !_notInV1.contains(e.key),
      legacyOnly: _legacyOnly.contains(e.key),
    ),
};

/// Проверка payload по списку разрешённых полей (§3.9). Пустой список —
/// payload корректен.
List<String> validatePayload(String type, Object? payload) {
  final spec = eventCatalog[type];
  if (spec == null) return [r'$: unknown event type ' + type];
  return spec.payload.validate(payload);
}

/// Схемы для миграции `event_payload_schema(type, version, schema)`.
Map<String, Object?> exportPayloadSchemas() => {
  for (final s in eventCatalog.values)
    s.type: {
      'version': s.version,
      'enabled_in_v1': s.enabledInV1,
      'legacy_only': s.legacyOnly,
      'schema': s.payload.toJsonSchema(),
    },
};
