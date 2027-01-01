/// Letters without their accents, one for one, so that a place found in the
/// plain text is the same place in the original.
String plain(String text) {
  final lower = text.toLowerCase();
  // A few letters get longer in lower case, which would move all the others.
  final same = lower.length == text.length ? lower : text;
  return String.fromCharCodes(
    same.codeUnits.map((unit) => _plain[unit] ?? unit),
  );
}

final _plain = {
  for (final MapEntry(key: letter, value: accented) in const {
    'a': 'àáâãäåā',
    'c': 'çćč',
    'e': 'èéêëē',
    'i': 'ìíîïī',
    'n': 'ñń',
    'o': 'òóôõöøō',
    's': 'šś',
    'u': 'ùúûüū',
    'y': 'ýÿ',
    'z': 'žźż',
  }.entries)
    for (final unit in accented.codeUnits) unit: letter.codeUnitAt(0),
};
