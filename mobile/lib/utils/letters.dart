const _latin = {
  'क': 'K', 'ख': 'K', 'ग': 'G', 'घ': 'G', 'ङ': 'N', 'च': 'C', 'छ': 'C', 'ज': 'J', 'झ': 'J', //
  'ञ': 'N', 'ट': 'T', 'ठ': 'T', 'ड': 'D', 'ढ': 'D', 'ण': 'N', 'त': 'T', 'थ': 'T', 'द': 'D',
  'ध': 'D', 'न': 'N', 'प': 'P', 'फ': 'F', 'ब': 'B', 'भ': 'B', 'म': 'M', 'य': 'Y', 'र': 'R',
  'ल': 'L', 'व': 'W', 'श': 'S', 'ष': 'S', 'स': 'S', 'ह': 'H', 'अ': 'A', 'आ': 'A', 'इ': 'I',
  'ई': 'I', 'उ': 'U', 'ऊ': 'U', 'ऋ': 'R', 'ए': 'E', 'ऐ': 'A', 'ओ': 'O', 'औ': 'A', 'ा': 'A',
  'ि': 'I', 'ी': 'I', 'ु': 'U', 'ू': 'U', 'ृ': 'R', 'े': 'E', 'ै': 'A', 'ो': 'O', 'ौ': 'A',
};

/// The letters for a product code, made from a Nepali or English name: two for a kind, one for a
/// colour when it is free. Empty when nothing can be suggested.
String suggestLetters(String name, Set<String> used, {required bool isKind}) {
  final all = [
    for (final c in name.toUpperCase().split(''))
      if (RegExp('[A-Z]').hasMatch(c)) c else ?_latin[c],
  ];
  if (all.isEmpty) return '';
  final first = all.first;
  final options = [
    if (!isKind) first,
    for (final next in [...all.skip(1), ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')]) '$first$next',
  ];
  return options.firstWhere((letters) => !used.contains(letters), orElse: () => '');
}
