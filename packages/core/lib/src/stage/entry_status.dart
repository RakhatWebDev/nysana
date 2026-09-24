enum EntryStatus {
  active,
  dns,
  withdrawn,
  dsq;

  static EntryStatus parse(String s) => EntryStatus.values.byName(s);
}
