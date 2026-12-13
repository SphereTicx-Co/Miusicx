// Latin base letters for the A–Z index, including compatibility forms.
final _fold = <int, int>{
  for (final c in 'ªàáâãäåāăąǎǟǡǻȁȃȧᵃḁạảấầẩẫậắằẳẵặₐａæǽǣ'.runes) c: 97,
  for (final c in 'ᵇḃḅḇｂ'.runes) c: 98,
  for (final c in 'çćĉċčᶜḉⅽｃ'.runes) c: 99,
  for (final c in 'ďᵈḋḍḏḑḓⅾｄđð'.runes) c: 100,
  for (final c in 'èéêëēĕėęěȅȇȩᵉḕḗḙḛḝẹẻẽếềểễệₑｅ'.runes) c: 101,
  for (final c in 'ᶠḟｆ'.runes) c: 102,
  for (final c in 'ĝğġģǧǵᵍḡｇ'.runes) c: 103,
  for (final c in 'ĥȟʰḣḥḧḩḫẖₕｈħ'.runes) c: 104,
  for (final c in 'ìíîïĩīĭįǐȉȋᵢḭḯỉịⁱⅰｉı'.runes) c: 105,
  for (final c in 'ĵǰʲⱼｊ'.runes) c: 106,
  for (final c in 'ķǩᵏḱḳḵₖｋ'.runes) c: 107,
  for (final c in 'ĺļľˡḷḹḻḽₗⅼｌł'.runes) c: 108,
  for (final c in 'ᵐḿṁṃₘⅿｍ'.runes) c: 109,
  for (final c in 'ñńņňǹṅṇṉṋⁿₙｎ'.runes) c: 110,
  for (final c in 'ºòóôõöōŏőơǒǫǭȍȏȫȭȯȱᵒṍṏṑṓọỏốồổỗộớờởỡợₒｏøǿœ'.runes) c: 111,
  for (final c in 'ᵖṕṗₚｐ'.runes) c: 112,
  for (final c in 'ｑ'.runes) c: 113,
  for (final c in 'ŕŗřȑȓʳᵣṙṛṝṟｒ'.runes) c: 114,
  for (final c in 'śŝşšſșˢṡṣṥṧṩẛₛｓß'.runes) c: 115,
  for (final c in 'ţťțᵗṫṭṯṱẗₜｔŧþ'.runes) c: 116,
  for (final c in 'ùúûüũūŭůűųưǔǖǘǚǜȕȗᵘᵤṳṵṷṹṻụủứừửữựｕ'.runes) c: 117,
  for (final c in 'ᵛᵥṽṿⅴｖ'.runes) c: 118,
  for (final c in 'ŵʷẁẃẅẇẉẘｗ'.runes) c: 119,
  for (final c in 'ˣẋẍₓⅹｘ'.runes) c: 120,
  for (final c in 'ýÿŷȳʸẏẙỳỵỷỹｙ'.runes) c: 121,
  for (final c in 'źżžᶻẑẓẕｚ'.runes) c: 122,
};
final _marks = RegExp(r'[\p{M}\p{Cf}]', unicode: true);

String alphabetKey(String text) {
  final lower = text.toLowerCase().replaceAll(_marks, '').trim();
  return String.fromCharCodes(lower.runes.map((c) => _fold[c] ?? c));
}

String initialOf(String key) {
  if (key.isEmpty) return '#';
  final first = key.codeUnitAt(0);
  return first >= 97 && first <= 122 ? key[0].toUpperCase() : '#';
}

typedef Section = ({String letter, int start});

List<Section> sectionsOf(Iterable<String> keys) {
  final sections = <Section>[];
  for (final (i, key) in keys.indexed) {
    final letter = initialOf(key);
    if (sections.isEmpty || sections.last.letter != letter) {
      sections.add((letter: letter, start: i));
    }
  }
  return sections;
}

List<T> alphabetical<T>(List<T> items, String Function(T) title) {
  final entries = [
    for (final (i, item) in items.indexed)
      (index: i, key: alphabetKey(title(item))),
  ];
  // Keep all non-Latin initials together even when they sort after Z.
  final sorted = [
    for (final e in entries)
      (index: e.index, key: initialOf(e.key) + e.key),
  ]..sort((a, b) {
    final result = a.key.compareTo(b.key);
    return result == 0 ? a.index.compareTo(b.index) : result;
  });
  return [for (final e in sorted) items[e.index]];
}
