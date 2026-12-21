// ignore_for_file: curly_braces_in_flow_control_structures, deprecated_member_use, unnecessary_import, unnecessary_underscores, use_build_context_synchronously

import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:js_interop';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'main.dart' show hexToColor;

const _profileLayoutLabels = <String, String>{
  'card_theme': 'カードテーマ',
  'song_format': '好きな楽曲の表示',
  'live_format': 'ライブ履歴の表示',
  'stat_format': '記録数値の表示',
  'card_aspect': 'カード縦横比',
};
const _profileLayoutDescriptions = <String, String>{
  'card_theme': 'プロフィールカード全体の紙質や枠の雰囲気',
  'song_format': '登録した楽曲の見せ方',
  'live_format': '参加したライブ・好きなライブの見せ方',
  'stat_format': '訪問数・推し歴などの見せ方',
  'card_aspect': 'カード・保存画像の比率',
};
const _profileLayoutOptions = <String, Map<String, String>>{
  'card_theme': {
    'notebook': '推しノート',
    'polaroid': 'チェキ・ポラロイド風',
    'ticket': 'ライブチケット風',
  },
  'song_format': {
    'polaroid_grid': 'チェキ風グリッド',
    'cd_shelf': 'CD棚',
    'list': 'シンプルリスト',
  },
  'live_format': {'ticket': 'チケット風', 'stamp_list': 'スタンプ一覧'},
  'stat_format': {'stamp': 'スタンプ風', 'label': 'ラベル風'},
  'card_aspect': {
    'story': 'ストーリー縦長（9:16）',
    'landscape': 'ライブチケット横長',
    'auto': '内容に合わせる（自動）',
  },
};
const _profileLayoutOptionDescriptions = <String, Map<String, String>>{
  'card_theme': {
    'notebook': '罫線と左の綴じアクセントが入った手帳風デザイン',
    'polaroid': '太い白枠とやわらかい影の写真フレーム風',
    'ticket': '切り取り線とパンチ穴のあるチケット風',
  },
  'song_format': {
    'polaroid_grid': 'ジャケット写真を2列カードで並べて表示',
    'cd_shelf': '横スクロールのケース風カードで並べて表示',
    'list': 'サムネイル付きの縦リストで見やすく表示',
  },
  'live_format': {
    'ticket': 'ミシン目と半券カラーの横長チケットで表示',
    'stamp_list': '日付バッジ付きのコンパクトな行で一覧表示',
  },
  'stat_format': {'stamp': '枠付きの押印風バッジで強調表示', 'label': 'すっきり並んだシンプルなチップで表示'},
  'card_aspect': {
    'story': 'SNSストーリーズ投稿向けの縦長比率',
    'landscape': '横長のライブチケット風レイアウトで表示',
    'auto': '項目量に合わせて高さを自動調整',
  },
};
const _profileSectionLabels = <String, String>{
  'header': 'ヘッダー（名前・推し）',
  'bio': '自己紹介',
  'stats': '記録（訪問・ライブ・推し歴）',
  'favorite_songs': '好きな楽曲',
  'attended_lives': '参加したライブ',
  'favorite_lives': '好きなライブ',
};

@JS('eval')
external JSAny jsEval(JSString code);

class _MemberSelectionPage extends StatefulWidget {
  final String groupName;
  final List<String> members;
  final String initialMember;

  const _MemberSelectionPage({
    required this.groupName,
    required this.members,
    required this.initialMember,
  });

  @override
  State<_MemberSelectionPage> createState() => _MemberSelectionPageState();
}

