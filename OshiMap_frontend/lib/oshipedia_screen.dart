// ignore_for_file: curly_braces_in_flow_control_structures, deprecated_member_use, unnecessary_brace_in_string_interps, unnecessary_underscores, use_null_aware_elements, sized_box_for_whitespace

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final Map<String, GlobalKey> _keys = {};
  int? _currentGroupId;
  final List<String> _defaultTabIds = const [
    'members',
    'lives',
    'spots',
  ];
  static const List<String> _prefectureOrder = [
    '北海道',
    '青森県',
    '岩手県',
    '宮城県',
    '秋田県',
    '山形県',
    '福島県',
    '茨城県',
    '栃木県',
    '群馬県',
    '埼玉県',
    '千葉県',
    '東京都',
    '神奈川県',
    '新潟県',
    '富山県',
    '石川県',
    '福井県',
    '山梨県',
    '長野県',
    '岐阜県',
    '静岡県',
    '愛知県',
    '三重県',
    '滋賀県',
    '京都府',
    '大阪府',
    '兵庫県',
    '奈良県',
    '和歌山県',
    '鳥取県',
    '島根県',
    '岡山県',
    '広島県',
    '山口県',
    '徳島県',
    '香川県',
    '愛媛県',
    '高知県',
    '福岡県',
    '佐賀県',
    '長崎県',
    '熊本県',
    '大分県',
    '宮崎県',
    '鹿児島県',
    '沖縄県',
  ];
  late List<String> _tabOrder;
  late Set<String> _visibleTabs;
  JsonMap? _data;
  bool _loading = false;
  String? _error;
  String? _userId;
  String? _liveYearFilter;
  String? _liveMonthFilter;
  String? _liveCountryFilter;
  String? _livePrefectureFilter;
  String? _liveHostFilter;
  String? _liveFCFilter;
  String _liveKeyword = '';
  String _liveSetlistKeyword = '';
  String _liveSortOrder = 'asc';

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
    _tabOrder = List<String>.from(_defaultTabIds);
    _visibleTabs = _defaultTabIds.toSet();
    _loadTabSettings();
    _load();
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
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadTabSettings() async {
    try {
      final settings = await widget.api.fetchOshipediaTabSettings();
      final tabs = settings['tabs'];
      if (tabs is List) {
        final order = <String>[];
        final visible = <String>{};
        for (final value in tabs) {
          if (value is! Map) continue;
          final id = value['id']?.toString();
          if (id == null ||
              !_defaultTabIds.contains(id) ||
              order.contains(id)) {
            continue;
          }
          order.add(id);
          if (value['visible'] != false) visible.add(id);
        }
        for (final id in _defaultTabIds) {
          if (!order.contains(id)) {
            order.add(id);
            visible.add(id);
          }
        }
        if (mounted) {
          setState(() {
            _tabOrder = order;
            _visibleTabs = visible;
          });
        }
      }
    } catch (error) {
      debugPrint('Oshipedia tab settings load failed: $error');
    }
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
      final official = await _loadDefault(groupId);
      final personal = await _readPersonal(groupId);
      final data = _normalizeDefault(
        personal == null
            ? _copyJson(official)
            : _mergeJson(_copyJson(official), personal),
      );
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

  Map<String, dynamic> _mergeJson(
    Map<String, dynamic> defaults,
    Map<String, dynamic> overlay,
  ) {
    final merged = <String, dynamic>{...defaults};
    for (final entry in overlay.entries) {
      final defaultValue = merged[entry.key];
      if (defaultValue is Map && entry.value is Map) {
        merged[entry.key] = _mergeJson(
          Map<String, dynamic>.from(defaultValue),
          Map<String, dynamic>.from(entry.value),
        );
      } else {
        merged[entry.key] = entry.value;
      }
    }
    return merged;
  }

  Future<Map<String, dynamic>> _loadDefault(int groupId) async {
    if (!_isSelectedGroup(groupId)) return <String, dynamic>{};
    final groupName = widget.groups
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .where((entry) => (entry['id'] as num?)?.toInt() == groupId)
        .map((entry) => entry['name']?.toString() ?? '')
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    final manifest = jsonDecode(
      await rootBundle.loadString('../data/oshipedia/seed_manifest.json'),
    );
    if (manifest is! List) {
      throw const FormatException(
        'seed_manifest.json must contain a JSON array',
      );
    }

    final entries = manifest
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
    Map<String, dynamic>? selected;
    for (final entry in entries) {
      if ((entry['group_id'] as num?)?.toInt() == groupId) {
        selected = entry;
        break;
      }
    }
    if (selected == null && groupName.isNotEmpty) {
      for (final entry in entries) {
        if (entry['name']?.toString() == groupName) {
          selected = entry;
          break;
        }
      }
    }
    if (selected == null) {
      throw StateError('No seed manifest entry found for group $groupId');
    }

    final selectedName = selected['name']?.toString() ?? groupName;
    final selectedId = (selected['group_id'] as num?)?.toInt() ?? groupId;
    if (selectedName.isEmpty) {
      throw StateError('No seed name found for group $groupId');
    }
    final fileNames = <String>{selectedName, selectedName.replaceAll('/', '_')};
    Object? lastError;
    for (final fileName in fileNames) {
      final path = '../data/oshipedia/groups/${selectedId}_$fileName.json';
      try {
        final decoded = jsonDecode(await rootBundle.loadString(path));
        if (decoded is! Map) {
          throw FormatException('$path must contain a JSON object');
        }
        final data = Map<String, dynamic>.from(decoded);
        final candidateId = (data['group_id'] as num?)?.toInt();
        if (candidateId != groupId &&
            data['name']?.toString() != selectedName &&
            data['name']?.toString() != groupName) {
          throw StateError('$path does not match group $groupId');
        }
        return _normalizeDefault(data);
      } on FlutterError catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? StateError('No seed JSON found for group $groupId');
  }

  List<dynamic> _parseJsonList(String value, String label) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return <dynamic>[];
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) return List<dynamic>.from(decoded);
    } on FormatException {
      throw FormatException('$label はJSON配列で入力してください');
    }
    throw FormatException('$label はJSON配列で入力してください');
  }

  String _formatJsonList(dynamic value) {
    if (value is List) {
      return const JsonEncoder.withIndent('  ').convert(value);
    }
    return '[]';
  }

  Map<String, dynamic> _normalizeDefault(Map<String, dynamic> value) {
    final data = _copyJson(value);
    final profile = _map(data['profile']);
    data['profile'] = {
      ...profile,
      'lead_summary':
          profile['lead_summary']?.toString().trim() ??
          profile['biography']?.toString().trim() ??
          '',
      'agency_label':
          profile['agency_label']?.toString().trim() ??
          [
            profile['agency']?.toString().trim() ?? '',
            profile['label']?.toString().trim() ?? '',
          ].where((value) => value.isNotEmpty).join(' / '),
      'biography':
          profile['biography']?.toString().trim() ??
          profile['lead_summary']?.toString().trim() ??
          '',
    };
    data['group'] = {
      'id': data['group_id'],
      'name': data['name'],
      ..._map(data['group']),
    };
    data['members'] = (_listValue(data['members']))
        .whereType<Map>()
        .map((value) {
          final member = Map<String, dynamic>.from(value);
          return {
            ...member,
            'position_role': member['position_role'] ?? member['role'] ?? '',
          };
        })
        .toList();
    data['lives'] = (_listValue(data['lives'])).whereType<Map>().map((value) {
      final live = Map<String, dynamic>.from(value);
      final dates = _listValue(live['dates'])
        ..sort((a, b) {
          final aDate = a is Map
              ? DateTime.tryParse(a['event_date']?.toString() ?? '')
              : null;
          final bDate = b is Map
              ? DateTime.tryParse(b['event_date']?.toString() ?? '')
              : null;
          if (aDate == null && bDate == null) return 0;
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return aDate.compareTo(bDate);
        });
      return {...live, 'dates': dates, 'setlist': _listValue(live['setlist'])};
    }).toList();
    data['spots'] = _listValue(data['spots']);
    return data;
  }

  List<dynamic> _listValue(dynamic value) =>
      value is List ? List<dynamic>.from(value) : <dynamic>[];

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

  Future<void> _resetPersonal() async {
    final groupId = _currentGroupId;
    if (!_isSelectedGroup(groupId)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('初期化しますか？'),
        content: const Text('個人で保存したOshipediaデータを削除し、デフォルトの推しデータを再読み込みします。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('初期化'),
          ),
          ],
        ),
    );
    if (confirmed != true) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 120));
    try {
      final data = _normalizeDefault(await _loadDefault(groupId!));
      await _loadUserId();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_personalKey(groupId));
      if (!mounted || _currentGroupId != groupId) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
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

  Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : <String, dynamic>{};
  List<dynamic> _list(String key) =>
      (_data?[key] as List<dynamic>? ?? const []);
  String _text(dynamic v) => v?.toString().trim() ?? '';
  String _display(dynamic value, [String unset = '未設定']) {
    final text = _text(value);
    return text.isEmpty ? unset : text;
  }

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
    bool bordered = true,
  }) => Container(
    constraints: const BoxConstraints(minWidth: 70),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: label ? const Color(0xFFF1F5F9) : const Color(0xFFFFFFFF),
      border: bordered
          ? Border.all(color: const Color(0xFFCBD5E1), width: 0.5)
          : null,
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

  Iterable<dynamic> _filteredLives(Iterable<dynamic> lives) sync* {
    final keyword = _liveKeyword.trim().toLowerCase();
    final setlistKeyword = _liveSetlistKeyword.trim().toLowerCase();
    for (final raw in lives) {
      final live = _map(raw);
      final title = _text(live['title']);
      final searchable = <String>[
        title,
        _text(live['description']),
        for (final rawDate in _listValue(live['dates']))
          if (rawDate is Map)
            for (final value in rawDate.values) _text(value),
      ].join(' ').toLowerCase();
      if (keyword.isNotEmpty && !searchable.contains(keyword)) continue;
      if (_liveHostFilter != null &&
          _liveHostFilter!.isNotEmpty &&
          _text(live['host']) != _liveHostFilter) {
        continue;
      }
      if (_liveFCFilter != null &&
          _liveFCFilter!.isNotEmpty &&
          _text(live['FC']) != _liveFCFilter) {
        continue;
      }
      if (setlistKeyword.isNotEmpty) {
        final setlistText = _listValue(live['setlist'])
            .whereType<Map>()
            .map(
              (song) => '${_text(song['song_title'])} ${_text(song['title'])}',
            )
            .join(' ')
            .toLowerCase();
        if (!setlistText.contains(setlistKeyword)) continue;
      }
      final dates = _listValue(live['dates']);
      final selectedDates = dates.whereType<Map>().where((date) {
        final parsed = DateTime.tryParse(_text(date['event_date']));
        if (_liveYearFilter != null &&
            _liveYearFilter!.isNotEmpty &&
            parsed?.year.toString() != _liveYearFilter) {
          return false;
        }
        if (_liveMonthFilter != null &&
            _liveMonthFilter!.isNotEmpty &&
            parsed?.month.toString().padLeft(2, '0') != _liveMonthFilter) {
          return false;
        }
        if (_liveCountryFilter != null &&
            _liveCountryFilter!.isNotEmpty &&
            (_text(date['country']).isEmpty ? '日本' : _text(date['country'])) !=
                _liveCountryFilter) {
          return false;
        }
        if (_livePrefectureFilter != null &&
            _livePrefectureFilter!.isNotEmpty &&
            _text(date['prefecture']) != _livePrefectureFilter &&
            _text(date['state']) != _livePrefectureFilter &&
            _text(date['city']) != _livePrefectureFilter) {
          return false;
        }
        return true;
      }).toList();
      final hasLocationOrDateFilter =
          (_liveYearFilter?.isNotEmpty ?? false) ||
          (_liveMonthFilter?.isNotEmpty ?? false) ||
          (_liveCountryFilter?.isNotEmpty ?? false) ||
          (_livePrefectureFilter?.isNotEmpty ?? false);
      if (hasLocationOrDateFilter && selectedDates.isEmpty) continue;
      yield raw;
    }
  }

  DateTime _liveSortDate(dynamic raw) {
    if (raw is! Map) return DateTime.fromMillisecondsSinceEpoch(0);
    final dates = _listValue(raw['dates']);
    DateTime? earliest;
    for (final rawDate in dates) {
      if (rawDate is! Map) continue;
      final parsed = DateTime.tryParse(_text(rawDate['event_date']).trim());
      if (parsed != null && (earliest == null || parsed.isBefore(earliest))) {
        earliest = parsed;
      }
    }
    if (earliest != null) return earliest;

    final value = _text(raw['event_date']).trim();
    final range = RegExp(r'(\d{4})[.](\d{2})\s*〜\s*(\d{4})[.](\d{2})').firstMatch(value);
    if (range != null) {
      final year = int.tryParse(range.group(1) ?? '');
      final month = int.tryParse(range.group(2) ?? '');
      if (year != null && month != null) return DateTime(year, month);
    }
    final match = RegExp(r'(\d{4})[.-](\d{2})(?:[.-](\d{2}))?').firstMatch(value);
    if (match != null) {
      final year = int.tryParse(match.group(1) ?? '');
      final month = int.tryParse(match.group(2) ?? '');
      final day = int.tryParse(match.group(3) ?? '') ?? 1;
      if (year != null && month != null) return DateTime(year, month, day);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  DateTime _liveLatestSortDate(dynamic raw) {
    if (raw is! Map) return DateTime.fromMillisecondsSinceEpoch(0);
    final dates = _listValue(raw['dates']);
    DateTime? latest;
    for (final rawDate in dates) {
      if (rawDate is! Map) continue;
      final parsed = DateTime.tryParse(_text(rawDate['event_date']).trim());
      if (parsed != null && (latest == null || parsed.isAfter(latest))) {
        latest = parsed;
      }
    }
    if (latest != null) return latest;
    final value = _text(raw['event_date']).trim();
    final range = RegExp(r'(\d{4})[.](\d{2})\s*〜\s*(\d{4})[.](\d{2})').firstMatch(value);
    if (range != null) {
      final year = int.tryParse(range.group(3) ?? '');
      final month = int.tryParse(range.group(4) ?? '');
      if (year != null && month != null) return DateTime(year, month);
    }
    final match = RegExp(r'(\d{4})[.-](\d{2})(?:[.-](\d{2}))?').firstMatch(value);
    if (match != null) {
      final year = int.tryParse(match.group(1) ?? '');
      final month = int.tryParse(match.group(2) ?? '');
      final day = int.tryParse(match.group(3) ?? '') ?? 1;
      if (year != null && month != null) return DateTime(year, month, day);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  int _liveSortOrderValue(dynamic raw) {
    if (raw is! Map) return 0;
    final value = raw['sort_order'];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Widget _liveFilterDropdown({
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return SizedBox(
      width: 160,
      child: DropdownButtonFormField<String>(
        key: ValueKey('$label:$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('すべて')),
          ...items.map(
            (item) => DropdownMenuItem(
              value: item,
              child: Text(item, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
        onChanged: onChanged,
      ),
    );
  }

  Widget _liveFilters(List<dynamic> lives) {
    final years = <String>{};
    final countries = <String>{};
    final prefectures = <String>{};
    for (final raw in lives) {
      final live = _map(raw);
      for (final rawDate in _listValue(live['dates'])) {
        final date = _map(rawDate);
        final parsed = DateTime.tryParse(_text(date['event_date']));
        if (parsed != null) years.add(parsed.year.toString());
        final country = _text(date['country']).isEmpty
            ? '日本'
            : _text(date['country']);
        countries.add(country);
        final prefecture = _text(date['prefecture']).isNotEmpty
            ? _text(date['prefecture'])
            : _text(date['state']).isNotEmpty
            ? _text(date['state'])
            : _text(date['city']);
        if (prefecture.isNotEmpty) prefectures.add(prefecture);
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('絞り込み', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _liveFilterDropdown(
                  label: '年',
                  value: _liveYearFilter,
                  items: years.toList()..sort(),
                  onChanged: (value) => setState(() => _liveYearFilter = value),
                ),
                _liveFilterDropdown(
                  label: '月',
                  value: _liveMonthFilter,
                  items: [
                    for (var month = 1; month <= 12; month++)
                      month.toString().padLeft(2, '0'),
                  ],
                  onChanged: (value) =>
                      setState(() => _liveMonthFilter = value),
                ),
                _liveFilterDropdown(
                  label: '国',
                  value: _liveCountryFilter,
                  items: countries.toList()..sort(),
                  onChanged: (value) =>
                      setState(() => _liveCountryFilter = value),
                ),
                _liveFilterDropdown(
                  label: '県',
                  value: _livePrefectureFilter,
                  items: () {
                    final known = prefectures
                        .where(_prefectureOrder.contains)
                        .toList()
                      ..sort(
                        (a, b) => _prefectureOrder
                            .indexOf(a)
                            .compareTo(_prefectureOrder.indexOf(b)),
                      );
                    final overseas = prefectures
                        .where((item) => !_prefectureOrder.contains(item))
                        .toList()
                      ..sort();
                    return [...known, ...overseas];
                  }(),
                  onChanged: (value) =>
                      setState(() => _livePrefectureFilter = value),
                ),
                _liveFilterDropdown(
                  label: '主催',
                  value: _liveHostFilter,
                  items: const ['自主企画', 'フェス・対バン', 'イベント'],
                  onChanged: (value) =>
                      setState(() => _liveHostFilter = value),
                ),
                _liveFilterDropdown(
                  label: 'FC',
                  value: _liveFCFilter,
                  items: const ['一般', 'FC限定', '一部FC限定'],
                  onChanged: (value) => setState(() => _liveFCFilter = value),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                const Text('開催順'),
                ChoiceChip(
                  label: const Text('昇順'),
                  selected: _liveSortOrder == 'asc',
                  onSelected: (selected) {
                    if (selected) setState(() => _liveSortOrder = 'asc');
                  },
                ),
                ChoiceChip(
                  label: const Text('降順'),
                  selected: _liveSortOrder == 'desc',
                  onSelected: (selected) {
                    if (selected) setState(() => _liveSortOrder = 'desc');
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(
                labelText: 'キーワード検索',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _liveKeyword = value),
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(
                labelText: 'セットリスト曲',
                prefixIcon: Icon(Icons.queue_music),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _liveSetlistKeyword = value),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() {
                  _liveYearFilter = null;
                  _liveMonthFilter = null;
                  _liveCountryFilter = null;
                  _livePrefectureFilter = null;
                  _liveHostFilter = null;
                  _liveFCFilter = null;
                  _liveKeyword = '';
                  _liveSetlistKeyword = '';
                  _liveSortOrder = 'asc';
                }),
                child: const Text('フィルターをクリア'),
              ),
            ),
          ],
        ),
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
        ...p,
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
    var selectedHost = _text(live?['host']).isNotEmpty
        ? _text(live?['host'])
        : '自主企画';
    var selectedFC = _text(live?['FC']).isNotEmpty
        ? _text(live?['FC'])
        : '一般';
    if (!const ['自主企画', 'フェス・対バン', 'イベント'].contains(selectedHost)) {
      selectedHost = '自主企画';
    }
    if (!const ['一般', 'FC限定', '一部FC限定'].contains(selectedFC)) {
      selectedFC = '一般';
    }
    final tc = [
      for (final k in ['title', 'event_date', 'venue', 'description'])
        TextEditingController(text: _text(live?[k])),
    ];
    final datesController = TextEditingController(
      text: _formatJsonList(live?['dates']),
    );
    final setlistController = TextEditingController(
      text: _formatJsonList(live?['setlist']),
    );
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
                DropdownButtonFormField<String>(
                  initialValue: selectedHost,
                  decoration: const InputDecoration(labelText: '主催'),
                  items: const [
                    DropdownMenuItem(value: '自主企画', child: Text('自主企画')),
                    DropdownMenuItem(value: 'フェス・対バン', child: Text('フェス・対バン')),
                    DropdownMenuItem(value: 'イベント', child: Text('イベント')),
                  ],
                  onChanged: (value) {
                    if (value != null) selectedHost = value;
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedFC,
                  decoration: const InputDecoration(labelText: 'FC'),
                  items: const [
                    DropdownMenuItem(value: '一般', child: Text('一般')),
                    DropdownMenuItem(value: 'FC限定', child: Text('FC限定')),
                    DropdownMenuItem(value: '一部FC限定', child: Text('一部FC限定')),
                  ],
                  onChanged: (value) {
                    if (value != null) selectedFC = value;
                  },
                ),
                TextField(
                  controller: datesController,
                  decoration: const InputDecoration(
                    labelText: '日程（dates・JSON配列）',
                    helperText: '[{"event_date":"YYYY-MM-DD","venue":"","city":"","notes":""}]',
                  ),
                  maxLines: 6,
                ),
                TextField(
                  controller: setlistController,
                  decoration: const InputDecoration(
                    labelText: 'セットリスト（setlist・JSON配列）',
                    helperText: '[{"track_no":1,"section_label":"","song_title":"","notes":""}]',
                  ),
                  maxLines: 8,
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
      late final List<dynamic> dates;
      late final List<dynamic> setlist;
      try {
        dates = _parseJsonList(datesController.text, '日程');
        setlist = _parseJsonList(setlistController.text, 'セットリスト');
      } on FormatException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.message)));
        }
        return;
      }
      final payload = {
        'title': _clean(tc[0].text),
        'event_date': tc[1].text.trim(),
        'venue': _clean(tc[2].text),
        'description': tc[3].text.trim(),
        'host': selectedHost,
        'FC': selectedFC,
        'sort_order': live?['sort_order'] ?? 0,
        'dates': dates,
        'setlist': setlist,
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

  Widget _section(
    String title,
    Widget child, {
    required int number,
    Widget? action,
    Key? key,
  }) {
    final sectionKey = key is GlobalKey
        ? key
        : _keys.putIfAbsent('$number', () => GlobalKey());
    _keys['$number'] = sectionKey;
    return Container(
      key: sectionKey,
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
          duration: const Duration(milliseconds: 300),
          alignment: 0.0,
          curve: Curves.easeInOut,
        );
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text('$n $title', style: TextStyle(color: widget.themeColor)),
    ),
  );

  void _scrollToSection(String sectionNumber) {
    final ctx = _keys[sectionNumber]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        alignment: 0.0,
        curve: Curves.easeInOut,
      );
    }
  }

  int _tabNumber(String id) => switch (id) {
    'members' => 1,
    'lives' => 2,
    _ => 3,
  };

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
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('推しデータを読み込み中。。。'),
            ],
          ),
        ),
      );
    }
    if (_error != null)
      return Scaffold(
        resizeToAvoidBottomInset: true,
        body: Center(child: Text(_error!)),
      );
    final data = _data ?? <String, dynamic>{};
    final group = _map(data['group']);
    final profile = _map(data['profile']);
    final members = _list('members');
    final lives = List<dynamic>.from(_list('lives'))
      ..sort((a, b) => _liveLatestSortDate(b).compareTo(_liveLatestSortDate(a)));
    final spots = _list('spots');
    final groupName = _text(group['name']).isEmpty
        ? '選択中の推しグループ'
        : _text(group['name']);
    final width = MediaQuery.of(context).size.width;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: pageBackground,
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            width < 480 ? 12 : 24,
            16,
            width < 480 ? 12 : 24,
            96,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
            if (_canEditCurrentGroup)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _loading ? null : _resetPersonal,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('初期化'),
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
                  for (final tabId in _tabOrder)
                    if (_visibleTabs.contains(tabId))
                      _tocItem(_tabNumber(tabId), switch (tabId) {
                        'members' => 'メンバー',
                        'lives' => 'ライブ・ツアー',
                        _ => '聖地・ファン情報',
                      }),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              color: cardBackground,
              child: Table(
                border: TableBorder.all(color: borderColor, width: 1),
                defaultVerticalAlignment:
                    TableCellVerticalAlignment.intrinsicHeight,
                columnWidths: width < 480
                    ? const {0: FixedColumnWidth(116), 1: FlexColumnWidth()}
                    : const {0: FixedColumnWidth(180), 1: FlexColumnWidth()},
                children: [
                  TableRow(
                    children: [
                      _cell('グループ名', label: true, bordered: false),
                      _cell(groupName, bordered: false),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('結成年・デビュー年', label: true, bordered: false),
                      _cell(
                        (() {
                          final formed = _text(profile['formed_year']).trim();
                          final debut = _text(profile['debut_year']).trim();
                          if (formed.isNotEmpty && debut.isNotEmpty) {
                            return '$formed／$debut';
                          }
                          return formed.isNotEmpty ? formed : debut;
                        })(),
                        bordered: false,
                      ),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('事務所・レーベル', label: true, bordered: false),
                      _cell(
                        (() {
                          final agency = _text(profile['agency']).trim();
                          final agencyLabel = _text(profile['agency_label']).trim();
                          final label = _text(profile['label']).trim();
                          final parts = [
                            if (agency.isNotEmpty) agency
                            else if (agencyLabel.isNotEmpty) agencyLabel,
                            if (label.isNotEmpty) label,
                          ];
                          return parts.join(' ／ ');
                        })(),
                        bordered: false,
                      ),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('ファンネーム', label: true, bordered: false),
                      _cell(_text(profile['fan_name']).trim(), bordered: false),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('公式URL', label: true, bordered: false),
                      _cell(_text(profile['official_url']).trim(), bordered: false),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('メンバー', label: true, bordered: false),
                      Container(
                        width: double.infinity,
                        color: const Color(0xFFFFFFFF),
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text((() {
                              final names = members
                                  .whereType<Map>()
                                  .map((map) => _text(map['name']).trim())
                                  .where((name) => name.isNotEmpty)
                                  .take(3)
                                  .join('、');
                              return names;
                            })()),
                            if (members.length > 3)
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: _visibleTabs.contains('members')
                                      ? GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _scrollToSection(
                                            '${_tabNumber('members')}',
                                          ),
                                          child: Text(
                                            '他${members.length - 3}件',
                                            style: TextStyle(
                                              color: widget.themeColor,
                                            ),
                                          ),
                                        )
                                      : Text(
                                          '他${members.length - 3}件',
                                          style: TextStyle(
                                            color: widget.themeColor,
                                          ),
                                        ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('ライブ', label: true, bordered: false),
                      Container(
                        width: double.infinity,
                        color: const Color(0xFFFFFFFF),
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(lives.take(2).map((raw) {
                              final live = _map(raw);
                              final title = _text(live['title']).trim();
                              final date = _text(live['event_date']).trim();
                              return title.isNotEmpty
                                  ? (date.isNotEmpty ? '$title（$date）' : title)
                                  : date;
                            }).join('\n')),
                            if (lives.length > 2)
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: _visibleTabs.contains('lives')
                                      ? GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _scrollToSection(
                                            '${_tabNumber('lives')}',
                                          ),
                                          child: Text(
                                            '他${lives.length - 2}件',
                                            style: TextStyle(
                                              color: widget.themeColor,
                                            ),
                                          ),
                                        )
                                      : Text(
                                          '他${lives.length - 2}件',
                                          style: TextStyle(
                                            color: widget.themeColor,
                                          ),
                                        ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  TableRow(
                    children: [
                      _cell('聖地数', label: true, bordered: false),
                      _cell('${spots.length}', bordered: false),
                    ],
                  ),
                ],
              ),
            ),
            for (final tabId in ['members', 'lives', 'spots'].where(_visibleTabs.contains)) ...[
              if (tabId == 'members')
                _section(
                  'メンバー',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...members.map((m) {
                        final map = _map(m);
                        final memberColor = _normalizeMemberColorHex(
                          map['member_color_hex'],
                        );
                        final memberColorName = _text(map['member_color_name']);
                        final role = _text(map['position_role']).isNotEmpty
                            ? _text(map['position_role'])
                            : _text(map['role']);
                        final birthDate = _text(map['birth_date']);
                        final hometown = _text(map['hometown']);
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
                              if (role.isNotEmpty) Text('担当・特徴: $role'),
                              if (birthDate.isNotEmpty)
                                Text('生年月日: $birthDate'),
                              if (hometown.isNotEmpty) Text('出身地: $hometown'),
                              if (memberColorName.isNotEmpty)
                                Text('担当カラー: $memberColorName')
                              else if (memberColor != null) ...[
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
                                ),
                                Text('担当カラー: ${_fanColorName(memberColor)}'),
                              ],
                              Text(
                                _display(map['profile_bio'], 'プロフィールは未設定です。'),
                                style: const TextStyle(height: 1.5),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => _memberDialog(map),
                                  child: const Text('[編集]'),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                  number: 1,
                  action: TextButton(
                    onPressed: () => _memberDialog(),
                    child: const Text('[+ メンバー追加]'),
                  ),
                ),
              if (tabId == 'lives')
                _section(
                  'ライブ・ツアー',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _liveFilters(lives),
                      const SizedBox(height: 8),
                      ...(_filteredLives(lives).toList()
                        ..sort((a, b) {
                          final dateComparison =
                              _liveSortDate(a).compareTo(_liveSortDate(b));
                          if (dateComparison != 0) {
                            return _liveSortOrder == 'asc'
                                ? dateComparison
                                : -dateComparison;
                          }
                          return _liveSortOrderValue(a)
                              .compareTo(_liveSortOrderValue(b));
                        })).map((l) {
                        final map = _map(l);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: _liveDetails(map),
                        );
                      }),
                    ],
                  ),
                  number: 2,
                  action: TextButton(
                    onPressed: () => _liveDialog(),
                    child: const Text('[+ ライブ追加]'),
                  ),
                ),
              if (tabId == 'spots')
                _section(
                  '聖地・ファン情報',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: 760,
                          child: Table(
                            border: TableBorder.all(
                              color: const Color(0xFFA2A9B1),
                            ),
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
                  number: 3,
                  action: TextButton(
                    onPressed: () => _spotDialog(),
                    child: const Text('[+ 聖地情報を追加]'),
                  ),
                ),
            ],
          ],
          ),
        ),
      ),
    );
  }
}
