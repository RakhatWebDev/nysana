import 'package:nysana_core/nysana_core.dart' as core;

import 'store.dart';

/// Проверка параметров дисциплин (§5.6/§10 доп. подпроекта 3): строки
/// `tournament_discipline` с `params_validated_hash is null and params_errors
/// is null` — `parseDisciplineParams` ядра, при успехе `params_validated_hash
/// = paramsHash(params)` (SHA-256 канонического JSON, `digestOf` ядра — тот
/// же хеш, что `rules.approve` потом сверяет с `payload.rules_hash`), иначе
/// `params_errors` = список ошибок ядра. Запись условная (`WorkerStore.
/// setParamsValidated`/`setParamsErrors`: `where id = … and params = …`) —
/// если параметры успели измениться между чтением и записью, ничего не
/// пишется, строка будет проверена заново в следующей итерации (§10) — сама
/// эта проверка не пересчитывает результаты турнира, только валидирует форму
/// параметров, поэтому не участвует в диффе/каналах §7-§8.
final class ParamsCheck {
  const ParamsCheck(this._store);

  final WorkerStore _store;

  /// Одна непроверенная дисциплина за вызов (§5.2: «раз за итерацию, до живой
  /// свёртки — можно») — `false`, если очередь непроверенных дисциплин пуста.
  Future<bool> checkOne(int epoch) async {
    final row = await _store.nextUnvalidatedDiscipline();
    if (row == null) return false;
    switch (core.parseDisciplineParams(row.params)) {
      case core.ParamsOk<core.DisciplineParams>():
        await _store.setParamsValidated(
          epoch,
          row.id,
          row.params,
          core.paramsHash(row.params),
        );
      case core.ParamsInvalid<core.DisciplineParams>(:final errors):
        await _store.setParamsErrors(epoch, row.id, row.params, [
          for (final e in errors)
            {'path': e.path, 'code': e.code, 'message': e.message},
        ]);
    }
    return true;
  }
}