class _MemberSelectionPageState extends State<_MemberSelectionPage> {
  late String _selected = widget.initialMember;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('推しメンバー追加・編集'),
        actions: [
          TextButton(
            onPressed: widget.members.isEmpty
                ? null
                : () => Navigator.pop(context, _selected),
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.groups),
            title: Text(widget.groupName),
            subtitle: const Text('推しグループ'),
          ),
          if (widget.members.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('選択できる推しメンバーがありません'),
            )
          else
            RadioGroup<String>(
              groupValue: _selected,
              onChanged: (value) => setState(() => _selected = value ?? ''),
              child: Column(
                children: [
                  for (final member in widget.members)
                    RadioListTile<String>(value: member, title: Text(member)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class ProfileTab extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final bool isDarkMode;
  final JsonMap? me;
  final List<JsonMap> userOshis;
  final List<dynamic> pins;
  final List<JsonMap> liveCounters;
  final List<dynamic> groups;
  final JsonMap? activeOshi;
  final VoidCallback? onOpenProfileEdit;
  final VoidCallback? onOpenOshiSettings;
  final VoidCallback? onOpenMapTab;

  const ProfileTab({
    super.key,
    required this.api,
    required this.themeColor,
    required this.isDarkMode,
    required this.me,
    required this.userOshis,
    required this.pins,
    required this.liveCounters,
    required this.groups,
    this.activeOshi,
    this.onOpenProfileEdit,
    this.onOpenOshiSettings,
    this.onOpenMapTab,
  });

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _AddFavoriteSongPage extends StatefulWidget {
  final ApiClient api;
  final List<dynamic> initialSongs;
  final List<dynamic> candidates;
  final int groupId;
  final String groupName;

  const _AddFavoriteSongPage({
    required this.api,
    required this.initialSongs,
    required this.candidates,
    required this.groupId,
    required this.groupName,
  });

  @override
  State<_AddFavoriteSongPage> createState() => _AddFavoriteSongPageState();
}

class _AddFavoriteSongPageState extends State<_AddFavoriteSongPage> {
  final _queryController = TextEditingController();
  late final List<dynamic> _selected = widget.initialSongs
      .map((song) => Map<String, dynamic>.from(song as Map))
      .toList();
  List<dynamic> _results = [];
  Timer? _debounce;
  int _requestSeq = 0;
  bool _searching = false;
  String _lastQuery = '';
  String? _searchError;
  bool _showAllCandidates = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  String _trackId(Map<String, dynamic> song) =>
      song['track_id']?.toString() ?? '';

  bool _isSelected(Map<String, dynamic> song) {
    final id = _trackId(song);
    return _selected.any(
      (item) => _trackId(Map<String, dynamic>.from(item as Map)) == id,
    );
  }

  bool _belongsToOshiGroup(Map<String, dynamic> song) {
    final rawGroupId =
        song['group_id'] ?? song['oshi_group_id'] ?? song['artist_id'];
    final songGroupId = rawGroupId is num
        ? rawGroupId.toInt()
        : int.tryParse(rawGroupId?.toString() ?? '');
    if (songGroupId != null && widget.groupId > 0) {
      return songGroupId == widget.groupId;
    }
    final groupName = widget.groupName.trim().toLowerCase();
    if (groupName.isEmpty) return false;
    final artist = song['artist']?.toString().trim().toLowerCase() ?? '';
    final artistNames = song['artist_name']?.toString().trim().toLowerCase();
    return artist == groupName || artistNames == groupName;
  }

  void _toggleSong(Map<String, dynamic> song) {
    final id = _trackId(song);
    setState(() {
      if (_isSelected(song)) {
        _selected.removeWhere(
          (item) => _trackId(Map<String, dynamic>.from(item as Map)) == id,
        );
      } else if (_selected.length < 20) {
        _selected.add(song);
      }
    });
  }

  void _finish() {
    Navigator.pop(context, List<dynamic>.from(_selected));
  }

  Future<void> _runSearch(String raw, {bool immediate = false}) async {
    _debounce?.cancel();
    final query = raw.trim();
    if (query.isEmpty) {
      _requestSeq++;
      setState(() {
        _results = [];
        _lastQuery = '';
        _searchError = null;
        _searching = false;
      });
      return;
    }

    Future<void> search() async {
      final request = ++_requestSeq;
      setState(() {
        _lastQuery = query;
        _searching = true;
        _searchError = null;
      });
      try {
        final results = await widget.api.searchMusic(query);
        if (!mounted || request != _requestSeq) return;
        final normalizedQuery = query.toLowerCase();
        bool matches(Map<String, dynamic> song) {
          final title = song['title']?.toString().toLowerCase() ?? '';
          final artist =
              (song['artist'] ?? song['artist_name'])
                  ?.toString()
                  .toLowerCase() ??
              '';
          return title.startsWith(normalizedQuery) ||
              artist.startsWith(normalizedQuery) ||
              title.contains(normalizedQuery) ||
              artist.contains(normalizedQuery);
        }

        final candidates = widget.candidates
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where(_belongsToOshiGroup)
            .where(matches);
        final combined = <String, Map<String, dynamic>>{};
        for (final song in [
          ...candidates,
          ...results
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .where(_belongsToOshiGroup),
        ]) {
          final id = _trackId(song);
          combined[id.isEmpty ? jsonEncode(song) : id] = song;
        }
        setState(() {
          _results = combined.values.toList();
          _searching = false;
        });
      } catch (_) {
        if (!mounted || request != _requestSeq) return;
        setState(() {
          _results = [];
          _searching = false;
          _searchError = '楽曲の検索に失敗しました';
        });
      }
    }

    if (immediate) {
      await search();
    } else {
      _debounce = Timer(const Duration(milliseconds: 250), search);
    }
  }

  Widget _songTile(dynamic raw) {
    final song = Map<String, dynamic>.from(raw as Map);
    final selected = _isSelected(song);
    final artworkUrl = song['artwork_url']?.toString() ?? '';
    return ListTile(
      leading: artworkUrl.isNotEmpty
          ? ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(
                artworkUrl,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.music_note),
                ),
              ),
            )
          : const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.music_note),
            ),
      title: Text(song['title']?.toString() ?? ''),
      subtitle: Text(song['artist']?.toString() ?? ''),
      trailing: FilledButton.tonalIcon(
        onPressed: !selected && _selected.length >= 20
            ? null
            : () => _toggleSong(song),
        icon: Icon(selected ? Icons.check : Icons.add),
        label: Text(selected ? '追加済み' : '追加'),
      ),
      onTap: !selected && _selected.length >= 20
          ? null
          : () => _toggleSong(song),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('好きな楽曲を追加・編集'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: Text('保存 (${_selected.length}/20)'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _queryController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '曲名・アーティスト名で検索',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _queryController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'クリア',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _queryController.clear();
                          _runSearch('', immediate: true);
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: _runSearch,
              onSubmitted: (value) => _runSearch(value, immediate: true),
            ),
          ),
          if (_searching) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (_lastQuery.isNotEmpty) ...[
                  const ListTile(
                    title: Text(
                      '検索結果',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (_searchError != null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_searchError!),
                    )
                  else if (!_searching && _results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('「$_lastQuery」に一致する楽曲が見つかりません'),
                    )
                  else
                    ..._results.map(_songTile),
                  const Divider(),
                ],
                if (_queryController.text.trim().isEmpty &&
                    widget.candidates.isNotEmpty) ...[
                  const ListTile(
                    title: Text(
                      '推しグループの楽曲候補',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  ...widget.candidates
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .where(_belongsToOshiGroup)
                      .take(_showAllCandidates ? 10000 : 5)
                      .map(_songTile),
                  if (widget.candidates
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .where(_belongsToOshiGroup)
                              .length >
                          5 &&
                      !_showAllCandidates)
                    Center(
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _showAllCandidates = true),
                        child: const Text('すべて表示'),
                      ),
                    ),
                ],
                if (_selected.isNotEmpty) ...[
                  const Divider(),
                  const ListTile(
                    title: Text(
                      '表示順',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text('ドラッグして表示順を変更'),
                  ),
                  SizedBox(
                    height: (_selected.length * 72.0).clamp(72.0, 360.0),
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: _selected.length,
                      onReorderItem: (oldIndex, newIndex) {
                        setState(() {
                          final item = _selected.removeAt(oldIndex);
                          _selected.insert(newIndex, item);
                        });
                      },
                      itemBuilder: (context, index) {
                        final song = Map<String, dynamic>.from(
                          _selected[index] as Map,
                        );
                        return ListTile(
                          key: ValueKey(_trackId(song)),
                          leading: ReorderableDragStartListener(
                            index: index,
                            child: const Icon(Icons.drag_handle),
                          ),
                          title: Text(song['title']?.toString() ?? ''),
                          subtitle: Text(song['artist']?.toString() ?? ''),
                          trailing: IconButton(
                            tooltip: '削除',
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => _toggleSong(song),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OshiProfileCard extends StatelessWidget {
  final Color theme;
  final bool isDark;
  final Map<String, dynamic> config;
  final Map<String, dynamic> layout;
  final String username;
  final String bio;
  final List groups;
  final List songs;
  final List lives;
  final List attendedLives;
  final int visited;
  final int wants;
  final List<String> wantSpotNames;
  final int liveCount;
  final int oshiDays;
  final bool readOnly;

  const OshiProfileCard({
    super.key,
    required this.theme,
    required this.isDark,
    required this.config,
    required this.layout,
    required this.username,
    required this.bio,
    required this.groups,
    required this.songs,
    required this.lives,
    required this.attendedLives,
    required this.visited,
    required this.wants,
    required this.wantSpotNames,
    required this.liveCount,
    required this.oshiDays,
    this.readOnly = false,
  });

  bool show(String key) => config[key] != false;

  @override
  Widget build(BuildContext context) {
    final cardTheme = layout['card_theme']?.toString() ?? 'notebook';
    final aspect = layout['card_aspect']?.toString() ?? 'story';
    final defaults = const [
      'header',
      'bio',
      'stats',
      'favorite_songs',
      'attended_lives',
      'favorite_lives',
    ];
    final rawOrder = layout['section_order'] is List
        ? List<String>.from(layout['section_order'] as List)
        : <String>[];
    final order = <String>[];
    for (final key in [...rawOrder, ...defaults]) {
      if (defaults.contains(key) && !order.contains(key)) order.add(key);
    }
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final key in order)
          if (key == 'header')
            _headerSection(show, username, groups, textColor)
          else if (key == 'bio' && bio.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(bio, style: TextStyle(color: muted)),
            )
          else if (key == 'stats')
            _statsSection(layout, textColor)
          else if (key == 'favorite_songs' &&
              show('show_favorite_songs') &&
              songs.isNotEmpty)
            _songsSection(
              layout['song_format']?.toString() ?? 'polaroid_grid',
              textColor,
              muted,
            )
          else if (key == 'attended_lives' &&
              show('show_attended_lives') &&
              attendedLives.isNotEmpty)
            _livesSection(
              layout['live_format']?.toString() ?? 'ticket',
              textColor,
              muted,
              attendedLives,
              true,
            )
          else if (key == 'favorite_lives' &&
              show('show_favorite_lives') &&
              lives.isNotEmpty)
            _livesSection(
              layout['live_format']?.toString() ?? 'ticket',
              textColor,
              muted,
              lives,
              false,
            ),
      ],
    );

    final isLandscapeTicket = aspect == 'landscape';
    final card = cardTheme == 'notebook'
        ? Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _NotebookPaperPainter(theme: theme, isDark: isDark),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(50, 18, 18, 22),
                child: content,
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(height: 6, color: theme),
              ),
            ],
          )
        : cardTheme == 'polaroid'
        ? Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(4),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 18,
                  offset: Offset(0, 10),
                ),
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : theme.withValues(alpha: 0.05),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: content,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 12),
                  child: Center(
                    child: Text(
                      username.isNotEmpty
                          ? '@$username  •  OshiMap'
                          : 'OshiMap',
                      style: TextStyle(color: muted, letterSpacing: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          )
        : ClipPath(
            clipper: const _TicketClipper(),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF111827) : Colors.white,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 74,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    color: theme,
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'LIVE PASS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.8,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'OSHI TICKET',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white70),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'No. 0001',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 1,
                    width: double.infinity,
                    child: CustomPaint(painter: const _DashedLinePainter()),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        content,
                        const SizedBox(height: 12),
                        Container(
                          height: 1,
                          color: muted.withValues(alpha: 0.35),
                        ),
                        SizedBox(
                          height: 26,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _TicketBarcodePainter(color: muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(
        maxWidth: isLandscapeTicket ? 820 : (aspect == 'story' ? 420 : 620),
        minHeight: aspect == 'story' ? 680 : 0,
      ),
      decoration: cardTheme == 'notebook'
          ? BoxDecoration(
              color: isDark ? const Color(0xFF161B26) : const Color(0xFFFFFDF5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF2B3447)
                    : const Color(0xFFE5DEC9),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1F000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            )
          : null,
      child: isLandscapeTicket
          ? AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF111827) : Colors.white,
                  border: Border.all(color: theme, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: 780,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 104,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.confirmation_number,
                                size: 48,
                                color: theme,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'LIVE\nTICKET',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: theme,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          constraints: const BoxConstraints(minHeight: 180),
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          color: muted,
                        ),
                        Expanded(child: content),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : card,
    );
  }

  Widget _headerSection(
    bool Function(String) show,
    String username,
    List groups,
    Color textColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (show('show_username'))
          Text(
            username,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        if (show('show_groups') || show('show_members')) ...[
          const SizedBox(height: 10),
          for (final raw in groups.take(12))
            Text(
              (() {
                final oshi = Map<String, dynamic>.from(raw as Map);
                final group = oshi['group_name']?.toString() ?? '';
                final member = oshi['member_name']?.toString() ?? '';
                return show('show_groups')
                    ? (show('show_members') && member.isNotEmpty
                          ? '$group / $member'
                          : group)
                    : member;
              })(),
              style: TextStyle(color: textColor),
            ),
        ],
      ],
    );
  }

  Widget _statsSection(Map<String, dynamic> layout, Color textColor) {
    final stamp = layout['stat_format']?.toString() == 'stamp';
    final stats = <Widget>[
      if (show('show_visited_count')) Text('投稿 $visited'),
      if (show('show_want_count'))
        for (final name in wantSpotNames) Text('行きたい $name'),
      if (show('show_live_count')) Text('ライブ $liveCount'),
      if (show('show_oshi_days')) Text('推し歴 $oshiDays日'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: stamp
          ? Wrap(
              spacing: 8,
              runSpacing: 8,
              children: stats
                  .map(
                    (w) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: theme, width: 2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DefaultTextStyle(
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                        child: w,
                      ),
                    ),
                  )
                  .toList(),
            )
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              children: stats
                  .map(
                    (w) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: theme.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: DefaultTextStyle(
                        style: TextStyle(color: textColor),
                        child: w,
                      ),
                    ),
                  )
                  .toList(),
            ),
    );
  }

  Widget _songsSection(String format, Color textColor, Color muted) {
    Widget card(dynamic raw) {
      final song = Map<String, dynamic>.from(raw as Map);
      final image = song['artwork_url']?.toString();
      if (format == 'cd_shelf') {
        return Container(
          width: 120,
          margin: const EdgeInsets.only(right: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (image?.isNotEmpty == true)
                Image.network(
                  image!,
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                ),
              Text(
                song['title']?.toString() ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor),
              ),
            ],
          ),
        );
      }
      if (format == 'list') {
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: image?.isNotEmpty == true
              ? Image.network(image!, width: 44, height: 44, fit: BoxFit.cover)
              : null,
          title: Text(
            song['title']?.toString() ?? '',
            style: TextStyle(color: textColor),
          ),
          subtitle: Text(
            song['artist']?.toString() ?? '',
            style: TextStyle(color: muted),
          ),
        );
      }
      return Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F2937) : Colors.white,
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 4)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image?.isNotEmpty == true)
              AspectRatio(
                aspectRatio: 1,
                child: Image.network(image!, fit: BoxFit.cover),
              ),
            const SizedBox(height: 4),
            Text(
              song['title']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: textColor),
            ),
            Text(
              song['artist']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '好きな楽曲',
            style: TextStyle(fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 6),
          if (format == 'cd_shelf')
            SizedBox(
              height: 150,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: songs.take(20).map(card).toList(),
              ),
            )
          else if (format == 'polaroid_grid')
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.82,
              children: songs.take(20).map(card).toList(),
            )
          else
            Column(children: songs.take(20).map(card).toList()),
        ],
      ),
    );
  }

  Widget _livesSection(
    String format,
    Color textColor,
    Color muted,
    List items,
    bool attended,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            attended ? '参加したライブ' : '好きなライブ',
            style: TextStyle(fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 6),
          for (final raw in items.take(100)) ...[
            Builder(
              builder: (context) {
                final live = Map<String, dynamic>.from(raw as Map);
                final date = live['event_date']?.toString() ?? '';
                final title =
                    '${live['group_name'] ?? ''} / ${live['title'] ?? ''}';
                final venue =
                    live['venue']?.toString() ??
                    live['location_name']?.toString() ??
                    '';
                if (format == 'ticket') {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 78,
                          child: Text(
                            date,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme,
                            ),
                          ),
                        ),
                        Container(height: 44, width: 1, color: theme),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: TextStyle(color: textColor)),
                              Text(
                                venue,
                                style: TextStyle(fontSize: 12, color: muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: theme.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          date,
                          style: TextStyle(fontSize: 12, color: theme),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$title  $venue',
                          style: TextStyle(color: textColor),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _NotebookPaperPainter extends CustomPainter {
  final Color theme;
  final bool isDark;

  const _NotebookPaperPainter({required this.theme, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = isDark ? const Color(0xFF263042) : const Color(0xFFE7DFCB)
      ..strokeWidth = 1;
    for (double y = 28; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    final marginPaint = Paint()
      ..color = theme.withValues(alpha: isDark ? 0.5 : 0.4)
      ..strokeWidth = 1.2;
    canvas.drawLine(const Offset(36, 0), Offset(36, size.height), marginPaint);

    final holeFill = Paint()
      ..color = isDark ? const Color(0xFF0B1120) : const Color(0xFFF1ECE1)
      ..style = PaintingStyle.fill;
    final holeBorder = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFD6CDB7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (double y = 32; y < size.height; y += 64) {
      canvas.drawCircle(Offset(16, y), 5, holeFill);
      canvas.drawCircle(Offset(16, y), 5, holeBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _NotebookPaperPainter oldDelegate) =>
      oldDelegate.theme != theme || oldDelegate.isDark != isDark;
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    const dashWidth = 6.0;
    const dashSpace = 4.0;
    double startX = 0;
    while (startX < size.width) {
      canvas.drawLine(Offset(startX, 0), Offset(startX + dashWidth, 0), paint);
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) => false;
}

class _TicketBarcodePainter extends CustomPainter {
  final Color color;

  const _TicketBarcodePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    const widths = <double>[1, 2, 1, 3, 1, 2, 4, 1, 2, 1, 3, 1];
    double x = 0;
    var index = 0;
    while (x < size.width) {
      final width = widths[index % widths.length];
      canvas.drawLine(
        Offset(x, 2),
        Offset(x, size.height - 2),
        paint..strokeWidth = width,
      );
      x += width + 3;
      index++;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketBarcodePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _TicketClipper extends CustomClipper<Path> {
  const _TicketClipper();

  @override
  Path getClip(Size size) {
    const radius = 14.0;
    const notchRadius = 12.0;
    const stubY = 74.0;
    final path = Path();
    path.moveTo(radius, 0);
    path.lineTo(size.width - radius, 0);
    path.quadraticBezierTo(size.width, 0, size.width, radius);
    path.lineTo(size.width, stubY - notchRadius);
    path.arcToPoint(
      Offset(size.width, stubY + notchRadius),
      radius: const Radius.circular(notchRadius),
      clockwise: false,
    );
    path.lineTo(size.width, size.height - radius);
    path.quadraticBezierTo(
      size.width,
      size.height,
      size.width - radius,
      size.height,
    );
    path.lineTo(radius, size.height);
    path.quadraticBezierTo(0, size.height, 0, size.height - radius);
    path.lineTo(0, stubY + notchRadius);
    path.arcToPoint(
      Offset(0, stubY - notchRadius),
      radius: const Radius.circular(notchRadius),
      clockwise: false,
    );
    path.lineTo(0, radius);
    path.quadraticBezierTo(0, 0, radius, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _TicketClipper oldClipper) => false;
}

class _ProfileTabState extends State<ProfileTab> {
  final GlobalKey _cardKey = GlobalKey();
  Map<String, bool> _config = _defaultConfig();
  List<dynamic> _songs = [];
  List<dynamic> _lives = [];
  List<dynamic> _attendedLives = [];
  List<dynamic> _songCandidates = [];
  List<dynamic> _attendedLiveCandidates = [];
  final Map<int, List<String>> _oshiGroupMemberCandidates = {};
  Set<String> _visibleWantSpotKeys = {};
  String _bio = '';
  bool _loading = true;
  Map<String, dynamic> _layoutOptions = _defaultLayoutOptions();
  bool _capturingCard = false;
  final Map<int, String> _memberOverrides = {};

  static Map<String, dynamic> _defaultLayoutOptions() => {
    'card_theme': 'notebook',
    'song_format': 'polaroid_grid',
    'live_format': 'ticket',
    'stat_format': 'stamp',
    'card_aspect': 'story',
    'section_order': [
      'header',
      'bio',
      'stats',
      'favorite_songs',
      'attended_lives',
      'favorite_lives',
    ],
  };

  static Map<String, bool> _defaultConfig() => {
    'show_username': true,
    'show_groups': true,
    'show_members': true,
    'show_visited_count': true,
    'show_want_count': true,
    'show_live_count': true,
    'show_attended_lives': true,
    'show_oshi_days': true,
    'show_favorite_songs': true,
    'show_favorite_lives': true,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.getMyProfile();
      final raw = data['display_config'];
      if (raw is Map) {
        _config = _defaultConfig();
        for (final key in _config.keys) {
          if (raw[key] is bool) _config[key] = raw[key] as bool;
        }
      }
      if (data['layout_options'] is Map) {
        _layoutOptions = Map<String, dynamic>.from(
          data['layout_options'] as Map,
        );
      }
      _songs = data['favorite_songs'] is List
          ? List<dynamic>.from(data['favorite_songs'] as List)
          : [];
      _lives = data['favorite_lives'] is List
          ? List<dynamic>.from(data['favorite_lives'] as List)
          : [];
      _attendedLives = data['attended_lives'] is List
          ? List<dynamic>.from(data['attended_lives'] as List)
                .take(100)
                .toList()
          : [];
      _bio = data['bio']?.toString() ?? '';
      final candidateSongs = <dynamic>[];
      final seen = <String>{};
      final activeOshi =
          widget.activeOshi ??
          (widget.userOshis.isEmpty ? null : widget.userOshis.first);
      if (activeOshi != null) {
        final oshi = activeOshi;
        final groupName = oshi['group_name']?.toString() ?? '';
        final groupId = (oshi['group_id'] as num?)?.toInt();
        if (groupName.isNotEmpty) {
          final results = await widget.api.searchMusic(groupName);
          for (final raw in results) {
            final song = Map<String, dynamic>.from(raw as Map);
            song['group_id'] = groupId;
            final id = song['track_id']?.toString() ?? '';
            if (id.isNotEmpty && seen.add(id)) candidateSongs.add(song);
          }
        }
        if (groupId != null) {
          final oshipedia = await _loadOshipediaData(groupId);
          if (oshipedia != null) {
            _attendedLiveCandidates = oshipedia['lives'] is List
                ? List<dynamic>.from(oshipedia['lives'] as List)
                : [];
            final rawMembers = oshipedia['members'];
            if (rawMembers is List) {
              _oshiGroupMemberCandidates[groupId] = rawMembers
                  .map(
                    (member) => member is Map
                        ? (member['name'] ?? member['member_name'])
                              ?.toString()
                              .trim()
                        : member.toString().trim(),
                  )
                  .whereType<String>()
                  .where((member) => member.isNotEmpty)
                  .toSet()
                  .toList();
            }
          } else {
            _attendedLiveCandidates = [];
          }
        }
      }
      _songCandidates = candidateSongs;
      final prefs = await SharedPreferences.getInstance();
      final visibleKeys = prefs.getStringList(_wantSpotPrefsKey);
      _visibleWantSpotKeys = visibleKeys == null
          ? _wantSpots.map(_wantSpotKey).toSet()
          : visibleKeys.toSet();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<Map<String, dynamic>?> _loadOshipediaData(int groupId) async {
    final groupName = widget.groups
        .whereType<Map>()
        .map((raw) => Map<String, dynamic>.from(raw))
        .where((group) => (group['id'] as num?)?.toInt() == groupId)
        .map((group) => group['name']?.toString().trim() ?? '')
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    try {
      final manifestRaw = jsonDecode(
        await rootBundle.loadString('../data/oshipedia/seed_manifest.json'),
      );
      Map<String, dynamic>? manifestEntry;
      if (manifestRaw is List) {
        for (final raw in manifestRaw.whereType<Map>()) {
          final entry = Map<String, dynamic>.from(raw);
          if ((entry['group_id'] as num?)?.toInt() == groupId ||
              (groupName.isNotEmpty &&
                  entry['name']?.toString() == groupName)) {
            manifestEntry = entry;
            break;
          }
        }
      }
      final name = manifestEntry?['name']?.toString().trim() ?? groupName;
      final seedId = (manifestEntry?['group_id'] as num?)?.toInt() ?? groupId;
      if (name.isEmpty) return null;
      final defaultsRaw = jsonDecode(
        await rootBundle.loadString(
          '../data/oshipedia/groups/${seedId}_${name.replaceAll('/', '_')}.json',
        ),
      );
      if (defaultsRaw is! Map) return null;
      final defaults = Map<String, dynamic>.from(defaultsRaw);
      final userId =
          widget.activeOshi?['user_id']?.toString() ??
          widget.me?['id']?.toString() ??
          'anonymous';
      final prefs = await SharedPreferences.getInstance();
      final personalRaw = prefs.getString(
        'oshipedia_personal_v1:$userId:$groupId',
      );
      if (personalRaw != null) {
        final personal = jsonDecode(personalRaw);
        if (personal is Map) return Map<String, dynamic>.from(personal);
      }
      return defaults;
    } on FormatException {
      return null;
    } on FlutterError {
      return null;
    }
  }

  JsonMap _payload() => {
    'display_config': _config,
    'layout_options': _layoutOptions,
    'favorite_songs': _songs,
    'favorite_lives': _lives,
    'attended_lives': _attendedLives,
    'bio': _bio,
  };

  Future<void> _save() async {
    try {
      final saved = await widget.api.updateMyProfile(_payload());
      if (!mounted) return;
      setState(() {
        _bio = saved['bio']?.toString() ?? _bio;
        _songs = saved['favorite_songs'] is List
            ? List<dynamic>.from(saved['favorite_songs'] as List)
            : _songs;
        _lives = saved['favorite_lives'] is List
            ? List<dynamic>.from(saved['favorite_lives'] as List)
            : _lives;
        _attendedLives = saved['attended_lives'] is List
            ? List<dynamic>.from(saved['attended_lives'] as List)
            : _attendedLives;
        if (saved['display_config'] is Map) {
          final raw = saved['display_config'] as Map;
          _config = _defaultConfig();
          for (final key in _config.keys) {
            if (raw[key] is bool) _config[key] = raw[key] as bool;
          }
        }
        if (saved['layout_options'] is Map) {
          final returned = Map<String, dynamic>.from(
            saved['layout_options'] as Map,
          );
          _layoutOptions = {
            ..._defaultLayoutOptions(),
            ...returned,
            ..._layoutOptions,
          };
        }
      });
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('プロフィールを保存しました')));
    } catch (e) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  int get _visitedCount => widget.pins.where((raw) {
    final pin = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    return pin['status']?.toString() == 'VISITED';
  }).length;

  int get _wantCount => widget.pins.where((raw) {
    final pin = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    return pin['status']?.toString() == 'WANT_TO_GO';
  }).length;

  static const _wantSpotPrefsKey = 'profile_visible_want_spot_keys';

  List<Map<String, dynamic>> get _wantSpots => widget.pins
      .where((raw) {
        if (raw is! Map) return false;
        return raw['status']?.toString() == 'WANT_TO_GO';
      })
      .map((raw) => Map<String, dynamic>.from(raw as Map))
      .toList();

  String _wantSpotKey(Map<String, dynamic> spot) {
    final id = spot['id'] ?? spot['pin_id'];
    if (id != null) return id.toString();
    return '${spot['latitude'] ?? spot['lat']}:'
        '${spot['longitude'] ?? spot['lng']}:'
        '${_wantSpotName(spot)}';
  }

  String _wantSpotName(Map<String, dynamic> spot) =>
      (spot['name'] ??
              spot['title'] ??
              spot['location_name'] ??
              spot['place_name'] ??
              spot['address'] ??
              '名称未設定')
          .toString();

  List<String> get _visibleWantSpotNames => _wantSpots
      .where((spot) => _visibleWantSpotKeys.contains(_wantSpotKey(spot)))
      .map(_wantSpotName)
      .toList();

  int get _liveCount => _attendedLives.length;

  int get _oshiDays {
    DateTime? oldest;
    for (final oshi in widget.userOshis) {
      final date = DateTime.tryParse(oshi['started_at']?.toString() ?? '');
      if (date != null && (oldest == null || date.isBefore(oldest)))
        oldest = date;
    }
    return oldest == null ? 0 : DateTime.now().difference(oldest).inDays + 1;
  }

  String get _profileUrl =>
      'https://starwars-k.github.io/OshiMap/?profile=${(widget.me?['id'] as num?)?.toInt() ?? 0}';

  Future<Uint8List?> _capturePng() async {
    if (!mounted) return null;
    setState(() => _capturingCard = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final boundary = _cardKey.currentContext?.findRenderObject();
    Uint8List? bytes;
    if (boundary is RenderRepaintBoundary) {
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      bytes = byteData?.buffer.asUint8List();
    }
    if (mounted) setState(() => _capturingCard = false);
    return bytes;
  }

  void _downloadPng(Uint8List bytes) {
    final base64 = base64Encode(bytes);
    jsEval(
      '''
(function(){
  var bytes=atob("$base64"); var arr=new Uint8Array(bytes.length);
  for(var i=0;i<bytes.length;i++) arr[i]=bytes.charCodeAt(i);
  var blob=new Blob([arr],{type:"image/png"});
  var url=URL.createObjectURL(blob); var a=document.createElement("a");
  a.href=url; a.download="oshimap-profile.png"; document.body.appendChild(a); a.click();
  setTimeout(function(){URL.revokeObjectURL(url);a.remove();},1000);
})()
'''
          .toJS,
    );
  }

  Future<void> _share() async {
    final bytes = await _capturePng();
    if (bytes == null) return;
    final base64 = base64Encode(bytes);
    jsEval(
      '''
(async function(){
  if(navigator.share){
    var bytes=atob("$base64"); var arr=new Uint8Array(bytes.length);
    for(var i=0;i<bytes.length;i++) arr[i]=bytes.charCodeAt(i);
    var file=new File([arr],"oshimap-profile.png",{type:"image/png"});
    try{await navigator.share({title:"OshiMap プロフィール",text:"OshiMap プロフィール",url:${jsonEncode(_profileUrl)},files:[file]});}catch(e){}
  }
})()
'''
          .toJS,
    );
    await Clipboard.setData(ClipboardData(text: _profileUrl));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('プロフィールリンクをコピーしました')));
    }
  }

  Future<void> _showPngPreviewDialog() async {
    final bytes = await _capturePng();
    if (bytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('画像の生成に失敗しました')));
      }
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDarkMode
            ? const Color(0xFF131B31)
            : Colors.white,
        title: const Text('画像プレビュー'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
          child: SingleChildScrollView(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('閉じる'),
          ),
          FilledButton.icon(
            onPressed: () {
              _downloadPng(bytes);
              Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).clearSnackBars();
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('画像を保存しました')));
              }
            },
            icon: const Icon(Icons.download),
            label: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _showLayoutSheet() async {
    final labels = <String, String>{
      'show_username': 'ユーザー名',
      'show_groups': '推しグループ',
      'show_members': '推しメンバー',
      'show_visited_count': '投稿数',
      'show_want_count': '行きたいスポット',
      'show_live_count': 'ライブ数',
      'show_attended_lives': '参加したライブ一覧',
      'show_oshi_days': '推し歴',
      'show_favorite_songs': '好きな楽曲',
    };
    final draftConfig = Map<String, bool>.from(_config);
    final draftLayout = Map<String, dynamic>.from(_layoutOptions);
    draftLayout['section_order'] = List<String>.from(
      _layoutOptions['section_order'] as List? ??
          _defaultLayoutOptions()['section_order'] as List,
    )..remove('favorite_lives');
    final result =
        await Navigator.push<
          ({Map<String, bool> config, Map<String, dynamic> layout})
        >(
          context,
          MaterialPageRoute(
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setPageState) => Scaffold(
                appBar: AppBar(
                  title: const Text('レイアウト設定'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('キャンセル'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, (
                        config: draftConfig,
                        layout: draftLayout,
                      )),
                      child: const Text('保存'),
                    ),
                  ],
                ),
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final entry in labels.entries)
                          SwitchListTile(
                            title: Text(entry.value),
                            value: draftConfig[entry.key] ?? true,
                            onChanged: (value) => setPageState(
                              () => draftConfig[entry.key] = value,
                            ),
                          ),
                        const Divider(),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'フォーマット設定',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setPageState(() {
                                final defaults = _defaultLayoutOptions();
                                for (final key in [
                                  'card_theme',
                                  'song_format',
                                  'live_format',
                                  'stat_format',
                                  'card_aspect',
                                ]) {
                                  draftLayout[key] = defaults[key];
                                }
                              }),
                              child: const Text('Default'),
                            ),
                          ],
                        ),
                        for (final entry in <String, List<String>>{
                          'card_theme': ['notebook', 'polaroid', 'ticket'],
                          'song_format': ['polaroid_grid', 'cd_shelf', 'list'],
                          'live_format': ['ticket', 'stamp_list'],
                          'stat_format': ['stamp', 'label'],
                          'card_aspect': ['story', 'landscape', 'auto'],
                        }.entries)
                          Builder(
                            builder: (context) {
                              final selected = draftLayout[entry.key]
                                  ?.toString();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _profileLayoutLabels[entry.key] ??
                                        entry.key,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    _profileLayoutDescriptions[entry.key] ?? '',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  DropdownButtonFormField<String>(
                                    key: ValueKey(
                                      'layout:${entry.key}:'
                                      '${draftLayout[entry.key]}',
                                    ),
                                    initialValue: entry.value.contains(selected)
                                        ? selected
                                        : entry.value.first,
                                    items: entry.value
                                        .map(
                                          (v) => DropdownMenuItem(
                                            value: v,
                                            child: Text(
                                              _profileLayoutOptions[entry
                                                      .key]?[v] ??
                                                  v,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) => setPageState(
                                      () => draftLayout[entry.key] = v,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 4,
                                      bottom: 8,
                                    ),
                                    child: Text(
                                      _profileLayoutOptionDescriptions[entry
                                              .key]?[draftLayout[entry.key]
                                                  ?.toString() ??
                                              entry.value.first] ??
                                          '',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        const Divider(),
                        const Text(
                          'セクション表示順',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          '上下ボタンで表示順を変更できます',
                          style: TextStyle(fontSize: 12),
                        ),
                        ...List.generate(
                          (draftLayout['section_order'] as List).length,
                          (index) {
                            final key =
                                (draftLayout['section_order'] as List)[index]
                                    .toString();
                            return ListTile(
                              key: ValueKey(key),
                              dense: true,
                              leading: const Icon(Icons.drag_handle),
                              title: Text(_profileSectionLabels[key] ?? key),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: index == 0
                                        ? null
                                        : () => setPageState(() {
                                            final order = List<String>.from(
                                              draftLayout['section_order']
                                                  as List,
                                            );
                                            final item = order.removeAt(index);
                                            order.insert(index - 1, item);
                                            draftLayout['section_order'] =
                                                order;
                                          }),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    onPressed:
                                        index ==
                                            (draftLayout['section_order']
                                                        as List)
                                                    .length -
                                                1
                                        ? null
                                        : () => setPageState(() {
                                            final order = List<String>.from(
                                              draftLayout['section_order']
                                                  as List,
                                            );
                                            final item = order.removeAt(index);
                                            order.insert(index + 1, item);
                                            draftLayout['section_order'] =
                                                order;
                                          }),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    if (result == null) return;
    setState(() {
      _config = result.config;
      _layoutOptions = result.layout;
    });
    await _save();
  }

  Future<void> _showEditMenuSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_config['show_username'] ?? true)
              ListTile(
                leading: const Icon(Icons.person),
                title: const Text('ユーザー名編集'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenProfileEdit?.call();
                },
              ),
            ListTile(
              leading: const Icon(Icons.map),
              title: const Text('聖地マップ'),
              onTap: () {
                Navigator.pop(ctx);
                widget.onOpenMapTab?.call();
              },
            ),
            if ((_config['show_live_count'] ?? true) ||
                (_config['show_attended_lives'] ?? true))
              ListTile(
                leading: const Icon(Icons.confirmation_number),
                title: const Text('参加したライブを追加・編集'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAttendedLiveDialog();
                },
              ),
            if (_config['show_favorite_songs'] ?? true)
              ListTile(
                leading: const Icon(Icons.music_note),
                title: const Text('好きな楽曲を追加・編集'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSongDialog();
                },
              ),
            if (_config['show_members'] ?? true)
              ListTile(
                leading: const Icon(Icons.person_add_alt),
                title: const Text('推しメンバー追加・編集'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMemberSelectionPage();
                },
              ),
            ListTile(
              leading: const Icon(Icons.notes),
              title: const Text('自己紹介編集'),
              onTap: () {
                Navigator.pop(ctx);
                _showBioDialog();
              },
            ),
            if (_config['show_want_count'] ?? true)
              ListTile(
                leading: const Icon(Icons.place),
                title: const Text('行きたいスポット表示'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showWantSpotVisibilityDialog();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showWantSpotVisibilityDialog() async {
    final draft = Set<String>.from(_visibleWantSpotKeys);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('行きたいスポット表示'),
          content: SizedBox(
            width: 420,
            child: _wantSpots.isEmpty
                ? const Text('行きたいスポットはありません')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final spot in _wantSpots)
                        SwitchListTile(
                          title: Text(_wantSpotName(spot)),
                          value: draft.contains(_wantSpotKey(spot)),
                          onChanged: (value) => setDialogState(() {
                            final key = _wantSpotKey(spot);
                            if (value) {
                              draft.add(key);
                            } else {
                              draft.remove(key);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_wantSpotPrefsKey, draft.toList());
    if (mounted) setState(() => _visibleWantSpotKeys = draft);
  }

  Future<void> _showBioDialog() async {
    final controller = TextEditingController(text: _bio);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自己紹介編集'),
        content: TextField(
          controller: controller,
          maxLength: 200,
          maxLines: 4,
          decoration: const InputDecoration(hintText: '自己紹介を入力'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    setState(() => _bio = value);
    await _save();
  }

  Future<void> _showMemberSelectionPage() async {
    final activeOshi =
        widget.activeOshi ??
        (widget.userOshis.isEmpty ? null : widget.userOshis.first);
    if (activeOshi == null) return;
    final groupId = (activeOshi['group_id'] as num?)?.toInt() ?? 0;
    final groupName = activeOshi['group_name']?.toString() ?? '';
    final members = <String>{};
    members.addAll(_oshiGroupMemberCandidates[groupId] ?? const []);
    final activeMembers = activeOshi['members'];
    if (activeMembers is List) {
      for (final member in activeMembers) {
        final value = member is Map
            ? (member['name'] ?? member['member_name'])?.toString().trim()
            : member.toString().trim();
        if (value?.isNotEmpty == true) members.add(value!);
      }
    }
    for (final raw in widget.groups) {
      if (raw is! Map) continue;
      final group = Map<String, dynamic>.from(raw);
      final matches =
          group['id'] == groupId ||
          group['group_id'] == groupId ||
          group['name']?.toString() == groupName;
      if (!matches) continue;
      final rawMembers = group['members'];
      if (rawMembers is List) {
        for (final member in rawMembers) {
          final value = member is Map
              ? (member['name'] ?? member['member_name'])?.toString().trim()
              : member.toString().trim();
          if (value?.isNotEmpty == true) members.add(value!);
        }
      }
    }
    for (final oshi in widget.userOshis) {
      if ((oshi['group_id'] as num?)?.toInt() == groupId) {
        final member = oshi['member_name']?.toString().trim();
        if (member?.isNotEmpty == true) members.add(member!);
      }
    }
    final selected =
        _memberOverrides[groupId] ??
        activeOshi['member_name']?.toString() ??
        '';
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (ctx) => _MemberSelectionPage(
          groupName: groupName,
          members: members.toList()..sort(),
          initialMember: selected,
        ),
      ),
    );
    if (result == null) return;
    setState(() => _memberOverrides[groupId] = result);
  }

  Future<void> _showSongDialog() async {
    final activeOshi =
        widget.activeOshi ??
        (widget.userOshis.isEmpty ? null : widget.userOshis.first);
    final selected = await Navigator.push<List<dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => _AddFavoriteSongPage(
          api: widget.api,
          initialSongs: _songs,
          candidates: _songCandidates,
          groupId: (activeOshi?['group_id'] as num?)?.toInt() ?? 0,
          groupName: activeOshi?['group_name']?.toString() ?? '',
        ),
      ),
    );
    if (selected != null) {
      setState(() => _songs = selected);
      await _save();
    }
  }

  Future<void> _showAttendedLiveDialog() async {
    String normalizeLiveTitle(String title) =>
        title.replaceAll('“', '"').replaceAll('”', '"').trim();
    void addLiveTitle(List<String> titles, String title) {
      final normalizedTitle = normalizeLiveTitle(title);
      if (normalizedTitle.isEmpty ||
          titles.any(
            (existing) =>
                normalizeLiveTitle(existing) == normalizedTitle,
          )) {
        return;
      }
      titles.add(normalizedTitle);
    }
    String? findLiveTitle(List<String> titles, String title) {
      final normalizedTitle = normalizeLiveTitle(title);
      for (final existing in titles) {
        if (normalizeLiveTitle(existing) == normalizedTitle) return existing;
      }
      return null;
    }

    final activeOshi =
        widget.activeOshi ??
        (widget.userOshis.isEmpty ? null : widget.userOshis.first);
    final selectedGroupId = (activeOshi?['group_id'] as num?)?.toInt();
    final selectedGroupName = activeOshi?['group_name']?.toString() ?? '';
    final lives = _attendedLiveCandidates;
    var selectedTitle = '';
    var selectedDate = '';
    var selectedVenue = '';
    int? editingIndex;
    final draft = _attendedLives
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final liveTitles = <String>[];
    for (final raw in lives) {
      addLiveTitle(
        liveTitles,
        Map<String, dynamic>.from(raw as Map)['title']?.toString() ?? '',
      );
    }
    for (final raw in draft) {
      addLiveTitle(liveTitles, raw['title']?.toString() ?? '');
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final selectedLives = lives.where((raw) {
            final live = Map<String, dynamic>.from(raw as Map);
            return normalizeLiveTitle(live['title']?.toString() ?? '') ==
                normalizeLiveTitle(selectedTitle);
          }).toList();
          final schedules = <String, ({String date, String venue})>{};
          for (final raw in selectedLives) {
            final live = Map<String, dynamic>.from(raw as Map);
            final date = live['event_date']?.toString() ?? '';
            final venue =
                (live['venue'] ?? live['location_name'])?.toString() ?? '';
            if (date.isNotEmpty || venue.isNotEmpty) {
              schedules['$date|$venue'] = (date: date, venue: venue);
            }
            final dates = live['dates'];
            if (dates is List) {
              for (final rawDate in dates) {
                if (rawDate is! Map) continue;
                final scheduleDate = rawDate['event_date']?.toString() ?? '';
                final scheduleVenue =
                    (rawDate['venue'] ?? rawDate['location_name'])
                        ?.toString() ??
                    '';
                if (scheduleDate.isNotEmpty || scheduleVenue.isNotEmpty) {
                  schedules['$scheduleDate|$scheduleVenue'] = (
                    date: scheduleDate,
                    venue: scheduleVenue,
                  );
                }
              }
            }
          }
          for (final existing in draft.where(
            (item) =>
                normalizeLiveTitle(item['title']?.toString() ?? '') ==
                normalizeLiveTitle(selectedTitle),
          )) {
            final date = existing['event_date']?.toString() ?? '';
            final venue = existing['venue']?.toString() ?? '';
            if (date.isNotEmpty || venue.isNotEmpty) {
              schedules['$date|$venue'] = (date: date, venue: venue);
            }
          }
          final currentSchedule =
              selectedDate.isNotEmpty || selectedVenue.isNotEmpty
              ? '$selectedDate|$selectedVenue'
              : '';
          if (currentSchedule.isNotEmpty) {
            schedules[currentSchedule] = (
              date: selectedDate,
              venue: selectedVenue,
            );
          }
          return AlertDialog(
            title: const Text('参加したライブを追加・編集'),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.groups),
                      title: Text(selectedGroupName),
                      subtitle: const Text('現在の推しグループ'),
                    ),
                    if (draft.isNotEmpty) ...[
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '現在設定中のライブ情報',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      for (var index = 0; index < draft.length; index++)
                        ListTile(
                          dense: true,
                          title: Text(draft[index]['title']?.toString() ?? ''),
                          subtitle: Text(
                            '${draft[index]['event_date'] ?? ''} '
                            '${draft[index]['venue'] ?? ''}',
                          ),
                          onTap: () => setDialogState(() {
                            editingIndex = index;
                            selectedTitle = normalizeLiveTitle(
                              draft[index]['title']?.toString() ?? '',
                            );
                            selectedDate =
                                draft[index]['event_date']?.toString() ?? '';
                            selectedVenue =
                                draft[index]['venue']?.toString() ?? '';
                            addLiveTitle(liveTitles, selectedTitle);
                          }),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => setDialogState(() {
                              draft.removeAt(index);
                              if (editingIndex == index) editingIndex = null;
                            }),
                          ),
                        ),
                      const Divider(),
                    ],
                    DropdownButtonFormField<String>(
                      key: ValueKey(
                        'live-title:$selectedGroupId:$editingIndex',
                      ),
                      initialValue: selectedTitle.isEmpty
                          ? null
                          : findLiveTitle(liveTitles, selectedTitle),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '選択したライブタイトル',
                      ),
                      items: liveTitles
                          .map(
                            (title) => DropdownMenuItem(
                              value: title,
                              child: Text(title),
                            ),
                          )
                          .toList(),
                      onChanged: (title) => setDialogState(() {
                        selectedTitle = title ?? '';
                        selectedDate = '';
                        selectedVenue = '';
                      }),
                    ),
                    if (selectedTitle.isNotEmpty)
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'live-schedule:$selectedGroupId:$editingIndex:'
                          '$selectedTitle:$currentSchedule',
                        ),
                        initialValue: schedules.containsKey(currentSchedule)
                            ? currentSchedule
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '日程・会場'),
                        items: schedules.entries
                            .map(
                              (entry) => DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  '${entry.value.date} ${entry.value.venue}'
                                      .trim(),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setDialogState(() {
                          final schedule = schedules[value];
                          selectedDate = schedule?.date ?? '';
                          selectedVenue = schedule?.venue ?? '';
                        }),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed: () {
                  if (selectedTitle.trim().isEmpty ||
                      currentSchedule.isEmpty ||
                      (editingIndex == null && draft.length >= 100)) {
                    return;
                  }
                  final item = <String, dynamic>{
                    'group_id': selectedGroupId,
                    'group_name': selectedGroupName,
                    'title': normalizeLiveTitle(selectedTitle),
                    'event_date': selectedDate.trim(),
                    'venue': selectedVenue.trim(),
                  };
                  if (editingIndex == null) {
                    draft.add(item);
                  } else {
                    draft[editingIndex!] = item;
                  }
                  Navigator.pop(ctx);
                  setState(() => _attendedLives = draft);
                  _save();
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _profileCard({required bool readOnly, Map<String, dynamic>? public}) {
    final publicLayout = public?['layout_options'] is Map
        ? Map<String, dynamic>.from(public!['layout_options'] as Map)
        : (readOnly ? const <String, dynamic>{} : _layoutOptions);
    final publicAttended = public?['attended_lives'] is List
        ? List<dynamic>.from(public!['attended_lives'] as List)
        : _attendedLives;
    return OshiProfileCard(
      theme: readOnly && public?['theme_color'] != null
          ? hexToColor(public!['theme_color'].toString())
          : widget.themeColor,
      isDark: readOnly ? true : widget.isDarkMode,
      config: public?['display_config'] is Map
          ? Map<String, dynamic>.from(public!['display_config'] as Map)
          : Map<String, dynamic>.from(_config),
      layout: publicLayout,
      username:
          public?['username']?.toString() ??
          widget.me?['username']?.toString() ??
          '',
      bio: public?['bio']?.toString() ?? _bio,
      groups: public?['groups'] is List
          ? public!['groups'] as List
          : widget.userOshis.map((oshi) {
              final result = Map<String, dynamic>.from(oshi);
              final groupId = (result['group_id'] as num?)?.toInt();
              if (groupId != null && _memberOverrides[groupId] != null) {
                result['member_name'] = _memberOverrides[groupId];
              }
              return result;
            }).toList(),
      songs: public?['favorite_songs'] is List
          ? public!['favorite_songs'] as List
          : _songs,
      lives: public?['favorite_lives'] is List
          ? public!['favorite_lives'] as List
          : _lives,
      attendedLives: publicAttended,
      visited: (public?['visited_count'] as num?)?.toInt() ?? _visitedCount,
      wants: (public?['want_count'] as num?)?.toInt() ?? _wantCount,
      wantSpotNames: public?['want_spot_names'] is List
          ? List<String>.from(public!['want_spot_names'] as List)
          : _visibleWantSpotNames,
      liveCount: (public?['live_count'] as num?)?.toInt() ?? _liveCount,
      oshiDays: (public?['oshi_days'] as num?)?.toInt() ?? _oshiDays,
      readOnly: readOnly,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      child: Center(
        child: Column(
          children: [
            RepaintBoundary(
              key: _cardKey,
              child: _profileCard(readOnly: false),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _showLayoutSheet,
                    icon: const Icon(Icons.tune),
                    label: const Text('カスタマイズ'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _showEditMenuSheet,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('編集メニュー'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _capturingCard ? null : _share,
                    icon: const Icon(Icons.share),
                    label: const Text('共有'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _capturingCard ? null : _showPngPreviewDialog,
                    icon: const Icon(Icons.download),
                    label: const Text('画像を保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PublicProfileScreen extends StatefulWidget {
  final ApiClient api;
  final int userId;

  const PublicProfileScreen({
    super.key,
    required this.api,
    required this.userId,
  });

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  JsonMap? _data;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _data = await widget.api.getPublicProfile(widget.userId);
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_error.isNotEmpty) return Scaffold(body: Center(child: Text(_error)));
    if (_data == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final theme = hexToColor(_data!['theme_color']?.toString() ?? '#EC4899');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final config = _data!['display_config'] is Map
        ? Map<String, dynamic>.from(_data!['display_config'] as Map)
        : <String, dynamic>{};
    final layout = _data!['layout_options'] is Map
        ? Map<String, dynamic>.from(_data!['layout_options'] as Map)
        : <String, dynamic>{};
    final groups = _data!['groups'] is List
        ? _data!['groups'] as List
        : <dynamic>[];
    final songs = _data!['favorite_songs'] is List
        ? _data!['favorite_songs'] as List
        : <dynamic>[];
    final lives = _data!['favorite_lives'] is List
        ? _data!['favorite_lives'] as List
        : <dynamic>[];
    final attendedLives = _data!['attended_lives'] is List
        ? _data!['attended_lives'] as List
        : <dynamic>[];
    return Scaffold(
      appBar: AppBar(title: const Text('推しマップ プロフィール')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: OshiProfileCard(
            theme: theme,
            isDark: isDark,
            config: config,
            layout: layout,
            username: _data!['username']?.toString() ?? '',
            bio: _data!['bio']?.toString() ?? '',
            groups: groups,
            songs: songs,
            lives: lives,
            attendedLives: attendedLives,
            visited: (_data!['visited_count'] as num?)?.toInt() ?? 0,
            wants: (_data!['want_count'] as num?)?.toInt() ?? 0,
            wantSpotNames: _data!['want_spot_names'] is List
                ? List<String>.from(_data!['want_spot_names'] as List)
                : const [],
            liveCount: (_data!['live_count'] as num?)?.toInt() ?? 0,
            oshiDays: (_data!['oshi_days'] as num?)?.toInt() ?? 0,
            readOnly: true,
          ),
        ),
      ),
    );
  }
}
