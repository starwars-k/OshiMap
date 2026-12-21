// ignore_for_file: curly_braces_in_flow_control_structures, deprecated_member_use, unnecessary_brace_in_string_interps, unnecessary_underscores, use_null_aware_elements, sized_box_for_whitespace

import 'dart:convert';
import 'dart:js_interop';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import 'api_client.dart';
import 'globe_map_widget.dart';

typedef MapSpotJump = void Function(double lat, double lng);
typedef SpotsUpdated = Future<void> Function();

class OshipediaScreen extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final bool isDarkMode;
  final int? groupId;
  final List<dynamic> groups;
  final List<dynamic> userOshis;
  final ValueChanged<int>? onSelectGroup;
  final MapSpotJump? onJumpToMapSpot;
  final SpotsUpdated? onSpotsUpdated;
  final VoidCallback? onOpenSettings;

  const OshipediaScreen({
    super.key,
    required this.api,
    required this.themeColor,
    required this.isDarkMode,
    this.groupId,
    this.groups = const [],
    this.userOshis = const [],
    this.onSelectGroup,
    this.onJumpToMapSpot,
    this.onSpotsUpdated,
    this.onOpenSettings,
  });

  @override
  State<OshipediaScreen> createState() => _OshipediaScreenState();
}

class _OshipediaScreenState extends State<OshipediaScreen> {
  final ScrollController _scroll = ScrollController();
  final ScrollController _groupSearchScrollCtrl = ScrollController();
  final Map<String, GlobalKey> _keys = {};
  int? _currentGroupId;
  final TextEditingController _groupSearchCtrl = TextEditingController();
  final FocusNode _groupSearchFocusNode = FocusNode();
  String _groupSearchQuery = '';
  bool _isGroupSearchOpen = false;
  JsonMap? _data;
  bool _loading = false;
  String? _error;
  String? _userId;

  List<int> get _selectedGroupIds {
    final ids = <int>{};
    for (final entry in widget.userOshis) {
      if (entry is Map) {
        final id = (entry['group_id'] as num?)?.toInt();
        if (id != null && id > 0) ids.add(id);
      }
    }
    return ids.toList()..sort();
  }

  bool _isSelectedGroup(int? id) =>
      id != null && _selectedGroupIds.contains(id);

  @override
  void initState() {
    super.initState();
    _currentGroupId = _isSelectedGroup(widget.groupId)
        ? widget.groupId
        : (_selectedGroupIds.isEmpty ? null : _selectedGroupIds.first);
    _groupSearchFocusNode.addListener(_onGroupSearchFocusChanged);
    _load();
  }

  void _onGroupSearchFocusChanged() {
    if (_groupSearchFocusNode.hasFocus && !_isGroupSearchOpen && mounted) {
      setState(() => _isGroupSearchOpen = true);
    }
  }

