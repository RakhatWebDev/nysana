/// The server's child rule (`nysana_private.is_minor`): a known birth date
/// decides (born after [today] minus 18 years), else the minor flag.
/// [today] is taken as a UTC date, like the server's `current_date`.
bool isMinorOn({
  required DateTime? birthDate,
  required bool isMinorProfile,
  required DateTime today,
}) {
  if (birthDate == null) return isMinorProfile;
  final day = today.toUtc();
  final year = day.year - 18;
  // Postgres clamps 29 February to the 28th in a year without it.
  final lastDay = DateTime.utc(year, day.month + 1, 0).day;
  final cutoff = DateTime.utc(
    year,
    day.month,
    day.day > lastDay ? lastDay : day.day,
  );
  final born = DateTime.utc(birthDate.year, birthDate.month, birthDate.day);
  return born.isAfter(cutoff);
}

/// Whether a person born on [birthDate] is under 18 today: the find flow's
/// device check before `register_self`, which raises
/// `minor_requires_guardian` by the same rule (today as a UTC date,
/// 29 February clamped like Postgres). Only [birthDate]'s year, month and
/// day count. [clock] is for tests.
bool isMinorToday(DateTime birthDate, {DateTime Function()? clock}) =>
    isMinorOn(
      birthDate: birthDate,
      isMinorProfile: false,
      today: (clock ?? DateTime.now)(),
    );
