import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:js_interop';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'main.dart' show hexToColor;

@JS('eval')
external JSAny jsEval(JSString code);

class ProfileTab extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final bool isDarkMode;
  final JsonMap? me;
  final List<JsonMap> userOshis;
  final List<dynamic> pins;
  final List<JsonMap> liveCounters;
  final List<dynamic> groups;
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
    this.onOpenProfileEdit,
    this.onOpenOshiSettings,
    this.onOpenMapTab,
  });

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final GlobalKey _cardKey = GlobalKey();
  Map<String, bool> _config = _defaultConfig();
  List<dynamic> _songs = [];
  List<dynamic> _lives = [];
  List<dynamic> _attendedLives = [];
  List<dynamic> _songCandidates = [];
  String _bio = '';
  bool _loading = true;
  Map<String, dynamic> _layoutOptions = _defaultLayoutOptions();
  bool _capturingCard = false;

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
      for (final oshi in widget.userOshis) {
        final groupName = oshi['group_name']?.toString() ?? '';
        if (groupName.isEmpty) continue;
        final results = await widget.api.searchMusic(groupName);
        for (final raw in results) {
          final song = Map<String, dynamic>.from(raw as Map);
          final id = song['track_id']?.toString() ?? '';
          if (id.isNotEmpty && seen.add(id)) candidateSongs.add(song);
        }
      }
      _songCandidates = candidateSongs;
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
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
      'show_visited_count': '訪問済みスポット',
      'show_want_count': '行きたいスポット',
      'show_live_count': 'ライブ数',
      'show_attended_lives': '参加したライブ一覧',
      'show_oshi_days': '推し歴',
      'show_favorite_songs': '好きな楽曲',
      'show_favorite_lives': '好きなライブ',
    };
    final draftConfig = Map<String, bool>.from(_config);
    final draftLayout = Map<String, dynamic>.from(_layoutOptions);
    draftLayout['section_order'] = List<String>.from(
      _layoutOptions['section_order'] as List? ??
          _defaultLayoutOptions()['section_order'] as List,
    );
    final bioController = TextEditingController(text: _bio);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'レイアウト設定',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                for (final entry in labels.entries)
                  SwitchListTile(
                    title: Text(entry.value),
                    value: draftConfig[entry.key] ?? true,
                    onChanged: (value) =>
                        setSheetState(() => draftConfig[entry.key] = value),
                  ),
                for (final entry in <String, List<String>>{
                  'card_theme': ['notebook', 'polaroid', 'ticket'],
                  'song_format': ['polaroid_grid', 'cd_shelf', 'list'],
                  'live_format': ['ticket', 'stamp_list'],
                  'stat_format': ['stamp', 'label'],
                  'card_aspect': ['story', 'auto'],
                }.entries)
                  DropdownButtonFormField<String>(
                    initialValue: draftLayout[entry.key]?.toString(),
                    decoration: InputDecoration(labelText: entry.key),
                    items: entry.value
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) =>
                        setSheetState(() => draftLayout[entry.key] = v),
                  ),
                const Divider(),
                ...List.generate(
                  (draftLayout['section_order'] as List).length,
                  (index) {
                    final key = (draftLayout['section_order'] as List)[index]
                        .toString();
                    return ListTile(
                      key: ValueKey(key),
                      dense: true,
                      leading: const Icon(Icons.drag_handle),
                      title: Text(key),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: index == 0
                                ? null
                                : () => setSheetState(() {
                                    final order = List<String>.from(
                                      draftLayout['section_order'] as List,
                                    );
                                    final item = order.removeAt(index);
                                    order.insert(index - 1, item);
                                    draftLayout['section_order'] = order;
                                  }),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            onPressed: index == 5
                                ? null
                                : () => setSheetState(() {
                                    final order = List<String>.from(
                                      draftLayout['section_order'] as List,
                                    );
                                    final item = order.removeAt(index);
                                    order.insert(index + 1, item);
                                    draftLayout['section_order'] = order;
                                  }),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                TextField(
                  controller: bioController,
                  maxLength: 200,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '自己紹介'),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('キャンセル'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        setState(() {
                          _config = draftConfig;
                          _layoutOptions = draftLayout;
                          _bio = bioController.text;
                        });
                        await _save();
                      },
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    bioController.dispose();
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
            if ((_config['show_groups'] ?? true) ||
                (_config['show_members'] ?? true))
              ListTile(
                leading: const Icon(Icons.favorite),
                title: const Text('推し設定'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenOshiSettings?.call();
                },
              ),
            if (_config['show_oshi_days'] ?? true)
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: const Text('推し歴設定'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenOshiSettings?.call();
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
                title: const Text('参加したライブを追加'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAttendedLiveDialog();
                },
              ),
            if (_config['show_favorite_songs'] ?? true)
              ListTile(
                leading: const Icon(Icons.music_note),
                title: const Text('好きな楽曲を追加'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSongDialog();
                },
              ),
            if (_config['show_favorite_lives'] ?? true)
              ListTile(
                leading: const Icon(Icons.event),
                title: const Text('好きなライブを追加'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showLiveDialog();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSongDialog() async {
    final queryController = TextEditingController();
    final draftSongs = _songs
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    List<dynamic> results = [];
    Timer? debounce;
    int requestSeq = 0;
    bool searching = false;
    String lastQuery = '';
    String? searchError;
    bool dialogOpen = true;

    Future<void> runSearch(
      String raw,
      StateSetter setDialogState, {
      bool immediate = false,
    }) async {
      debounce?.cancel();
      final q = raw.trim();
      if (q.isEmpty) {
        requestSeq++;
        lastQuery = '';
        results = [];
        searching = false;
        searchError = null;
        if (dialogOpen) setDialogState(() {});
        return;
      }

      void fire() {
        Future<void>(() async {
          final seq = ++requestSeq;
          lastQuery = q;
          searching = true;
          searchError = null;
          if (dialogOpen) setDialogState(() {});
          try {
            final fetched = await widget.api.searchMusic(q);
            if (!dialogOpen || seq != requestSeq) return;
            results = fetched;
            searching = false;
            setDialogState(() {});
          } catch (_) {
            if (!dialogOpen || seq != requestSeq) return;
            results = [];
            searching = false;
            searchError = '楽曲の検索に失敗しました';
            setDialogState(() {});
          }
        });
      }

      if (immediate) {
        fire();
      } else {
        debounce = Timer(const Duration(milliseconds: 250), fire);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('好きな楽曲を追加'),
          content: SizedBox(
            width: 500,
            height: 480,
            child: Column(
              children: [
                TextField(
                  controller: queryController,
                  decoration: InputDecoration(
                    hintText: '曲名・アーティスト名で検索（1文字から候補表示）',
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (queryController.text.isNotEmpty)
                          IconButton(
                            tooltip: 'クリア',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              queryController.clear();
                              runSearch('', setDialogState, immediate: true);
                            },
                          ),
                        IconButton(
                          tooltip: '検索',
                          icon: const Icon(Icons.search),
                          onPressed: () => runSearch(
                            queryController.text,
                            setDialogState,
                            immediate: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  onChanged: (q) => runSearch(q, setDialogState),
                  onSubmitted: (q) =>
                      runSearch(q, setDialogState, immediate: true),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (searching)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: LinearProgressIndicator(),
                        ),
                      if (lastQuery.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.only(top: 8, bottom: 4),
                          child: Text(
                            '検索結果',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (searchError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(searchError!),
                          )
                        else if (!searching && results.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text('「$lastQuery」に一致する楽曲が見つかりません'),
                          )
                        else
                          ...results.map((raw) {
                            final song = Map<String, dynamic>.from(raw as Map);
                            final id = song['track_id']?.toString() ?? '';
                            final exists = draftSongs.any(
                              (raw) =>
                                  Map<String, dynamic>.from(
                                    raw as Map,
                                  )['track_id'].toString() ==
                                  id,
                            );
                            final artworkUrl =
                                song['artwork_url']?.toString() ?? '';
                            return ListTile(
                              leading: artworkUrl.isNotEmpty
                                  ? Image.network(
                                      artworkUrl,
                                      width: 48,
                                      height: 48,
                                      errorBuilder: (_, __, ___) =>
                                          const Icon(Icons.music_note),
                                    )
                                  : null,
                              title: Text(song['title']?.toString() ?? ''),
                              subtitle: Text(song['artist']?.toString() ?? ''),
                              trailing: IconButton(
                                icon: Icon(
                                  exists
                                      ? Icons.remove_circle
                                      : Icons.add_circle,
                                ),
                                onPressed: () {
                                  if (exists) {
                                    draftSongs.removeWhere(
                                      (raw) =>
                                          Map<String, dynamic>.from(
                                            raw as Map,
                                          )['track_id'].toString() ==
                                          id,
                                    );
                                  } else if (draftSongs.length < 20) {
                                    draftSongs.add(song);
                                  }
                                  setDialogState(() {});
                                },
                              ),
                            );
                          }),
                      ],
                      if (_songCandidates.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 8, bottom: 4),
                          child: Text(
                            '推しグループの候補',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ..._songCandidates.map((raw) {
                        final song = Map<String, dynamic>.from(raw as Map);
                        final id = song['track_id']?.toString() ?? '';
                        final exists = draftSongs.any(
                          (item) =>
                              Map<String, dynamic>.from(
                                item as Map,
                              )['track_id'].toString() ==
                              id,
                        );
                        return CheckboxListTile(
                          value: exists,
                          contentPadding: EdgeInsets.zero,
                          title: Text(song['title']?.toString() ?? ''),
                          subtitle: Text(song['artist']?.toString() ?? ''),
                          onChanged: (_) {
                            if (exists) {
                              draftSongs.removeWhere(
                                (item) =>
                                    Map<String, dynamic>.from(
                                      item as Map,
                                    )['track_id'].toString() ==
                                    id,
                              );
                            } else if (draftSongs.length < 20) {
                              draftSongs.add(song);
                            }
                            setDialogState(() {});
                          },
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                setState(() => _songs = draftSongs);
                await _save();
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    dialogOpen = false;
    debounce?.cancel();
    queryController.dispose();
  }

  Future<void> _showAttendedLiveDialog() async {
    int? selectedGroupId;
    String query = '';
    List<dynamic> lives = [];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('参加したライブを追加'),
          content: SizedBox(
            width: 500,
            height: 520,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(labelText: 'グループを検索'),
                  onChanged: (value) => setDialogState(() => query = value),
                ),
                Expanded(
                  flex: 2,
                  child: ListView(
                    children: widget.groups
                        .where((raw) {
                          final group = Map<String, dynamic>.from(raw as Map);
                          final name = group['name']?.toString() ?? '';
                          final id = (group['id'] as num?)?.toInt();
                          final isOwnOshi = widget.userOshis.any(
                            (oshi) => (oshi['group_id'] as num?)?.toInt() == id,
                          );
                          return isOwnOshi &&
                              (query.isEmpty || name.contains(query));
                        })
                        .map((raw) {
                          final group = Map<String, dynamic>.from(raw as Map);
                          final id = (group['id'] as num?)?.toInt();
                          return ListTile(
                            selected: selectedGroupId == id,
                            title: Text(group['name']?.toString() ?? ''),
                            onTap: id == null
                                ? null
                                : () async {
                                    selectedGroupId = id;
                                    final data = await widget.api
                                        .fetchOshipedia(id);
                                    lives = data['lives'] is List
                                        ? List<dynamic>.from(
                                            data['lives'] as List,
                                          )
                                        : [];
                                    setDialogState(() {});
                                  },
                          );
                        })
                        .toList(),
                  ),
                ),
                const Divider(),
                Expanded(
                  flex: 3,
                  child: ListView(
                    children: lives.map((raw) {
                      final live = Map<String, dynamic>.from(raw as Map);
                      final key =
                          '${live['id']}-${live['title']}-${live['event_date']}';
                      final exists = _attendedLives.any((raw) {
                        final item = Map<String, dynamic>.from(raw as Map);
                        return '${item['id']}-${item['title']}-${item['event_date']}' ==
                            key;
                      });
                      return ListTile(
                        title: Text(live['title']?.toString() ?? ''),
                        subtitle: Text(
                          '${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            exists ? Icons.remove_circle : Icons.add_circle,
                          ),
                          onPressed: () {
                            setState(() {
                              if (exists) {
                                _attendedLives.removeWhere((raw) {
                                  final item = Map<String, dynamic>.from(
                                    raw as Map,
                                  );
                                  return '${item['id']}-${item['title']}-${item['event_date']}' ==
                                      key;
                                });
                              } else if (_attendedLives.length < 100) {
                                live['group_name'] =
                                    widget.groups.firstWhere(
                                      (raw) =>
                                          (Map<String, dynamic>.from(
                                                    raw as Map,
                                                  )['id']
                                                  as num?)
                                              ?.toInt() ==
                                          selectedGroupId,
                                      orElse: () => <String, dynamic>{},
                                    )['name'] ??
                                    '';
                                _attendedLives.add(live);
                              }
                            });
                            setDialogState(() {});
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _save();
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLiveDialog() async {
    int? selectedGroupId;
    String query = '';
    List<dynamic> lives = [];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('好きなライブを追加'),
          content: SizedBox(
            width: 500,
            height: 520,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(labelText: 'グループを検索'),
                  onChanged: (value) => setDialogState(() => query = value),
                ),
                Expanded(
                  flex: 2,
                  child: ListView(
                    children: widget.groups
                        .where((raw) {
                          final group = Map<String, dynamic>.from(raw as Map);
                          final name = group['name']?.toString() ?? '';
                          final id = (group['id'] as num?)?.toInt();
                          final isOwnOshi = widget.userOshis.any(
                            (oshi) => (oshi['group_id'] as num?)?.toInt() == id,
                          );
                          return isOwnOshi &&
                              (query.isEmpty || name.contains(query));
                        })
                        .map((raw) {
                          final group = Map<String, dynamic>.from(raw as Map);
                          final id = (group['id'] as num?)?.toInt();
                          return ListTile(
                            selected: selectedGroupId == id,
                            title: Text(group['name']?.toString() ?? ''),
                            onTap: id == null
                                ? null
                                : () async {
                                    selectedGroupId = id;
                                    final data = await widget.api
                                        .fetchOshipedia(id);
                                    lives = data['lives'] is List
                                        ? List<dynamic>.from(
                                            data['lives'] as List,
                                          )
                                        : [];
                                    setDialogState(() {});
                                  },
                          );
                        })
                        .toList(),
                  ),
                ),
                const Divider(),
                Expanded(
                  flex: 3,
                  child: ListView(
                    children: lives.map((raw) {
                      final live = Map<String, dynamic>.from(raw as Map);
                      final key =
                          '${live['id']}-${live['title']}-${live['event_date']}';
                      final exists = _lives.any((raw) {
                        final item = Map<String, dynamic>.from(raw as Map);
                        return '${item['id']}-${item['title']}-${item['event_date']}' ==
                            key;
                      });
                      return ListTile(
                        title: Text(live['title']?.toString() ?? ''),
                        subtitle: Text(
                          '${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            exists ? Icons.remove_circle : Icons.add_circle,
                          ),
                          onPressed: () {
                            setState(() {
                              if (exists) {
                                _lives.removeWhere((raw) {
                                  final item = Map<String, dynamic>.from(
                                    raw as Map,
                                  );
                                  return '${item['id']}-${item['title']}-${item['event_date']}' ==
                                      key;
                                });
                              } else if (_lives.length < 20) {
                                live['group_name'] =
                                    widget.groups.firstWhere(
                                      (raw) =>
                                          (Map<String, dynamic>.from(
                                                    raw as Map,
                                                  )['id']
                                                  as num?)
                                              ?.toInt() ==
                                          selectedGroupId,
                                      orElse: () => <String, dynamic>{},
                                    )['name'] ??
                                    '';
                                _lives.add(live);
                              }
                            });
                            setDialogState(() {});
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _save();
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileCard({required bool readOnly, Map<String, dynamic>? public}) {
    final config = public?['display_config'] is Map
        ? Map<String, dynamic>.from(public!['display_config'] as Map)
        : Map<String, dynamic>.from(_config);
    bool show(String key) => config[key] != true ? false : true;
    final username =
        public?['username']?.toString() ??
        widget.me?['username']?.toString() ??
        '';
    final bio = public?['bio']?.toString() ?? _bio;
    final theme = readOnly && public?['theme_color'] != null
        ? hexToColor(public!['theme_color'].toString())
        : widget.themeColor;
    final oshiDays = public?['oshi_days'] as num?;
    final visited = public?['visited_count'] as num?;
    final wants = public?['want_count'] as num?;
    final liveCount = public?['live_count'] as num?;
    final osis = public?['groups'] is List
        ? public!['groups'] as List
        : widget.userOshis;
    final songs = public?['favorite_songs'] is List
        ? public!['favorite_songs'] as List
        : _songs;
    final lives = public?['favorite_lives'] is List
        ? public!['favorite_lives'] as List
        : _lives;
    final attendedLives = public?['attended_lives'] is List
        ? public!['attended_lives'] as List
        : _attendedLives;
    final isDark = readOnly ? true : widget.isDarkMode;
    return RepaintBoundary(
      key: readOnly ? null : _cardKey,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [theme, theme.withValues(alpha: 0.75)],
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF111827) : Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!readOnly && !_capturingCard)
                Align(
                  alignment: Alignment.topRight,
                  child: Wrap(
                    spacing: 2,
                    children: [
                      IconButton(
                        tooltip: 'シェア',
                        visualDensity: VisualDensity.compact,
                        onPressed: _share,
                        icon: const Icon(Icons.share),
                      ),
                      IconButton(
                        tooltip: 'PNG保存',
                        visualDensity: VisualDensity.compact,
                        onPressed: _showPngPreviewDialog,
                        icon: const Icon(Icons.download),
                      ),
                      IconButton(
                        tooltip: 'リンクコピー',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: _profileUrl),
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('リンクをコピーしました')),
                            );
                          }
                        },
                        icon: const Icon(Icons.link),
                      ),
                    ],
                  ),
                ),
              if (show('show_username'))
                Text(
                  username,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              if (bio.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  bio,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF475569),
                  ),
                ),
              ],
              if (show('show_groups') || show('show_members')) ...[
                const SizedBox(height: 14),
                ...osis.take(12).map((raw) {
                  final oshi = Map<String, dynamic>.from(raw as Map);
                  final group = oshi['group_name']?.toString() ?? '';
                  final member = oshi['member_name']?.toString() ?? '';
                  if (!show('show_groups') && !show('show_members'))
                    return const SizedBox.shrink();
                  final text = show('show_groups')
                      ? (show('show_members') && member.isNotEmpty
                            ? '$group / $member'
                            : group)
                      : member;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      text,
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  );
                }),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (show('show_visited_count'))
                    Chip(
                      label: Text('訪問 ${visited?.toInt() ?? _visitedCount}'),
                    ),
                  if (show('show_want_count'))
                    Chip(label: Text('行きたい ${wants?.toInt() ?? _wantCount}')),
                  if (show('show_live_count'))
                    Chip(
                      label: Text('ライブ ${(liveCount?.toInt() ?? _liveCount)}'),
                    ),
                  if (show('show_oshi_days'))
                    Chip(
                      label: Text('推し歴 ${(oshiDays?.toInt() ?? _oshiDays)}日'),
                    ),
                ],
              ),
              if (show('show_favorite_songs') && songs.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '好きな楽曲',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                ...songs.take(20).map((raw) {
                  final song = Map<String, dynamic>.from(raw as Map);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: song['artwork_url']?.toString().isNotEmpty == true
                        ? Image.network(
                            song['artwork_url'].toString(),
                            width: 44,
                            height: 44,
                          )
                        : null,
                    title: Text(
                      song['title']?.toString() ?? '',
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    subtitle: Text(
                      song['artist']?.toString() ?? '',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF475569),
                      ),
                    ),
                  );
                }),
              ],
              if (show('show_favorite_lives') && lives.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '好きなライブ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                ...lives.take(20).map((raw) {
                  final live = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${live['group_name'] ?? ''} / ${live['title'] ?? ''}  ${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  );
                }),
              ],
              if (show('show_attended_lives') && attendedLives.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  '参加したライブ',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                ...attendedLives.take(100).map((raw) {
                  final live = Map<String, dynamic>.from(raw as Map);
                  return Text(
                    '${live['group_name'] ?? ''} / ${live['title'] ?? ''}  ${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                  );
                }),
              ],
              if (show('show_attended_lives') && attendedLives.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '参加したライブ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                ...attendedLives.take(100).map((raw) {
                  final live = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${live['group_name'] ?? ''} / ${live['title'] ?? ''}  ${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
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
            _profileCard(readOnly: false),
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
    bool show(String key) => config[key] == true;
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
      appBar: AppBar(title: const Text('OshiMap プロフィール')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 620),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [theme, theme.withValues(alpha: 0.75)],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF111827) : Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (show('show_username'))
                    Text(
                      _data!['username']?.toString() ?? '',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  if ((_data!['bio']?.toString() ?? '').isNotEmpty)
                    Text(_data!['bio'].toString()),
                  if (show('show_groups') || show('show_members'))
                    ...groups.take(12).map((raw) {
                      final oshi = Map<String, dynamic>.from(raw as Map);
                      final member = oshi['member_name']?.toString() ?? '';
                      final group = oshi['group_name']?.toString() ?? '';
                      final text = show('show_groups')
                          ? (show('show_members') && member.isNotEmpty
                                ? '$group / $member'
                                : group)
                          : member;
                      return Text(text);
                    }),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (show('show_visited_count'))
                        Chip(label: Text('訪問 ${_data!['visited_count'] ?? 0}')),
                      if (show('show_want_count'))
                        Chip(label: Text('行きたい ${_data!['want_count'] ?? 0}')),
                      if (show('show_live_count'))
                        Chip(label: Text('ライブ ${_data!['live_count'] ?? 0}')),
                      if (show('show_oshi_days'))
                        Chip(label: Text('推し歴 ${_data!['oshi_days'] ?? 0}日')),
                    ],
                  ),
                  if (show('show_favorite_songs') && songs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      '好きな楽曲',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    ...songs.map((raw) {
                      final song = Map<String, dynamic>.from(raw as Map);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading:
                            song['artwork_url']?.toString().isNotEmpty == true
                            ? Image.network(
                                song['artwork_url'].toString(),
                                width: 44,
                                height: 44,
                              )
                            : null,
                        title: Text(song['title']?.toString() ?? ''),
                        subtitle: Text(song['artist']?.toString() ?? ''),
                      );
                    }),
                  ],
                  if (show('show_favorite_lives') && lives.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      '好きなライブ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    ...lives.map((raw) {
                      final live = Map<String, dynamic>.from(raw as Map);
                      return Text(
                        '${live['group_name'] ?? ''} / ${live['title'] ?? ''} ${live['event_date'] ?? ''} ${live['venue'] ?? live['location_name'] ?? ''}',
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
