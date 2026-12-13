class Pokemon {
  final String ja;
  final String en;
  final String odds;
  final String lvMin;
  final String lvMax;
  final String evo;
  final String type;

  Pokemon({
    required this.ja,
    required this.en,
    this.odds = '',
    this.lvMin = '',
    this.lvMax = '',
    this.evo = '',
    this.type = '',
  });

  String get levelText {
    if (lvMin.isNotEmpty && lvMax.isNotEmpty && lvMin != lvMax) {
      return '$lvMin-$lvMax';
    }
    return lvMin;
  }
}

class Method {
  final String name;
  final List<Pokemon> pokemon;

  Method({required this.name, List<Pokemon>? pokemon})
      : pokemon = pokemon ?? [];
}

class Place {
  final String name;
  final String nameJa;
  final String phase;
  final List<Method> methods;

  Place({
    required this.name,
    required this.nameJa,
    required this.phase,
    List<Method>? methods,
  }) : methods = methods ?? [];
}

const Map<String, String> phaseLabel = {
  'pre': 'ストーリー',
  'post': 'クリア後',
  'johto': 'ジョウト',
};

const Map<String, String> methodJa = {
  'Grass': '草むら',
  'Dark grass': '濃い草むら',
  'Surfing': 'なみのり',
  'Fishing': 'つり',
  'Hidden Grotto': '隠し穴',
  'Hidden Grotto 1': '隠し穴 1',
  'Hidden Grotto 2': '隠し穴 2',
  'Rustling grass, dust clouds, shadows': 'ざわめく草むら等',
  'Surfing, rippling water': 'なみのり（波）',
  'Fishing, rippling water': 'つり（波）',
};

String methodLabel(String name) => methodJa[name] ?? (name.isEmpty ? 'その他' : name);
