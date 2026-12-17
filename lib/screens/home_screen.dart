import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/bb2_service.dart';
import '../utils/search_normalize.dart';
import '../widgets/place_tile.dart';
import '../widgets/pokemon_tile.dart';

enum ViewMode { places, methods, pokemon, search }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final Bb2Service _svc = Bb2Service();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  ViewMode _view = ViewMode.places;
  Place? _curPlace;
  Method? _curMethod;
  String _searchQ = '';
  bool _hideCaught = false;
  bool _connecting = false;
  String _status = '起動中…';
  bool _stopAuto = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    Future.delayed(const Duration(milliseconds: 800), _startAutoConnect);
  }

  @override
  void dispose() {
    _stopAuto = true;
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _svc.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      final q = _searchCtrl.text.trim();
      setState(() {
        _searchQ = q;
        if (q.isNotEmpty) {
          _view = ViewMode.search;
          _curPlace = null;
          _curMethod = null;
        } else if (_view == ViewMode.search) {
          _view = ViewMode.places;
        }
      });
    });
  }

  Future<void> _startAutoConnect() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _status = 'PC配信を待っています…';
    });

    while (!_stopAuto && _svc.base == null) {
      // 1. UDPビーコン
      setState(() => _status = 'PC配信を待っています…');
      try {
        final found = await _svc.listenUdpBeacon(timeout: const Duration(seconds: 3));
        for (final b in found) {
          if (await _svc.tryConnect(b)) {
            if (mounted) {
              setState(() {
                _status = '';
                _connecting = false;
              });
            }
            return;
          }
        }
      } catch (e) {
        print('[udp] $e');
      }

      // 2. 前回のURL
      final stored = await _svc.getStoredUrl();
      if (stored != null && stored.isNotEmpty) {
        setState(() => _status = '前回の配信先へ接続中…');
        if (await _svc.tryConnect(stored)) {
          if (mounted) {
            setState(() {
              _status = '';
              _connecting = false;
            });
          }
          return;
        }
      }

      // 3. LANスキャン
      setState(() => _status = 'LAN検索中…');
      try {
        final found = await _svc.discoverServers(
          onProgress: (d, t) {
            if (mounted) setState(() => _status = 'LAN検索中 $d/$t');
          },
        );
        for (final b in found) {
          if (await _svc.tryConnect(b)) {
            if (mounted) {
              setState(() {
                _status = '';
                _connecting = false;
              });
            }
            return;
          }
        }
      } catch (e) {
        print('[scan] $e');
      }

      setState(() => _status = '未検出 · PCで bb2 を起動してください');
      for (var i = 0; i < 8; i++) {
        if (_stopAuto || _svc.base != null) break;
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    if (mounted) setState(() => _connecting = false);
  }

  int get _doneCount {
    final all = <String>{};
    for (final r in _svc.routes) {
      for (final m in r.methods) {
        for (final p in m.pokemon) {
          if (p.ja.isNotEmpty) all.add(p.ja);
        }
      }
    }
    return all.where((n) => _svc.caught.contains(n)).length;
  }

  int get _totalCount {
    final all = <String>{};
    for (final r in _svc.routes) {
      for (final m in r.methods) {
        for (final p in m.pokemon) {
          if (p.ja.isNotEmpty) all.add(p.ja);
        }
      }
    }
    return all.length;
  }

  void _openPlace(Place place) {
    setState(() {
      _curPlace = place;
      _curMethod = null;
      if (place.methods.length == 1) {
        _curMethod = place.methods.first;
        _view = ViewMode.pokemon;
      } else {
        _view = ViewMode.methods;
      }
    });
  }

  void _openMethod(Method method) {
    setState(() {
      _curMethod = method;
      _view = ViewMode.pokemon;
    });
  }

  bool _goBack() {
    if (_view == ViewMode.pokemon) {
      setState(() {
        if (_curPlace != null && _curPlace!.methods.length > 1) {
          _view = ViewMode.methods;
          _curMethod = null;
        } else {
          _view = ViewMode.places;
          _curPlace = null;
          _curMethod = null;
        }
      });
      return true;
    }
    if (_view == ViewMode.methods || _view == ViewMode.search) {
      setState(() {
        _view = ViewMode.places;
        _curPlace = null;
        _curMethod = null;
        _searchCtrl.clear();
        _searchQ = '';
      });
      return true;
    }
    return false;
  }

  Future<void> _toggleCaught(String name, bool active) async {
    if (_svc.base == null || name.isEmpty) return;
    final have = _svc.caught.contains(name);
    if (active == have) return;

    setState(() {
      if (active) {
        _svc.caught.add(name);
      } else {
        _svc.caught.remove(name);
      }
      _svc.dirtyLocal = true;
    });

    try {
      await _svc.saveCatch(_svc.base!, Set.from(_svc.caught));
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 600));
    _svc.dirtyLocal = false;
  }

  String get _title {
    switch (_view) {
      case ViewMode.places:
        return _searchQ.isNotEmpty ? '検索: $_searchQ' : '場所を選択';
      case ViewMode.methods:
        return _curPlace?.nameJa.isNotEmpty == true
            ? _curPlace!.nameJa
            : (_curPlace?.name ?? '方法');
      case ViewMode.pokemon:
        final place = _curPlace?.nameJa.isNotEmpty == true
            ? _curPlace!.nameJa
            : (_curPlace?.name ?? '');
        final method = methodLabel(_curMethod?.name ?? '');
        return method.isNotEmpty ? '$place · $method' : place;
      case ViewMode.search:
        return '検索: $_searchQ';
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (!_goBack()) {
          // 最上位ならアプリ終了を許可
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: (_view != ViewMode.places)
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new, size: 20),
                  onPressed: _goBack,
                )
              : null,
          title: Text(_title),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  '$_doneCount/$_totalCount',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // 検索バー + 捕獲済を隠す
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'ポケモン名・場所',
                        prefixIcon: Icon(Icons.search, size: 20),
                        isDense: true,
                      ),
                      // 日本語IMEが問題なく使える（ネイティブTextField）
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => setState(() => _hideCaught = !_hideCaught),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: Checkbox(
                            value: _hideCaught,
                            onChanged: (v) => setState(() => _hideCaught = v ?? false),
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          '捕獲済を隠す',
                          style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // ステータス
            if (_status.isNotEmpty && _svc.base == null)
              Container(
                width: double.infinity,
                color: const Color(0xFFF0F4F8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  _status,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
              ),

            // リスト本体
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_svc.base == null && _svc.routes.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'PCで bb2 を起動すると自動で繋がります',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 15),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (_view == ViewMode.search && _searchQ.isNotEmpty) {
      return _buildSearchResults();
    }
    if (_view == ViewMode.methods && _curPlace != null) {
      return _buildMethods();
    }
    if (_view == ViewMode.pokemon && _curMethod != null) {
      return _buildPokemonList();
    }
    return _buildPlaces();
  }

  Widget _buildPlaces() {
    final groups = <String, List<Place>>{
      'pre': [],
      'post': [],
      'johto': [],
      'other': [],
    };
    for (final r in _svc.routes) {
      // 出現場所なしは場所一覧には出さない（検索専用）
      final pname = r.nameJa.isNotEmpty ? r.nameJa : r.name;
      if (pname == '（出現場所なし）' || (r.name.isEmpty && r.nameJa.isEmpty)) {
        continue;
      }
      final ph = r.phase;
      if (groups.containsKey(ph)) {
        groups[ph]!.add(r);
      } else {
        groups['other']!.add(r);
      }
    }

    final labels = [
      ('pre', phaseLabel['pre']!),
      ('post', phaseLabel['post']!),
      ('johto', phaseLabel['johto']!),
      ('other', 'その他'),
    ];

    final children = <Widget>[];
    var n = 0;
    for (final (key, label) in labels) {
      final list = groups[key]!;
      if (list.isEmpty) continue;
      children.add(_section(label));
      for (final r in list) {
        n++;
        var total = 0;
        var done = 0;
        final methods = <String>[];
        for (final m in r.methods) {
          methods.add(methodLabel(m.name));
          for (final p in m.pokemon) {
            if (p.ja.isNotEmpty) {
              total++;
              if (_svc.caught.contains(p.ja)) done++;
            }
          }
        }
        var sub = methods.take(4).join(' · ');
        if (total > 0) {
          sub = sub.isEmpty ? '$done/$total' : '$sub · $done/$total';
        }
        children.add(PlaceTile(
          number: n.toString().padLeft(3, '0'),
          title: r.nameJa.isNotEmpty ? r.nameJa : r.name,
          subtitle: sub,
          onTap: () => _openPlace(r),
        ));
      }
    }

    if (children.isEmpty) {
      return const Center(child: Text('場所がありません', style: TextStyle(color: Colors.grey)));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: children,
    );
  }

  Widget _buildMethods() {
    final place = _curPlace!;
    final children = <Widget>[
      _section('${place.nameJa.isNotEmpty ? place.nameJa : place.name} · 方法を選択'),
    ];
    for (final m in place.methods) {
      final total = m.pokemon.length;
      final done = m.pokemon.where((p) => _svc.caught.contains(p.ja)).length;
      var sub = '$done/$total 捕獲';
      if (_hideCaught) {
        final visible = m.pokemon.where((p) => !_svc.caught.contains(p.ja)).length;
        sub += ' · 表示 $visible';
      }
      children.add(PlaceTile(
        title: methodLabel(m.name),
        subtitle: sub,
        onTap: () => _openMethod(m),
      ));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: children,
    );
  }

  Widget _buildPokemonList() {
    final place = _curPlace?.nameJa.isNotEmpty == true ? _curPlace!.nameJa : '';
    final method = methodLabel(_curMethod?.name ?? '');
    var rows = List<Pokemon>.from(_curMethod!.pokemon);
    if (_hideCaught) {
      rows = rows.where((p) => !_svc.caught.contains(p.ja)).toList();
    }

    final children = <Widget>[
      _section('$place / $method · 行をタップで捕獲切替'),
    ];

    if (rows.isEmpty) {
      children.add(const Padding(
        padding: EdgeInsets.all(16),
        child: Text('表示するポケモンがありません', style: TextStyle(color: Colors.grey)),
      ));
    } else {
      for (final p in rows) {
        final ja = p.ja.isNotEmpty ? p.ja : (p.en.isNotEmpty ? p.en : '?');
        final parts = <String>[];
        if (p.odds.isNotEmpty) parts.add(p.odds);
        if (p.levelText.isNotEmpty) parts.add('Lv${p.levelText}');
        if (p.type.isNotEmpty) parts.add(p.type);
        children.add(PokemonTile(
          name: ja,
          subtitle: parts.join(' · '),
          evo: p.evo,
          checked: _svc.caught.contains(ja),
          onToggle: (v) => _toggleCaught(ja, v),
        ));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: children,
    );
  }

  Widget _buildSearchResults() {
    // 検索専用: 出現リストは本物のみ。進化先はここでだけ拾う
    final qNorm = normalizeForSearch(_searchQ);
    final hits = <Widget>[];
    var count = 0;

    void addHit({
      required String displayName,
      required String place,
      required String method,
      required Pokemon p,
      String? evoOverride,
    }) {
      final parts = <String>[];
      if (p.odds.isNotEmpty) parts.add(p.odds);
      if (p.levelText.isNotEmpty) parts.add('Lv${p.levelText}');
      parts.add(place);
      parts.add(method);
      if (p.type.isNotEmpty) parts.add(p.type);

      hits.add(PokemonTile(
        name: displayName,
        subtitle: parts.join(' · '),
        evo: evoOverride ?? p.evo,
        checked: _svc.caught.contains(displayName),
        onToggle: (v) => _toggleCaught(displayName, v),
      ));
      count++;
    }

    for (final r in _svc.routes) {
      final place = r.nameJa.isNotEmpty ? r.nameJa : r.name;
      for (final m in r.methods) {
        final method = methodLabel(m.name);
        for (final p in m.pokemon) {
          final ja = p.ja;
          final en = p.en;
          if (ja.isEmpty && en.isEmpty) continue;

          final nameHit = isMatch(qNorm, [ja, en]) || isMatch(_searchQ, [ja, en]);
          final placeHit = isMatch(qNorm, [place, method, m.name]) ||
              isMatch(_searchQ, [place, method, m.name]);

          if (nameHit || placeHit) {
            // 本物の出現エントリ
            final displayName = ja.isNotEmpty ? ja : en;
            addHit(displayName: displayName, place: place, method: method, p: p);
          } else {
            // 進化先だけがヒットした場合（出現リストには入れない・検索時のみ）
            for (final tgt in Bb2Service.evoTargets(p.evo)) {
              if (isMatch(qNorm, [tgt]) || isMatch(_searchQ, [tgt])) {
                final parent = ja.isNotEmpty ? ja : en;
                addHit(
                  displayName: tgt,
                  place: place,
                  method: method,
                  p: p,
                  evoOverride: '←$parent から進化',
                );
                break;
              }
            }
          }

          if (count >= 800) break;
        }
        if (count >= 800) break;
      }
      if (count >= 800) break;
    }

    if (hits.isEmpty) {
      return const Center(child: Text('ヒットなし', style: TextStyle(color: Colors.grey)));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: hits,
    );
  }

  Widget _section(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Color(0xFF6B7280),
        ),
      ),
    );
  }
}
