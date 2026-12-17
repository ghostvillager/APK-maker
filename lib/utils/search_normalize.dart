/// あいまい検索用の正規化（ひらがな・カタカナ・ローマ字対応）
/// Python版の normalize_for_search / is_match を移植

const String _hira =
    'ぁあぃいぅうぇえぉおかがきぎくぐけげこごさざしじすずせぜそぞただちぢっつづてでとどなにぬねのはばぱひびぴふぶぷへべぺほぼぽまみむめもゃやゅゆょよらりるれろゎわゐゑをんゔ';
const String _kata =
    'ァアィイゥウェエォオカガキギクグケゲコゴサザシジスズセゼソゾタダチヂッツヅテデトドナニヌネノハバパヒビピフブプヘベペホボポマミムメモャヤュユョヨラリルレロヮワヰヱヲンヴ';

final Map<String, String> _hiraToKata = {
  for (var i = 0; i < _hira.length; i++) _hira[i]: _kata[i],
};

const List<(String, String)> _romajiMap = [
  ('shi', 'シ'),
  ('chi', 'チ'),
  ('tsu', 'ツ'),
  ('fu', 'フ'),
  ('sha', 'シャ'),
  ('shu', 'シュ'),
  ('sho', 'ショ'),
  ('cha', 'チャ'),
  ('chu', 'チュ'),
  ('cho', 'チョ'),
  ('ja', 'ジャ'),
  ('ju', 'ジュ'),
  ('jo', 'ジョ'),
  ('kya', 'キャ'),
  ('kyu', 'キュ'),
  ('kyo', 'キョ'),
  ('gya', 'ギャ'),
  ('gyu', 'ギュ'),
  ('gyo', 'ギョ'),
  ('nya', 'ニャ'),
  ('nyu', 'ニュ'),
  ('nyo', 'ニョ'),
  ('hya', 'ヒャ'),
  ('hyu', 'ヒュ'),
  ('hyo', 'ヒョ'),
  ('bya', 'ビャ'),
  ('byu', 'ビュ'),
  ('byo', 'ビョ'),
  ('pya', 'ピャ'),
  ('pyu', 'ピュ'),
  ('pyo', 'ピョ'),
  ('mya', 'ミャ'),
  ('myu', 'ミュ'),
  ('myo', 'ミョ'),
  ('rya', 'リャ'),
  ('ryu', 'リュ'),
  ('ryo', 'リョ'),
  ('ka', 'カ'),
  ('ki', 'キ'),
  ('ku', 'ク'),
  ('ke', 'ケ'),
  ('ko', 'コ'),
  ('ga', 'ガ'),
  ('gi', 'ギ'),
  ('gu', 'グ'),
  ('ge', 'ゲ'),
  ('go', 'ゴ'),
  ('sa', 'サ'),
  ('si', 'シ'),
  ('su', 'ス'),
  ('se', 'セ'),
  ('so', 'ソ'),
  ('za', 'ザ'),
  ('zi', 'ジ'),
  ('zu', 'ズ'),
  ('ze', 'ゼ'),
  ('zo', 'ゾ'),
  ('ta', 'タ'),
  ('ti', 'チ'),
  ('tu', 'ツ'),
  ('te', 'テ'),
  ('to', 'ト'),
  ('da', 'ダ'),
  ('di', 'ヂ'),
  ('du', 'ヅ'),
  ('de', 'デ'),
  ('do', 'ド'),
  ('na', 'ナ'),
  ('ni', 'ニ'),
  ('nu', 'ヌ'),
  ('ne', 'ネ'),
  ('no', 'ノ'),
  ('ha', 'ハ'),
  ('hi', 'ヒ'),
  ('hu', 'フ'),
  ('he', 'ヘ'),
  ('ho', 'ホ'),
  ('ba', 'バ'),
  ('bi', 'ビ'),
  ('bu', 'ブ'),
  ('be', 'ベ'),
  ('bo', 'ボ'),
  ('pa', 'パ'),
  ('pi', 'ピ'),
  ('pu', 'プ'),
  ('pe', 'ペ'),
  ('po', 'ポ'),
  ('ma', 'マ'),
  ('mi', 'ミ'),
  ('mu', 'ム'),
  ('me', 'メ'),
  ('mo', 'モ'),
  ('ya', 'ヤ'),
  ('yu', 'ユ'),
  ('yo', 'ヨ'),
  ('ra', 'ラ'),
  ('ri', 'リ'),
  ('ru', 'ル'),
  ('re', 'レ'),
  ('ro', 'ロ'),
  ('wa', 'ワ'),
  ('wo', 'ヲ'),
  ('nn', 'ン'),
  ('n', 'ン'),
  ('a', 'ア'),
  ('i', 'イ'),
  ('u', 'ウ'),
  ('e', 'エ'),
  ('o', 'オ'),
];

String hiraToKata(String s) {
  final buf = StringBuffer();
  for (final c in s.runes) {
    final ch = String.fromCharCode(c);
    buf.write(_hiraToKata[ch] ?? ch);
  }
  return buf.toString();
}

String romajiToKata(String s) {
  s = s.toLowerCase();
  final out = StringBuffer();
  var i = 0;
  // 長い順にソート済み想定
  final sorted = List.of(_romajiMap)..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  while (i < s.length) {
    var matched = false;
    for (final (roma, kata) in sorted) {
      if (s.startsWith(roma, i)) {
        out.write(kata);
        i += roma.length;
        matched = true;
        break;
      }
    }
    if (!matched) {
      out.write(s[i]);
      i++;
    }
  }
  return out.toString();
}

String normalizeForSearch(String s) {
  if (s.isEmpty) return '';
  s = s.toLowerCase().trim();
  s = s.replaceAll(RegExp(r"[\s\-_'.]+"), '');
  s = hiraToKata(s);
  if (RegExp(r'[a-z]').hasMatch(s)) {
    s = romajiToKata(s);
  }
  return s;
}

bool isMatch(String queryNorm, List<String> names) {
  if (queryNorm.isEmpty) return false;
  // クエリ側も念のため再正規化（呼び出し側で済ませているが安全のため）
  final q = normalizeForSearch(queryNorm);
  if (q.isEmpty) return false;

  for (final name in names) {
    if (name.isEmpty) continue;

    // 1) 正規化後の部分一致（ひらがな/カタカナ/ローマ字対応）
    final n = normalizeForSearch(name);
    if (n.isNotEmpty && (n.contains(q) || q.contains(n))) return true;

    // 2) 英名など簡易正規化
    final simple = name.toLowerCase().replaceAll(RegExp(r"[\s\-_'.]+"), '');
    if (simple.contains(q) || q.contains(simple)) return true;

    // 3) 生文字列の部分一致（全角スペース等を除去）
    final raw = name.replaceAll(RegExp(r'[\s　]+'), '');
    final qRaw = queryNorm.replaceAll(RegExp(r'[\s　]+'), '');
    if (raw.contains(qRaw) || qRaw.contains(raw)) return true;

    // 4) ひらがな→カタカナだけした生比較（normalizeの副作用を避ける）
    final kataName = hiraToKata(name).replaceAll(RegExp(r'[\s　\-_]+'), '');
    final kataQ = hiraToKata(queryNorm).replaceAll(RegExp(r'[\s　\-_]+'), '');
    if (kataName.isNotEmpty && kataQ.isNotEmpty &&
        (kataName.contains(kataQ) || kataQ.contains(kataName))) {
      return true;
    }
  }
  return false;
}