  @override
  void didUpdateWidget(OshipediaScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId ||
        oldWidget.userOshis != widget.userOshis) {
      _currentGroupId = _isSelectedGroup(widget.groupId)
          ? widget.groupId
          : (_selectedGroupIds.isEmpty ? null : _selectedGroupIds.first);
      _load();
    }
  }

  @override
  void dispose() {
    _groupSearchFocusNode.removeListener(_onGroupSearchFocusChanged);
    _groupSearchFocusNode.dispose();
    _scroll.dispose();
    _groupSearchScrollCtrl.dispose();
    _groupSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_isSelectedGroup(_currentGroupId)) {
      setState(() {
        _data = null;
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groupId = _currentGroupId!;
      await _loadUserId();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_selectedKey, jsonEncode(_selectedGroupIds));
      final official = await widget.api.fetchOshipedia(groupId);
      final personal = await _readPersonal(groupId);
      final data = personal ?? _copyJson(official);
      if (!mounted) return;
      setState(() {
        _data = _currentGroupId == groupId ? data : null;
        _loading = false;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          _error = e.toString();
          _loading = false;
        });
    }
  }

  Map<String, dynamic> _copyJson(Map<String, dynamic> value) =>
      (jsonDecode(jsonEncode(value)) as Map).cast<String, dynamic>();

  Future<void> _loadUserId() async {
    if (_userId != null && _userId!.isNotEmpty) return;
    for (final entry in widget.userOshis) {
      if (entry is Map && entry['user_id'] != null) {
        _userId = entry['user_id'].toString();
        return;
      }
    }
    final token = await widget.api.getToken();
    if (token == null || token.isEmpty) {
      _userId = 'anonymous';
      return;
    }
    try {
      final payload = token.split('.')[1];
      final normalized = base64Url.normalize(payload);
      final map = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (map is Map) {
        _userId = (map['user_id'] ?? map['sub'] ?? map['id'] ?? 'anonymous')
            .toString();
        return;
      }
    } on FormatException {
      // The authenticated API still determines access; storage gets an isolated key.
    }
    _userId = 'anonymous';
  }

  String _personalKey(int groupId) =>
      'oshipedia_personal_v1:${_userId ?? 'anonymous'}:$groupId';

  String get _selectedKey =>
      'oshipedia_selected_ids_v1:${_userId ?? 'anonymous'}';

  Future<Map<String, dynamic>?> _readPersonal(int groupId) async {
    if (!_isSelectedGroup(groupId)) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_personalKey(groupId));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      await prefs.remove(_personalKey(groupId));
    }
    return null;
  }

  Future<void> _savePersonal() async {
    final groupId = _currentGroupId;
    if (_data == null || !_isSelectedGroup(groupId)) return;
    await _loadUserId();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_personalKey(groupId!), jsonEncode(_data));
    await prefs.setString(_selectedKey, jsonEncode(_selectedGroupIds));
    if (mounted) setState(() {});
  }

  void _replaceRecord(
    String key,
    Map<String, dynamic>? current,
    Map<String, dynamic> value,
  ) {
    final records = List<dynamic>.from(_data?[key] as List? ?? const []);
    final index = current == null
        ? -1
        : records.indexWhere(
            (item) =>
                item is Map &&
                item['id']?.toString() == current['id']?.toString(),
          );
    final record = Map<String, dynamic>.from(value);
    if (index >= 0) {
      record['id'] = current!['id'];
      records[index] = record;
    } else {
      record['id'] = 'local-${DateTime.now().microsecondsSinceEpoch}';
      records.add(record);
    }
    _data = {...?_data, key: records};
  }

  Future<void> _deleteRecord(String key, Map<String, dynamic> record) async {
    final records = List<dynamic>.from(_data?[key] as List? ?? const [])
      ..removeWhere(
        (item) =>
            item is Map && item['id']?.toString() == record['id']?.toString(),
      );
    _data = {...?_data, key: records};
    await _savePersonal();
  }

  Future<void> _exportBundle() async {
    if (_selectedGroupIds.isEmpty) return;
    await _loadUserId();
    final groups = <Map<String, dynamic>>[];
    try {
      for (final id in _selectedGroupIds) {
        final stored = await _readPersonal(id);
        final data = stored ?? await widget.api.fetchOshipedia(id);
        groups.add({'group_id': id, 'data': data});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('エクスポートに失敗しました: $e')));
      }
      return;
    }
    final json = jsonEncode({
      'schema_version': 2,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'selected_group_ids': _selectedGroupIds,
      'groups': groups,
    });
    final blob = web.Blob(
      [json.toJS].toJS,
      web.BlobPropertyBag(type: 'application/json;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = 'oshipedia_personal_bundle.json';
    anchor.click();
    web.URL.revokeObjectURL(url);
  }

  Future<void> _importBundle() async {
    await _loadUserId();
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final file = picked?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;
    if (bytes.length > 2 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('インポートできるJSONは2MB以下です')));
      }
      return;
    }
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map)
        throw const FormatException('root must be an object');
      final version = (decoded['schema_version'] as num?)?.toInt();
      final restored = <int, Map<String, dynamic>>{};
      if (version == 2) {
        final ids = (decoded['selected_group_ids'] as List? ?? const [])
            .map((value) => (value as num?)?.toInt())
            .whereType<int>()
            .toSet();
        for (final raw in decoded['groups'] as List? ?? const []) {
          if (raw is! Map) continue;
          final id = (raw['group_id'] as num?)?.toInt();
          final data = raw['data'];
          if (id != null &&
              ids.contains(id) &&
              _isSelectedGroup(id) &&
              data is Map) {
            restored[id] = Map<String, dynamic>.from(data);
          }
        }
      } else if (version == 1) {
        final id = (decoded['group_id'] as num?)?.toInt();
        final data = decoded['data'] ?? decoded;
        if (id != null && _isSelectedGroup(id) && data is Map) {
          restored[id] = Map<String, dynamic>.from(data);
        }
      } else {
        throw const FormatException('unsupported schema_version');
      }
      if (restored.isEmpty) {
        throw const FormatException('選択中の推しのデータがありません');
      }
      if (!mounted) return;
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('個人データを上書き'),
          content: Text('${restored.length}件の選択中推しデータを上書きします。よろしいですか？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('上書き'),
            ),
          ],
        ),
      );
      if (overwrite != true) return;
      final prefs = await SharedPreferences.getInstance();
      for (final entry in restored.entries) {
        await prefs.setString(_personalKey(entry.key), jsonEncode(entry.value));
      }
      await prefs.setString(_selectedKey, jsonEncode(_selectedGroupIds));
      await _load();
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('インポートできないJSONです: ${e.message}')),
        );
      }
    } on TypeError {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('インポートできないJSON形式です')));
      }
    }
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : <String, dynamic>{};
  List<dynamic> _list(String key) =>
      (_data?[key] as List<dynamic>? ?? const []);
  String _text(dynamic v) => v?.toString() ?? '';
  String _norm(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  String _clean(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');
  bool _validHttpUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  bool _validIsoDate(String value) =>
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim()) &&
      DateTime.tryParse(value.trim()) != null;

  bool _validHex(String value) =>
      RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value.trim());

  String? _normalizeMemberColorHex(dynamic raw) {
    final value = raw?.toString().trim() ?? '';
    final unsetValues = {'', 'なし', 'none', '未設定', '-'};
    if (unsetValues.contains(value.toLowerCase() == 'none' ? 'none' : value)) {
      return null;
    }
    if (!_validHex(value)) return null;
    return value.toUpperCase();
  }

  String? _urlHint(String value) {
    final clean = _clean(value);
    return clean.isEmpty || _validHttpUrl(clean)
        ? null
        : 'https:// から始まる公式URLを入力してください';
  }

  String? _dateHint(String value) {
    final clean = _clean(value);
    return clean.isEmpty || _validIsoDate(clean)
        ? null
        : 'YYYY-MM-DD 形式で入力してください';
  }

  Future<void> _showCreateSuggestion() async {
    await _editProfile();
  }

  Map<String, dynamic>? _oshiEntryForGroup(int? groupId) {
    if (groupId == null) return null;
    final matches = <Map<String, dynamic>>[];
    for (final entry in widget.userOshis) {
      if (entry is Map) {
        final map = Map<String, dynamic>.from(entry);
        if ((map['group_id'] as num?)?.toInt() == groupId) matches.add(map);
      }
    }
    if (matches.isEmpty) return null;
    for (final entry in matches) {
      if (entry['can_edit_oshipedia'] == true) return entry;
    }
    Map<String, dynamic>? earliest;
    DateTime? earliestDate;
    for (final entry in matches) {
      final date = DateTime.tryParse(entry['created_at']?.toString() ?? '');
      if (date != null &&
          (earliestDate == null || date.isBefore(earliestDate))) {
        earliestDate = date;
        earliest = entry;
      }
    }
    return earliest ?? matches.first;
  }

  bool get _canEditCurrentGroup => _isSelectedGroup(_currentGroupId);

  String get _editRestrictionMessage {
    final entry = _oshiEntryForGroup(_currentGroupId);
    if (entry == null) {
      return '閲覧専用：このグループは推し未登録のため編集できません（推し登録から30日経過後に編集可能）';
    }
    final createdAt = DateTime.tryParse(entry['created_at']?.toString() ?? '');
    if (createdAt != null) {
      final diff = createdAt
          .toUtc()
          .add(const Duration(days: 30))
          .difference(DateTime.now().toUtc());
      if (diff.inSeconds > 0) {
        final days = (diff.inSeconds / 86400).ceil();
        return '閲覧専用：推し登録から30日経過後に編集できます（あと${days}日）';
      }
    }
    return '閲覧専用：推し登録から30日経過後に編集できます';
  }

  Color _parseColor(String hex) {
    try {
      return Color(
        int.parse(hex.replaceFirst('#', ''), radix: 16) +
            (hex.replaceFirst('#', '').length == 6 ? 0xFF000000 : 0),
      );
    } catch (_) {
      return widget.themeColor;
    }
  }

  static const _fanColors = <Map<String, String>>[
    {'name': 'ミントグリーン', 'hex': '#77DCC1'},
    {'name': 'エメラルドグリーン', 'hex': '#00CBB3'},
    {'name': 'パッションレッド', 'hex': '#FF355E'},
    {'name': 'ロイヤルブルー', 'hex': '#3155D9'},
    {'name': 'スカイブルー', 'hex': '#55B7F3'},
    {'name': 'サンシャインイエロー', 'hex': '#FFD84D'},
    {'name': 'ベビーピンク', 'hex': '#FFB6C1'},
    {'name': 'ラベンダーパープル', 'hex': '#A78BFA'},
    {'name': 'ビタミンオレンジ', 'hex': '#FF9F43'},
    {'name': 'ピュアホワイト', 'hex': '#FFFFFF'},
    {'name': 'ジェットブラック', 'hex': '#111111'},
  ];

  String _fanColorName(String value) {
    if (value.trim().isEmpty) return 'なし';
    for (final preset in _fanColors) {
      if (value.toUpperCase() == preset['hex'] || value == preset['name']) {
        return preset['name']!;
      }
    }
    final nearest = _nearestPresetHex(value);
    for (final preset in _fanColors) {
      if (preset['hex'] == nearest) return preset['name']!;
    }
    return 'ファンカラー';
  }

  String _nearestPresetHex(String value) {
    try {
      final color = _parseColor(value);
      int bestDistance = 1 << 30;
      String best = _fanColors.first['hex']!;
      for (final preset in _fanColors) {
        final c = _parseColor(preset['hex']!);
        final dr = color.red - c.red;
        final dg = color.green - c.green;
        final db = color.blue - c.blue;
        final distance = dr * dr + dg * dg + db * db;
        if (distance < bestDistance) {
          bestDistance = distance;
          best = preset['hex']!;
        }
      }
      return best;
    } catch (_) {
      return _fanColors.first['hex']!;
    }
  }

  Widget _cell(
    String text, {
    bool label = false,
    TextAlign align = TextAlign.start,
  }) => Container(
    constraints: const BoxConstraints(minWidth: 70),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: label ? const Color(0xFFF1F5F9) : const Color(0xFFFFFFFF),
      border: Border.all(color: const Color(0xFFCBD5E1), width: 0.5),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontWeight: label ? FontWeight.bold : null,
        color: label ? const Color(0xFF334155) : const Color(0xFF0F172A),
      ),
      textAlign: align,
    ),
  );

  Widget _liveDetails(Map<String, dynamic> live) {
    final dates = live['dates'] is List
        ? live['dates'] as List<dynamic>
        : const <dynamic>[];
    final setlist = live['setlist'] is List
        ? live['setlist'] as List<dynamic>
        : const <dynamic>[];
    return Card(
      child: ExpansionTile(
        title: Text(
          _text(live['title']),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          _text(live['description']).isEmpty
              ? '詳細未登録'
              : _text(live['description']),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('ツアー日程', style: Theme.of(context).textTheme.titleSmall),
          ),
          if (dates.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('日程は未登録です'),
              ),
            )
          else
            ...dates.map((value) {
              final date = _map(value);
              final details = [
                _text(date['event_date']),
                _text(date['venue']),
                _text(date['city']),
                _text(date['notes']),
              ].where((value) => value.isNotEmpty).join(' ・ ');
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  date['verified'] == true
                      ? Icons.verified
                      : Icons.event_outlined,
                  size: 20,
                ),
                title: Text(details.isEmpty ? '詳細未登録' : details),
              );
            }),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'セットリスト',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (setlist.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('セットリストは未登録です'),
              ),
            )
          else
            ...setlist.map((value) {
              final song = _map(value);
              final trackNo = _text(song['track_no']);
              final section = _text(song['section_label']);
              final title = _text(song['song_title']);
              final notes = _text(song['notes']);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Text(
                  trackNo.isEmpty || trackNo == '0' ? '・' : trackNo,
                ),
                title: Text(
                  [
                    if (section.isNotEmpty) '[$section]',
                    title,
                  ].where((value) => value.isNotEmpty).join(' '),
                ),
                subtitle: notes.isEmpty ? null : Text(notes),
                trailing: song['verified'] == true
                    ? const Icon(Icons.verified, size: 18)
                    : null,
              );
            }),
        ],
      ),
    );
  }

  Future<void> _editProfile() async {
    if (!_canEditCurrentGroup) return;
    final p = _map(_data?['profile']);
    final c = [
      for (final k in [
        'lead_summary',
        'formed_year',
        'agency_label',
        'fan_name',
        'official_url',
        'biography',
      ])
        TextEditingController(text: _text(p[k])),
    ];
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('グループプロフィールを編集'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: c[0],
                  decoration: const InputDecoration(labelText: 'リード概要'),
                  maxLines: 3,
                ),
                TextField(
                  controller: c[1],
                  decoration: const InputDecoration(
                    labelText: '結成年・デビュー年',
                    helperText: '年のみ（例: 2020）',
                  ),
                ),
                TextField(
                  controller: c[2],
                  decoration: const InputDecoration(labelText: '事務所・レーベル'),
                ),
                TextField(
                  controller: c[3],
                  decoration: const InputDecoration(labelText: 'ファンネーム'),
                ),
                TextField(
                  controller: c[4],
                  decoration: InputDecoration(
                    labelText: '公式URL',
                    helperText: 'https:// から始まるURL',
                    errorText: _urlHint(c[4].text),
                  ),
                ),
                TextField(
                  controller: c[5],
                  decoration: const InputDecoration(labelText: 'グループプロフィール本文'),
                  maxLines: 8,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == true) {
      final profile = {
        'lead_summary': _clean(c[0].text),
        'formed_year': _clean(c[1].text),
        'agency_label': _clean(c[2].text),
        'fan_name': _clean(c[3].text),
        'official_url': c[4].text.trim(),
        'biography': c[5].text.trim(),
      };
      _data = {...?_data, 'profile': profile};
      await _savePersonal();
    }
  }

  Future<void> _memberDialog([Map<String, dynamic>? member]) async {
    if (!_canEditCurrentGroup) return;
    final tc = [
      for (final k in [
        'name',
        'member_color_hex',
        'birth_date',
        'position_role',
        'profile_bio',
      ])
        TextEditingController(text: _text(member?[k])),
    ];
    String? selectedHex = _normalizeMemberColorHex(tc[1].text);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(member == null ? 'メンバー追加' : 'メンバー編集'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: tc[0],
                    decoration: const InputDecoration(labelText: '名前'),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '担当カラー',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        selected: selectedHex == null,
                        label: const Text('なし'),
                        onSelected: (_) =>
                            setDialogState(() => selectedHex = null),
                      ),
                      ..._fanColors.map((preset) {
                        final selected = preset['hex'] == selectedHex;
                        return ChoiceChip(
                          selected: selected,
                          avatar: CircleAvatar(
                            radius: 10,
                            backgroundColor: _parseColor(preset['hex']!),
                          ),
                          label: Text(preset['name']!),
                          onSelected: (_) => setDialogState(
                            () => selectedHex = preset['hex']!,
                          ),
                        );
                      }),
                    ],
                  ),
                  Text(
                    selectedHex == null ? '色なし' : '色コード: $selectedHex',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextField(
                    controller: tc[2],
                    decoration: InputDecoration(
                      labelText: '生年月日',
                      helperText: 'YYYY-MM-DD',
                      errorText: _dateHint(tc[2].text),
                    ),
                  ),
                  TextField(
                    controller: tc[3],
                    decoration: const InputDecoration(labelText: '担当・特徴'),
                  ),
                  TextField(
                    controller: tc[4],
                    decoration: const InputDecoration(labelText: 'プロフィール詳細'),
                    maxLines: 5,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (member != null)
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx, false);
                  await _deleteRecord('members', member);
                },
                child: const Text('削除'),
              ),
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
    if (result == true) {
      final payload = {
        'name': _clean(tc[0].text),
        'member_color_hex': selectedHex ?? '',
        'birth_date': tc[2].text.trim(),
        'position_role': _clean(tc[3].text),
        'profile_bio': tc[4].text.trim(),
        'display_order': member?['display_order'] ?? 0,
      };
      _replaceRecord('members', member, payload);
      await _savePersonal();
    }
  }

  Future<Map<String, dynamic>?> _showOshipediaMapPicker() async {
    final controller = GlobeMapController();
    double lat = 35.6812, lng = 139.7671;
    final search = TextEditingController();
    List<JsonMap> results = [];
    Map<String, dynamic>? selected;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Dialog.fullscreen(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: search,
                          decoration: const InputDecoration(
                            hintText: '会場・場所を検索',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (q) async {
                            results = await widget.api.searchPlaces(q);
                            setState(() {});
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: '現在地',
                        onPressed: () async {
                          final pos =
                              await GlobeMapController.getCurrentPosition();
                          if (pos != null) {
                            lat = pos.lat;
                            lng = pos.lng;
                            controller.flyTo(lat, lng, zoom: 14.5);
                            setState(() {});
                          }
                        },
                        icon: const Icon(Icons.my_location),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                if (results.isNotEmpty)
                  SizedBox(
                    height: 120,
                    child: ListView(
                      children: results
                          .map(
                            (r) => ListTile(
                              title: Text(r['name'].toString()),
                              subtitle: Text(r['subtitle']?.toString() ?? ''),
                              onTap: () {
                                lat = (r['lat'] as num).toDouble();
                                lng = (r['lng'] as num).toDouble();
                                selected = {
                                  'name': r['name'].toString(),
                                  'area':
                                      r['subtitle']
                                          ?.toString()
                                          .split(',')
                                          .last
                                          .trim() ??
                                      '',
                                  'lat': lat,
                                  'lng': lng,
                                };
                                controller.flyTo(lat, lng, zoom: 14);
                                setState(() {});
                              },
                            ),
                          )
                          .toList(),
                    ),
                  ),
                Expanded(
                  child: GlobeMapWidget(
                    controller: controller,
                    initialLat: lat,
                    initialLng: lng,
                    initialZoom: 13,
                    pins: const [],
                    themeColorHex:
                        '#${widget.themeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
                    interactive: true,
                    onMapTap: (tapLat, tapLng) async {
                      lat = tapLat;
                      lng = tapLng;
                      final resolved = await widget.api.reverseGeocodeMap(
                        lat,
                        lng,
                      );
                      selected =
                          resolved ??
                          {
                            'name': '選択した場所',
                            'area': '',
                            'lat': lat,
                            'lng': lng,
                          };
                      setState(() {});
                    },
                    onPinTap: (_) {},
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: selected == null
                          ? null
                          : () => Navigator.pop(ctx, selected),
                      child: const Text('この場所を選択'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return result;
  }

  Future<void> _liveDialog([Map<String, dynamic>? live]) async {
    if (!_canEditCurrentGroup) return;
    final tc = [
      for (final k in ['title', 'event_date', 'venue', 'description'])
        TextEditingController(text: _text(live?[k])),
    ];
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(live == null ? 'ライブ・ツアー追加' : 'ライブ・ツアー編集'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: tc[0],
                  decoration: const InputDecoration(labelText: 'ライブタイトル'),
                ),
                TextField(
                  controller: tc[1],
                  decoration: InputDecoration(
                    labelText: '開催日',
                    helperText: 'YYYY-MM-DD',
                    errorText: _dateHint(tc[1].text),
                  ),
                ),
                TextField(
                  controller: tc[2],
                  decoration: const InputDecoration(labelText: '会場・規模'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final picked = await _showOshipediaMapPicker();
                    if (picked != null) {
                      final area = picked['area']?.toString();
                      tc[2].text =
                          (picked['name']?.toString().isNotEmpty == true
                              ? picked['name'].toString()
                              : area) ??
                          '';
                    }
                  },
                  icon: const Icon(Icons.map),
                  label: const Text('マップから会場を選択'),
                ),
                TextField(
                  controller: tc[3],
                  decoration: const InputDecoration(
                    labelText: '詳細・セットリスト・ハイライト',
                  ),
                  maxLines: 7,
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (live != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx, false);
                await _deleteRecord('lives', live);
              },
              child: const Text('削除'),
            ),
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
    );
    if (result == true) {
      final payload = {
        'title': _clean(tc[0].text),
        'event_date': tc[1].text.trim(),
        'venue': _clean(tc[2].text),
        'description': tc[3].text.trim(),
        'sort_order': live?['sort_order'] ?? 0,
      };
      _replaceRecord('lives', live, payload);
      await _savePersonal();
    }
  }

  Future<void> _spotDialog([Map<String, dynamic>? spot]) async {
    if (!_canEditCurrentGroup) return;
    final tc = [
      for (final k in ['name', 'related_work', 'area_label', 'fan_note'])
        TextEditingController(text: _text(spot?[k])),
    ];
    bool pin = (spot?['has_map_pin'] as bool?) ?? false;
    double? lat = (spot?['lat'] as num?)?.toDouble(),
        lng = (spot?['lng'] as num?)?.toDouble();
    final placeController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(spot == null ? '聖地情報を追加' : '聖地情報を編集'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: tc[0],
                    decoration: const InputDecoration(labelText: 'スポット名'),
                  ),
                  TextField(
                    controller: tc[1],
                    decoration: const InputDecoration(labelText: '関連作品'),
                  ),
                  TextField(
                    controller: tc[2],
                    decoration: const InputDecoration(labelText: 'エリア'),
                  ),
                  TextField(
                    controller: tc[3],
                    decoration: const InputDecoration(labelText: 'ファン情報・メモ'),
                    maxLines: 5,
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await _showOshipediaMapPicker();
                      if (picked != null) {
                        setDialogState(() {
                          tc[0].text = picked['name']?.toString() ?? tc[0].text;
                          tc[2].text = picked['area']?.toString() ?? tc[2].text;
                          lat = (picked['lat'] as num?)?.toDouble();
                          lng = (picked['lng'] as num?)?.toDouble();
                        });
                      }
                    },
                    icon: const Icon(Icons.map),
                    label: const Text('マップから場所・会場を選択'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: pin,
                    onChanged: (v) => setDialogState(() => pin = v),
                    title: const Text('推しマップにもピンを追加する（任意）'),
                  ),
                  if (pin) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: placeController,
                            decoration: const InputDecoration(
                              labelText: '場所を検索',
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => setDialogState(() {}),
                          icon: const Icon(Icons.search),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () async {
                        final places = await widget.api.searchPlaces(
                          placeController.text,
                        );
                        if (ctx.mounted && places.isNotEmpty) {
                          setDialogState(() {
                            lat = places.first['lat'] as double;
                            lng = places.first['lng'] as double;
                          });
                        }
                      },
                      child: const Text('検索して座標を選択'),
                    ),
                    Text(
                      lat == null
                          ? '座標未選択'
                          : '緯度 ${lat!.toStringAsFixed(5)} / 経度 ${lng!.toStringAsFixed(5)}',
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (spot != null)
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx, false);
                  await _deleteRecord('spots', spot);
                },
                child: const Text('削除'),
              ),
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
    if (result == true) {
      final payload = <String, dynamic>{
        'name': tc[0].text,
        'related_work': tc[1].text,
        'area_label': tc[2].text,
        'fan_note': tc[3].text,
        'has_map_pin': pin,
        'lat': lat,
        'lng': lng,
      };
      _replaceRecord('spots', spot, payload);
      await _savePersonal();
    }
  }

  Widget _buildGroupSearchBar(
    Color primaryText,
    Color secondaryText,
    Color cardBackground,
    Color borderColor,
  ) {
    final matches = <dynamic>[];
    if (_groupSearchQuery.trim().isNotEmpty) {
      for (final group in widget.groups) {
        if (group is! Map) continue;
        final name = group['name']?.toString() ?? '';
        final id = (group['id'] is num)
            ? (group['id'] as num).toInt()
            : int.tryParse(group['id']?.toString() ?? '');
        if (id != null &&
            _isSelectedGroup(id) &&
            _norm(name).contains(_norm(_groupSearchQuery))) {
          matches.add(group);
        }
      }
    } else if (_isGroupSearchOpen) {
      for (final group in widget.groups) {
        if (group is! Map) continue;
        final id = (group['id'] is num)
            ? (group['id'] as num).toInt()
            : int.tryParse(group['id']?.toString() ?? '');
        if (id != null && id != _currentGroupId && _isSelectedGroup(id)) {
          matches.add(group);
        }
      }
      matches.sort((a, b) {
        final aId = (a['id'] is num)
            ? (a['id'] as num).toInt()
            : int.tryParse(a['id']?.toString() ?? '');
        final bId = (b['id'] is num)
            ? (b['id'] as num).toInt()
            : int.tryParse(b['id']?.toString() ?? '');
        final aOwned = _oshiEntryForGroup(aId) != null;
        final bOwned = _oshiEntryForGroup(bId) != null;
        if (aOwned != bOwned) return aOwned ? -1 : 1;
        final aName = a['name']?.toString() ?? '';
        final bName = b['name']?.toString() ?? '';
        return aName.compareTo(bName);
      });
      if (matches.length > 30) matches.removeRange(30, matches.length);
    }
    return TapRegion(
      onTapOutside: (_) {
        if (_isGroupSearchOpen || _groupSearchFocusNode.hasFocus) {
          _groupSearchFocusNode.unfocus();
          if (mounted) setState(() => _isGroupSearchOpen = false);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _groupSearchCtrl,
            focusNode: _groupSearchFocusNode,
            onTap: () {
              if (!_isGroupSearchOpen) {
                setState(() => _isGroupSearchOpen = true);
              }
            },
            onTapOutside: (_) {},
            style: TextStyle(color: primaryText),
            decoration: InputDecoration(
              hintText: '選択中の推しを検索...',
              hintStyle: TextStyle(color: secondaryText),
              prefixIcon: Icon(Icons.search, color: secondaryText),
              filled: true,
              fillColor: cardBackground,
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: borderColor),
                borderRadius: BorderRadius.circular(10),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: widget.themeColor, width: 2),
                borderRadius: BorderRadius.circular(10),
              ),
              suffixIcon: _groupSearchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'クリア',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _groupSearchCtrl.clear();
                        setState(() {
                          _groupSearchQuery = '';
                          _isGroupSearchOpen = true;
                        });
                      },
                    )
                  : null,
            ),
            onChanged: (value) => setState(() {
              _groupSearchQuery = value;
              _isGroupSearchOpen = true;
            }),
          ),
          if (_isGroupSearchOpen || _groupSearchQuery.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Material(
              elevation: 4,
              color: cardBackground,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: widget.themeColor.withValues(alpha: 0.5),
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        _groupSearchQuery.trim().isNotEmpty
                            ? '検索結果（${matches.length}件）'
                            : '選択中の推し候補（${matches.length}件）',
                        style: TextStyle(color: secondaryText, fontSize: 12),
                      ),
                    ),
                    const Divider(height: 1),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: matches.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                _groupSearchQuery.trim().isNotEmpty
                                    ? '該当するグループが見つかりません'
                                    : '選択中の推し候補がありません',
                                style: TextStyle(color: secondaryText),
                              ),
                            )
                          : Scrollbar(
                              controller: _groupSearchScrollCtrl,
                              thumbVisibility: true,
                              child: ListView.separated(
                                controller: _groupSearchScrollCtrl,
                                primary: false,
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                itemCount: matches.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final map = Map<String, dynamic>.from(
                                    matches[index] as Map,
                                  );
                                  final id = (map['id'] is num)
                                      ? (map['id'] as num).toInt()
                                      : int.tryParse(
                                          map['id']?.toString() ?? '',
                                        );
                                  if (id == null)
                                    return const SizedBox.shrink();
                                  final name = map['name']?.toString() ?? '';
                                  final entry = _oshiEntryForGroup(id);
                                  final canEdit = _isSelectedGroup(id);
                                  final owned = entry != null;
                                  return ListTile(
                                    title: Text(
                                      name,
                                      style: TextStyle(color: primaryText),
                                    ),
                                    trailing: Wrap(
                                      spacing: 4,
                                      children: [
                                        if (id == _currentGroupId)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: widget.themeColor,
                                              ),
                                            ),
                                            child: Text(
                                              '表示中',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: widget.themeColor,
                                              ),
                                            ),
                                          ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: canEdit
                                                ? widget.themeColor.withValues(
                                                    alpha: 0.18,
                                                  )
                                                : cardBackground,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            border: Border.all(
                                              color: canEdit
                                                  ? widget.themeColor
                                                  : borderColor,
                                            ),
                                          ),
                                          child: Text(
                                            canEdit
                                                ? '編集可'
                                                : owned
                                                ? '閲覧専用'
                                                : '未登録',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: canEdit
                                                  ? widget.themeColor
                                                  : secondaryText,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: () {
                                      if (!_isSelectedGroup(id)) return;
                                      _groupSearchFocusNode.unfocus();
                                      _groupSearchCtrl.clear();
                                      setState(() {
                                        _currentGroupId = id;
                                        _groupSearchQuery = '';
                                        _isGroupSearchOpen = false;
                                      });
                                      widget.onSelectGroup?.call(id);
                                      _load();
                                    },
                                  );
                                },
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _section(
    String title,
    Widget child, {
    required int number,
    Widget? action,
    Key? key,
  }) {
    return Container(
      key: key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 18),
          Container(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFA2A9B1))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$number $title',
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (action != null) action,
              ],
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _tocItem(int n, String title) => InkWell(
    onTap: () {
      final key = _keys['$n'];
      final ctx = key?.currentContext;
      if (ctx != null)
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
        );
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text('$n $title', style: TextStyle(color: widget.themeColor)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkMode;
    final pageBackground = isDark
        ? const Color(0xFF080B16)
        : const Color(0xFFFFFFFF);
    final cardBackground = isDark
        ? const Color(0xFF11172B)
        : const Color(0xFFFFFFFF);
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFCBD5E1);
    final primaryText = isDark
        ? const Color(0xFFF8FAFC)
        : const Color(0xFF0F172A);
    final secondaryText = isDark
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF475569);
    if (_currentGroupId == null) {
      return Scaffold(
        resizeToAvoidBottomInset: true,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 64,
                  color: Color(0xFFCBD5E1),
                ),
                const SizedBox(height: 16),
                Text(
                  '推しを設定すると Oshipedia が解放されます',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.settings),
                  label: const Text('設定へ移動'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_error != null)
      return Scaffold(
        resizeToAvoidBottomInset: true,
        body: Center(child: Text(_error!)),
      );
    final data = _data ?? <String, dynamic>{};
    final group = _map(data['group']);
    final profile = _map(data['profile']);
    final members = _list('members');
    final lives = _list('lives');
    final spots = _list('spots');
    final groupName = _text(group['name']).isEmpty
        ? '選択中の推しグループ'
        : _text(group['name']);
    final width = MediaQuery.of(context).size.width;
    final k1 = GlobalKey();
    final k2 = GlobalKey();
    final k3 = GlobalKey();
    final k4 = GlobalKey();
    _keys['1'] = k1;
    _keys['2'] = k2;
    _keys['3'] = k3;
    _keys['4'] = k4;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: pageBackground,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            width < 480 ? 12 : 24,
            16,
            width < 480 ? 12 : 24,
            96,
          ),
          children: [
            _buildGroupSearchBar(
              primaryText,
              secondaryText,
              cardBackground,
              borderColor,
            ),
            const SizedBox(height: 10),
            Text(
              groupName,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.underline,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '出典: Oshipedia（推しペディア）',
              style: TextStyle(fontSize: 12, color: secondaryText),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: _canEditCurrentGroup
                        ? () => _showCreateSuggestion()
                        : null,
                    icon: const Icon(Icons.edit_note_outlined),
                    label: const Text('個人メモを編集'),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Oshipediaをエクスポート',
                    onPressed: _exportBundle,
                    icon: const Icon(Icons.file_download_outlined),
                  ),
                  IconButton(
                    tooltip: 'Oshipediaをインポート',
                    onPressed: _importBundle,
                    icon: const Icon(Icons.file_upload_outlined),
                  ),
                ],
              ),
            ),
            if (!_canEditCurrentGroup) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cardBackground,
                  border: Border.all(color: borderColor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _editRestrictionMessage,
                  style: TextStyle(color: secondaryText),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _text(profile['lead_summary']).trim().isNotEmpty
                        ? _text(profile['lead_summary']).trim()
                        : '$groupNameに関する基本情報や代表作品をまとめたOshipediaページです。',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.7,
                      color: primaryText,
                    ),
                  ),
                ),
                TextButton(onPressed: _editProfile, child: const Text('[編集]')),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: cardBackground,
                border: Border.all(color: borderColor),
              ),
              child: Table(
                border: TableBorder.all(color: borderColor, width: 1),
                columnWidths: width < 480
                    ? const {0: FixedColumnWidth(116), 1: FlexColumnWidth()}
                    : const {0: FixedColumnWidth(180), 1: FlexColumnWidth()},
                children: [
                  TableRow(
                    children: [_cell('グループ名', label: true), _cell(groupName)],
                  ),
                  TableRow(
                    children: [
                      _cell('結成・デビュー年', label: true),
                      _cell(_text(profile['formed_year'])),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('事務所・レーベル', label: true),
                      _cell(_text(profile['agency_label'])),
                    ],
                  ),
                  if (_text(profile['fan_name']).trim().isNotEmpty)
                    TableRow(
                      children: [
                        _cell('ファンネーム', label: true),
                        _cell(_text(profile['fan_name']).trim()),
                      ],
                    ),
                  TableRow(
                    children: [
                      _cell('公式URL', label: true),
                      _cell(_text(profile['official_url'])),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('メンバー数', label: true),
                      _cell('${members.length}'),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('ライブ数', label: true),
                      _cell('${lives.length}'),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('聖地数', label: true),
                      _cell('${spots.length}'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cardBackground,
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '目次',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  _tocItem(1, 'グループプロフィール'),
                  _tocItem(2, 'メンバー'),
                  _tocItem(3, 'ライブ・ツアー'),
                  _tocItem(4, '聖地・ファン情報'),
                ],
              ),
            ),
            _section(
              'グループプロフィール',
              Container(
                key: k1,
                width: double.infinity,
                child: Text(
                  _text(profile['biography']).isEmpty
                      ? 'プロフィール情報を編集してください。'
                      : _text(profile['biography']),
                  style: const TextStyle(height: 1.7),
                ),
              ),
              number: 1,
              action: TextButton(
                onPressed: _editProfile,
                child: const Text('[編集]'),
              ),
            ),
            _section(
              'メンバー',
              Column(
                key: k2,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: 760,
                      child: Table(
                        border: TableBorder.all(color: const Color(0xFFA2A9B1)),
                        columnWidths: const {
                          0: FixedColumnWidth(140),
                          1: FixedColumnWidth(120),
                          2: FixedColumnWidth(130),
                          3: FixedColumnWidth(230),
                          4: FixedColumnWidth(140),
                        },
                        children: [
                          TableRow(
                            decoration: const BoxDecoration(
                              color: Color(0xFFEAECF0),
                            ),
                            children: [
                              _cell('名前', label: true),
                              _cell('担当カラー', label: true),
                              _cell('生年月日', label: true),
                              _cell('担当・特徴', label: true),
                              _cell('編集', label: true),
                            ],
                          ),
                          ...members.map((m) {
                            final map = _map(m);
                            final memberColor = _normalizeMemberColorHex(
                              map['member_color_hex'],
                            );
                            return TableRow(
                              children: [
                                _cell(_text(map['name'])),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: memberColor == null
                                      ? const Text('なし')
                                      : Row(
                                          children: [
                                            Container(
                                              width: 18,
                                              height: 18,
                                              decoration: BoxDecoration(
                                                color: _parseColor(memberColor),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                _fanColorName(memberColor),
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                                _cell(_text(map['birth_date'])),
                                _cell(_text(map['position_role'])),
                                TextButton(
                                  onPressed: () => _memberDialog(map),
                                  child: const Text('[編集]'),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  ...members.map((m) {
                    final map = _map(m);
                    final memberColor = _normalizeMemberColorHex(
                      map['member_color_hex'],
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _text(map['name']),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (memberColor != null)
                            Row(
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _parseColor(memberColor),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(_fanColorName(memberColor)),
                              ],
                            )
                          else
                            const Text('なし'),
                          Text(
                            _text(map['profile_bio']).isEmpty
                                ? 'プロフィール未登録'
                                : _text(map['profile_bio']),
                            style: const TextStyle(height: 1.5),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
              number: 2,
              action: TextButton(
                onPressed: () => _memberDialog(),
                child: const Text('[+ メンバー追加]'),
              ),
            ),
            _section(
              'ライブ・ツアー',
              Column(
                key: k3,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: 760,
                      child: Table(
                        border: TableBorder.all(color: const Color(0xFFA2A9B1)),
                        columnWidths: const {
                          0: FixedColumnWidth(300),
                          1: FixedColumnWidth(150),
                          2: FixedColumnWidth(180),
                          3: FixedColumnWidth(130),
                        },
                        children: [
                          TableRow(
                            decoration: const BoxDecoration(
                              color: Color(0xFFEAECF0),
                            ),
                            children: [
                              _cell('ライブタイトル', label: true),
                              _cell('開催時期', label: true),
                              _cell('会場・規模', label: true),
                              _cell('編集', label: true),
                            ],
                          ),
                          ...lives.map((l) {
                            final map = _map(l);
                            return TableRow(
                              children: [
                                _cell(_text(map['title'])),
                                _cell(_text(map['event_date'])),
                                _cell(_text(map['venue'])),
                                TextButton(
                                  onPressed: () => _liveDialog(map),
                                  child: const Text('[編集]'),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  ...lives.map((l) {
                    final map = _map(l);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: _liveDetails(map),
                    );
                  }),
                ],
              ),
              number: 3,
              action: TextButton(
                onPressed: () => _liveDialog(),
                child: const Text('[+ ライブ追加]'),
              ),
            ),
            _section(
              '聖地・ファン情報',
              Column(
                key: k4,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: 760,
                      child: Table(
                        border: TableBorder.all(color: const Color(0xFFA2A9B1)),
                        columnWidths: const {
                          0: FixedColumnWidth(180),
                          1: FixedColumnWidth(170),
                          2: FixedColumnWidth(150),
                          3: FixedColumnWidth(120),
                          4: FixedColumnWidth(140),
                        },
                        children: [
                          TableRow(
                            decoration: const BoxDecoration(
                              color: Color(0xFFEAECF0),
                            ),
                            children: [
                              _cell('スポット名', label: true),
                              _cell('関連作品', label: true),
                              _cell('エリア', label: true),
                              _cell('マップピン', label: true),
                              _cell('編集', label: true),
                            ],
                          ),
                          ...spots.map((s) {
                            final map = _map(s);
                            final pin = map['has_map_pin'] == true;
                            return TableRow(
                              children: [
                                _cell(_text(map['name'])),
                                _cell(_text(map['related_work'])),
                                _cell(_text(map['area_label'])),
                                pin
                                    ? TextButton(
                                        onPressed: () {
                                          final lat = (map['lat'] as num?)
                                              ?.toDouble();
                                          final lng = (map['lng'] as num?)
                                              ?.toDouble();
                                          if (lat != null && lng != null)
                                            widget.onJumpToMapSpot?.call(
                                              lat,
                                              lng,
                                            );
                                        },
                                        child: const Text('地図へ'),
                                      )
                                    : _cell('なし'),
                                TextButton(
                                  onPressed: () => _spotDialog(map),
                                  child: const Text('[編集]'),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  ...spots.map((s) {
                    final map = _map(s);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _text(map['fan_note']).isEmpty
                            ? 'ファンメモ未登録'
                            : _text(map['fan_note']),
                        style: const TextStyle(height: 1.5),
                      ),
                    );
                  }),
                ],
              ),
              number: 4,
              action: TextButton(
                onPressed: () => _spotDialog(),
                child: const Text('[+ 聖地情報を追加]'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
