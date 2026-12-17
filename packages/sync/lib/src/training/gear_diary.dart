part of 'diary.dart';

/// «Мой лук» в дневнике (T26): снаряжение пишется теми же строками
/// дневника, так что работает без сети.
extension GearDiary on TrainingDiary {
  /// Луки; архивные — только с [archived].
  Future<List<BowInfo>> bows({bool archived = false}) async => [
    for (final r in await _store.rows(ownerId, TrainingTable.bows))
      if (archived || r.data['archived'] != true) BowInfo(r),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Наборы стрел; архивные — только с [archived].
  Future<List<ArrowSetInfo>> arrowSets({bool archived = false}) async => [
    for (final r in await _store.rows(ownerId, TrainingTable.arrowSets))
      if (archived || r.data['archived'] != true) ArrowSetInfo(r),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Журнал настройки лука [bowId], новые сверху.
  Future<List<BowChangeInfo>> bowChanges(String bowId) async => [
    for (final r in await _store.rows(ownerId, TrainingTable.bowChanges))
      if (r.data['bow_id'] == bowId) BowChangeInfo(r),
  ]..sort((a, b) => b.changedOn.compareTo(a.changedOn));

  /// Сохраняет лук (новый без [id]). Отвечает id.
  Future<String> saveBow({
    String? id,
    required String name,
    BowType? type,
    double? drawLbs,
    double? drawLengthIn,
    String? note,
    bool archived = false,
  }) async {
    final n = _gearName(name);
    if (drawLbs != null && (drawLbs < 5 || drawLbs > 200)) {
      throw RangeError('drawLbs: 5..200');
    }
    if (drawLengthIn != null && (drawLengthIn < 15 || drawLengthIn > 40)) {
      throw RangeError('drawLengthIn: 15..40');
    }
    final key = id ?? _newId();
    await _channel.save(TrainingTable.bows, {
      'id': key,
      'name': n,
      'bow_type': type?.name,
      'draw_lbs': drawLbs == null ? null : (drawLbs * 10).round() / 10,
      'draw_length_in': drawLengthIn == null
          ? null
          : (drawLengthIn * 10).round() / 10,
      'note': _clip(note, maxGearNoteLength),
      'archived': archived,
    });
    _changed();
    return key;
  }

  /// Сохраняет набор стрел (новый без [id]). Отвечает id.
  Future<String> saveArrowSet({
    String? id,
    required String name,
    required int arrowCount,
    ArrowMaterial? material,
    double? lengthIn,
    String? spine,
    int? pointGrains,
    String? note,
    bool archived = false,
  }) async {
    final n = _gearName(name);
    RangeError.checkValueInInterval(
      arrowCount,
      1,
      maxArrowsInSet,
      'arrowCount',
    );
    if (lengthIn != null && (lengthIn < 15 || lengthIn > 40)) {
      throw RangeError('lengthIn: 15..40');
    }
    if (pointGrains != null) {
      RangeError.checkValueInInterval(pointGrains, 0, 1000, 'pointGrains');
    }
    final key = id ?? _newId();
    await _channel.save(TrainingTable.arrowSets, {
      'id': key,
      'name': n,
      'arrow_count': arrowCount,
      'material': material?.name,
      'length_in': lengthIn == null ? null : (lengthIn * 10).round() / 10,
      'spine': _clip(spine, maxSpineLength),
      'point_grains': pointGrains,
      'note': _clip(note, maxGearNoteLength),
      'archived': archived,
    });
    _changed();
    return key;
  }

  /// Запись журнала настройки лука (новая без [id]). Отвечает id.
  Future<String> saveBowChange({
    String? id,
    required String bowId,
    required DateTime changedOn,
    required BowParam param,
    String? value,
    String? note,
  }) async {
    final bow = await _store.row(ownerId, TrainingTable.bows, bowId);
    if (bow == null || bow.deleted) throw StateError('no bow $bowId');
    final d = changedOn.toLocal();
    final key = id ?? _newId();
    await _channel.save(TrainingTable.bowChanges, {
      'id': key,
      'bow_id': bowId,
      'changed_on':
          '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}',
      'param': param.wire,
      'value': _clip(value, maxBowChangeValueLength),
      'note': _clip(note, maxGearNoteLength),
    });
    _changed();
    return key;
  }

  Future<void> deleteBowChange(String id) async {
    await _channel.delete(TrainingTable.bowChanges, id);
    _changed();
  }

  /// Лук и набор блока [blockId] (`null` — без). Принимает и копия
  /// клубного соревнования: снаряжение участник ставит себе сам.
  Future<void> setBlockGear(
    String blockId, {
    String? bowId,
    String? arrowSetId,
  }) async {
    final b = await _row(TrainingTable.blocks, blockId);
    await _channel.save(TrainingTable.blocks, {
      ...b.data,
      'bow_id': bowId,
      'arrow_set_id': arrowSetId,
    });
    _changed();
  }

  /// Снаряжение по умолчанию для нового блока: у самого свежего блока со
  /// снаряжением, если оно не в архиве и не удалено.
  Future<({String? bowId, String? arrowSetId})> lastGear() async {
    final bows = {for (final b in await this.bows()) b.id};
    final sets = {for (final s in await arrowSets()) s.id};
    for (final s in await sessions()) {
      for (final b in s.view.blocks.reversed) {
        final bow = b.bowId;
        final set = b.arrowSetId;
        if (bow == null && set == null) continue;
        return (
          bowId: bows.contains(bow) ? bow : null,
          arrowSetId: sets.contains(set) ? set : null,
        );
      }
    }
    // Ещё не стрелял со снаряжением: единственный лук / набор — он.
    return (
      bowId: bows.length == 1 ? bows.single : null,
      arrowSetId: sets.length == 1 ? sets.single : null,
    );
  }

  /// Сравнение двух сторон по всем тренировкам ([compareGear]).
  Future<List<GearCompareLine>> compare(GearSide a, GearSide b) async =>
      compareGear([for (final s in await sessions()) s.view], a, b);

  /// Итоги лука или набора по парам «мишень + дистанция».
  Future<List<(ProgressKey, ProgressTally)>> gearSummary(GearSide side) async =>
      gearTotals([for (final s in await sessions()) s.view], side);

  /// «До и после» изменения настройки.
  Future<List<GearCompareLine>> tuningEffect(BowChangeInfo change) async =>
      tuningBeforeAfter([for (final s in await sessions()) s.view], change);
}

String _gearName(String name) {
  final n = name.trim();
  if (n.isEmpty || n.length > maxGearNameLength) {
    throw ArgumentError('name: 1..$maxGearNameLength');
  }
  return n;
}
