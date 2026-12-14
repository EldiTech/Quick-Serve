/// Lower-cases [text] and strips accents, so "ca phe" finds "Cà Phê" and
/// "cafe" finds "Café".
String foldText(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    out.write(_plain[ch] ?? ch);
  }
  return out.toString();
}

/// True when every word in [query] appears somewhere in [text]; an empty
/// query matches everything.
bool matchesQuery(String text, String query) {
  final words = foldText(query)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = foldText(text);
  return words.every(haystack.contains);
}

const _groups = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậäåā',
  'e': 'èéẻẽẹêềếểễệëē',
  'i': 'ìíỉĩịïī',
  'o': 'òóỏõọôồốổỗộơờớởỡợöø',
  'u': 'ùúủũụưừứửữựüū',
  'y': 'ỳýỷỹỵÿ',
  'd': 'đ',
  'c': 'ç',
  'n': 'ñ',
};

final _plain = {
  for (final MapEntry(:key, :value) in _groups.entries)
    for (final rune in value.runes) String.fromCharCode(rune): key,
};
