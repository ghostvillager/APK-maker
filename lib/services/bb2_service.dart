import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

const String checkName = '捕獲チェック.json';
const List<String> csvCandidates = [
  'boundless_black2_encounters_ja_full.csv',
  'boundless_encounters_enriched.csv',
  'boundless_pokedex_evo.csv',
  'boundless_black2_encounters_with_evo.csv',
  'boundless_full_pokedex_evo.csv',
];
const int bb2UdpPort = 38422;
// Python版に合わせてポートを広げる
const List<int> priorityPorts = [8000, 8080, 8888, 8500, 8001, 8002, 8081, 8880, 9000];
const List<int> extraPorts = [8010, 8020, 8030, 8040, 8050, 8060, 8070, 8090, 8100, 8200, 8300, 8400, 8600, 8700, 8800, 8900];
const String userAgent = 'BB2FlutterClient/1.1';
const String configKey = 'bb2_server_url';

class Bb2Service {
  String? base;
  List<Place> routes = [];
  Set<String> caught = {};
  String updatedAt = '';
  bool dirtyLocal = false;

  final _client = http.Client();

  Future<String?> getStoredUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(configKey);
  }

  Future<void> saveUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(configKey, url);
  }

  Future<http.Response> _get(String url, {Duration timeout = const Duration(seconds: 2)}) async {
    return _client.get(
      Uri.parse(url),
      headers: {
        'User-Agent': userAgent,
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
      },
    ).timeout(timeout);
  }

  Future<http.Response> _postJson(String url, Map<String, dynamic> body) async {
    return _client.post(
      Uri.parse(url),
      headers: {
        'User-Agent': userAgent,
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-cache',
      },
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 3));
  }

  String checkUrl(String base) =>
      '${base.replaceAll(RegExp(r'/$'), '')}/${Uri.encodeComponent(checkName)}';

  Future<String?> probeBase(String base, {Duration timeout = const Duration(milliseconds: 700)}) async {
    base = base.replaceAll(RegExp(r'/$'), '');

    // 1. 専用discoverエンドポイント
    try {
      final r = await _get('$base/bb2_discover', timeout: timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map && (j['app'] == 'bb2' || j['ok'] == true || j['port'] != null)) {
          return base;
        }
      }
    } catch (_) {}

    // 2. 捕獲チェックJSON
    try {
      final r = await _get(checkUrl(base), timeout: timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map || j is List) return base;
      }
    } catch (_) {}

    // 3. CSV
    for (final name in csvCandidates) {
      try {
        final r = await _get('$base/$name', timeout: timeout);
        if (r.statusCode == 200 && r.bodyBytes.length > 80) return base;
      } catch (_) {}
    }
    return null;
  }

  /// UDPビーコンをリッスンしてサーバーを探す
  Future<List<String>> listenUdpBeacon({Duration timeout = const Duration(seconds: 4)}) async {
    final found = <String>[];
    RawDatagramSocket? sock;
    try {
      // ポートを明示的にバインド。失敗したら別の方法を試す
      try {
        sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, bb2UdpPort,
            reuseAddress: true);
      } catch (_) {
        // バインド失敗時は諦めて空を返す（LANスキャンに任せる）
        return found;
      }
      sock.broadcastEnabled = true;
      sock.readEventsEnabled = true;

      final completer = Completer<List<String>>();
      late StreamSubscription sub;
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(List.from(found));
      });

      sub = sock.listen((event) async {
        if (event != RawSocketEvent.read) return;
        final dg = sock!.receive();
        if (dg == null) return;
        final data = dg.data;
        if (data.length < 8) return;

        // マジック "BB2DISC1"
        final magic = String.fromCharCodes(data.sublist(0, 8));
        if (magic != 'BB2DISC1') return;

        try {
          final j = jsonDecode(utf8.decode(data.sublist(8)));
          if (j is! Map || j['app'] != 'bb2') return;

          final bases = <String>[];
          if (j['bases'] is List) {
            for (final b in j['bases']) {
              final s = b.toString().replaceAll(RegExp(r'/$'), '');
              if (s.isNotEmpty) bases.add(s);
            }
          }
          final port = j['port'];
          if (port != null) {
            bases.insert(0, 'http://${dg.address.address}:$port');
          }

          for (final b in bases) {
            if (found.contains(b)) continue;
            // 軽くprobeして本当に生きているか確認
            final ok = await probeBase(b, timeout: const Duration(milliseconds: 800));
            if (ok != null && !found.contains(ok)) {
              found.add(ok);
              if (!completer.isCompleted) {
                completer.complete(List.from(found));
              }
            }
          }
        } catch (_) {}
      });

      final result = await completer.future;
      await sub.cancel();
      timer.cancel();
      return result;
    } catch (e) {
      print('[udp] $e');
      return found;
    } finally {
      sock?.close();
    }
  }

  Future<String> localIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback &&
              (addr.address.startsWith('192.168.') ||
                  addr.address.startsWith('10.') ||
                  addr.address.startsWith('172.'))) {
            return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  /// LANスキャン（Python版に近い範囲）
  Future<List<String>> discoverServers({void Function(int done, int total)? onProgress}) async {
    final found = <String>[];
    final ip = await localIp();
    final parts = ip.split('.');
    final base3 = parts.length == 4 ? '${parts[0]}.${parts[1]}.${parts[2]}' : '192.168.1';
    final me = parts.length == 4 ? (int.tryParse(parts[3]) ?? 1) : 1;

    final hosts = <String>{ip, '127.0.0.1'};
    // Python版に合わせて前後30台程度
    final start = (me - 30).clamp(1, 254);
    final end = (me + 30).clamp(1, 254);
    for (var i = start; i <= end; i++) {
      hosts.add('$base3.$i');
    }

    // 優先候補（自分とlocalhostの主要ポート）
    final candidates = <String>[];
    for (final h in [ip, '127.0.0.1']) {
      for (final p in priorityPorts) {
        candidates.add('http://$h:$p');
      }
    }
    // 周辺ホスト + 主要ポート
    for (final h in hosts) {
      if (h == ip || h == '127.0.0.1') continue;
      for (final p in priorityPorts) {
        candidates.add('http://$h:$p');
      }
    }
    // 追加ポート（自分だけ）
    for (final p in extraPorts) {
      candidates.add('http://$ip:$p');
    }

    final total = candidates.length;
    var done = 0;

    const batchSize = 16;
    for (var i = 0; i < candidates.length; i += batchSize) {
      if (found.isNotEmpty) break;
      final endIdx = (i + batchSize).clamp(0, candidates.length);
      final chunk = candidates.sublist(i, endIdx);

      final results = await Future.wait(chunk.map((url) async {
        final ok = await probeBase(url, timeout: const Duration(milliseconds: 400));
        done++;
        onProgress?.call(done, total);
        return ok;
      }));

      for (final r in results) {
        if (r != null && !found.contains(r)) {
          found.add(r);
        }
      }
    }
    onProgress?.call(total, total);
    return found;
  }

  Future<(Set<String>, String)> loadCatch(String base) async {
    final r = await _get(checkUrl(base), timeout: const Duration(seconds: 3));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is List) {
      return (j.map((e) => e.toString()).toSet(), '');
    }
    final caught = (j['caught'] as List? ?? []).map((e) => e.toString()).toSet();
    final updated = (j['updated_at'] ?? '').toString();
    return (caught, updated);
  }

  Future<void> saveCatch(String base, Set<String> caught) async {
    final payload = {
      'updated_at': DateTime.now().toString().substring(0, 19),
      'count': caught.length,
      'caught': caught.toList()..sort(),
    };
    final r = await _postJson(checkUrl(base), payload);
    if (r.statusCode >= 400) throw Exception('POST HTTP ${r.statusCode}');
  }

  Future<List<Place>> loadCsvRoutes(String base) async {
    List<int>? raw;
    for (final name in csvCandidates) {
      try {
        final r = await _get('${base.replaceAll(RegExp(r'/$'), '')}/$name',
            timeout: const Duration(seconds: 10));
        if (r.statusCode == 200 && r.bodyBytes.length > 50) {
          raw = r.bodyBytes;
          break;
        }
      } catch (_) {}
    }
    if (raw == null) throw Exception('出現CSVが見つかりません');

    final text = utf8.decode(raw, allowMalformed: true);
    final lines = const LineSplitter().convert(text);
    if (lines.isEmpty) return [];

    final headerLine = lines.first.replaceAll('\uFEFF', '');
    final headers = _parseCsvLine(headerLine);
    final headerIndex = {for (var i = 0; i < headers.length; i++) headers[i]: i};

    String cell(List<String> row, List<String> keys) {
      for (final k in keys) {
        final idx = headerIndex[k];
        if (idx != null && idx < row.length && row[idx].trim().isNotEmpty) {
          return row[idx].trim();
        }
      }
      return '';
    }

    final routes = <Place>[];
    Place? current;

    for (var i = 1; i < lines.length; i++) {
      final row = _parseCsvLine(lines[i]);
      if (row.isEmpty) continue;
      if (cell(row, ['note']) == 'same as') continue;

      final ja = cell(row, ['pokemon_ja', '名前']);
      final en = cell(row, ['pokemon', '英語名']);
      if (ja.isEmpty && en.isEmpty) continue;

      var rname = cell(row, ['route', 'route_base', '出現場所']);
      var rnameJa = cell(row, ['route_ja', '出現場所', 'route']);
      // PC版と同様: 出現場所が空でも捨てない（検索対象に残す）
      if (rname.isEmpty && rnameJa.isEmpty) {
        rnameJa = '（出現場所なし）';
        rname = '';
      } else if (rname.isEmpty) {
        rname = rnameJa;
      }

      final phase = cell(row, ['phase']);
      final method = cell(row, ['method', '方法']).isEmpty ? 'その他' : cell(row, ['method', '方法']);

      if (current == null || current.name != rname || current.phase != phase) {
        current = Place(
          name: rname,
          nameJa: rnameJa.isEmpty ? (rname.isEmpty ? '（出現場所なし）' : rname) : rnameJa,
          phase: phase,
        );
        routes.add(current);
      }

      Method? mobj;
      for (final m in current.methods) {
        if (m.name == method) {
          mobj = m;
          break;
        }
      }
      if (mobj == null) {
        mobj = Method(name: method);
        current.methods.add(mobj);
      }

      final typ = cell(row, ['type', 'タイプ', 'type1']);
      final typ2 = cell(row, ['type2', 'タイプ2']);
      final typeStr = [typ, typ2].where((x) => x.isNotEmpty).join('/');
      final evo = cell(row, ['evo']);

      mobj.pokemon.add(Pokemon(
        ja: ja,
        en: en,
        odds: cell(row, ['odds']),
        lvMin: cell(row, ['level_min', 'Lv最小']),
        lvMax: cell(row, ['level_max', 'Lv最大']),
        evo: evo,
        type: typeStr,
      ));
    }
    return routes;
  }

  /// evo 文字列から進化先名を抜き出す（検索専用・出現リストには入れない）
  static List<String> evoTargets(String evoStr) {
    if (evoStr.isEmpty || !evoStr.contains('→')) return [];
    final names = <String>[];
    for (final part in evoStr.split(RegExp(r'[/／]'))) {
      if (!part.contains('→')) continue;
      var right = part.split('→').last.trim();
      right = right.replaceAll(RegExp(r'[（(].*?[）)]'), '').trim();
      right = right.replaceAll(RegExp(r'\s+'), '');
      if (right.isNotEmpty &&
          right != '？？？' &&
          right != '???' &&
          right != '？？' &&
          right != '??') {
        names.add(right);
      }
    }
    return names;
  }

  List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final sb = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        inQuotes = !inQuotes;
      } else if (c == ',' && !inQuotes) {
        result.add(sb.toString());
        sb.clear();
      } else {
        sb.write(c);
      }
    }
    result.add(sb.toString());
    return result;
  }

  Future<bool> tryConnect(String baseUrl) async {
    try {
      final ok = await probeBase(baseUrl, timeout: const Duration(seconds: 2));
      if (ok == null) {
        // それでもCSVやcheckが取れるか試す
        try {
          await loadCatch(baseUrl);
        } catch (_) {}
      }
      final routes = await loadCsvRoutes(baseUrl);
      Set<String> caughtSet = {};
      String updated = '';
      try {
        final res = await loadCatch(baseUrl);
        caughtSet = res.$1;
        updated = res.$2;
      } catch (_) {}

      this.base = baseUrl.replaceAll(RegExp(r'/$'), '');
      this.routes = routes;
      this.caught = caughtSet;
      this.updatedAt = updated;
      await saveUrl(this.base!);
      return true;
    } catch (e) {
      print('[tryConnect] $e');
      return false;
    }
  }

  void dispose() {
    _client.close();
  }
}
