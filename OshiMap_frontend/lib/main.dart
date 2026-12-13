// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'api_client.dart';

void main() {
  runApp(const OshiMapApp());
}

Color hexToColor(String hex) {
  final buffer = StringBuffer();
  if (hex.length == 6 || hex.length == 7) buffer.write('ff');
  buffer.write(hex.replaceFirst('#', ''));
  return Color(int.parse(buffer.toString(), radix: 16));
}

class OshiMapApp extends StatefulWidget {
  const OshiMapApp({super.key});

  @override
  State<OshiMapApp> createState() => _OshiMapAppState();
}

class _OshiMapAppState extends State<OshiMapApp> {
  final ApiClient _api = ApiClient();
  bool _isLoggedIn = false;
  bool _loading = true;
  Color _themeColor = const Color(0xFFFF69B4); // デフォルト: M!LKピンク

  @override
  void initState() {
    super.initState();
    _checkLogin();
  }

  Future<void> _checkLogin() async {
    final token = await _api.getToken();
    setState(() {
      _isLoggedIn = token != null;
      _loading = false;
    });
  }

  void _updateThemeColor(Color color) {
    setState(() => _themeColor = color);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const MaterialApp(home: Scaffold(body: Center(child: CircularProgressIndicator())));
    }

    return MaterialApp(
      title: 'OshiMap',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _themeColor),
        useMaterial3: true,
      ),
      home: _isLoggedIn
          ? MainHomeScreen(
              api: _api,
              themeColor: _themeColor,
              onThemeColorChanged: _updateThemeColor,
              onLogout: () async {
                await _api.clearToken();
                setState(() => _isLoggedIn = false);
              },
            )
          : AuthScreen(
              api: _api,
              onAuthenticated: () => setState(() => _isLoggedIn = true),
            ),
    );
  }
}

// ==========================================
// 1. ログイン / 新規登録画面
// ==========================================
class AuthScreen extends StatefulWidget {
  final ApiClient api;
  final VoidCallback onAuthenticated;

  const AuthScreen({super.key, required this.api, required this.onAuthenticated});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isSignup = false;
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController(text: 'test@example.com');
  final _passwordCtrl = TextEditingController(text: 'password123');
  String? _error;
  bool _submitting = false;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_isSignup) {
        await widget.api.signup(_usernameCtrl.text, _emailCtrl.text, _passwordCtrl.text);
      } else {
        await widget.api.login(_emailCtrl.text, _passwordCtrl.text);
      }
      widget.onAuthenticated();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.location_on, size: 64, color: Color(0xFFFF69B4)),
                const SizedBox(height: 8),
                const Text('OshiMap', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                const Text('推しとの思い出と聖地を地図に残そう'),
                const SizedBox(height: 24),
                if (_isSignup)
                  TextField(
                    controller: _usernameCtrl,
                    decoration: const InputDecoration(labelText: 'ユーザー名', border: OutlineInputBorder()),
                  ),
                if (_isSignup) const SizedBox(height: 12),
                TextField(
                  controller: _emailCtrl,
                  decoration: const InputDecoration(labelText: 'メールアドレス', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'パスワード', border: OutlineInputBorder()),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _submitting ? null : _submit,
                    child: Text(_isSignup ? '新規登録して始める' : 'ログイン'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _isSignup = !_isSignup),
                  child: Text(_isSignup ? 'すでにアカウントをお持ちの方はこちら' : '初めての方はこちら（新規登録）'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// 2. メイン画面（マップ / ランキング / 推し設定）
// ==========================================
class MainHomeScreen extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final ValueChanged<Color> onThemeColorChanged;
  final VoidCallback onLogout;

  const MainHomeScreen({
    super.key,
    required this.api,
    required this.themeColor,
    required this.onThemeColorChanged,
    required this.onLogout,
  });

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _MainHomeScreenState extends State<MainHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _groups = [];
  JsonMap? _selectedGroup;
  List<JsonMap> _userOshis = [];
  JsonMap? _activeOshi;
  int _maxOshiSlots = 0;
  List<dynamic> _pins = [];
  List<dynamic> _rankings = [];

  int? get _activeGroupId {
    if (_activeOshi != null && _activeOshi!['group_id'] != null) {
      return (_activeOshi!['group_id'] as num).toInt();
    }
    if (_selectedGroup != null && _selectedGroup!['id'] != null) {
      return (_selectedGroup!['id'] as num).toInt();
    }
    return null;
  }

  String get _activeGroupName {
    return (_activeOshi?['group_name'] as String?) ??
        (_selectedGroup?['name'] as String?) ??
        'OshiMap';
  }

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    try {
      final me = await widget.api.getMe();
      final groups = await widget.api.getGroups();
      final oshis = await widget.api.getUserOshis();
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _maxOshiSlots = me['max_oshi_slots'] as int;
        _userOshis = oshis.cast<JsonMap>();
      });
      _selectOshi(_userOshis.isEmpty ? null : _userOshis.first);
      await _loadPinsAndRankings();
    } catch (e) {
      _showError(e);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
    );
  }

  void _selectOshi(JsonMap? oshi) {
    JsonMap? group;
    final groupId = oshi?['group_id'];
    for (final item in _groups) {
      final candidate = item as JsonMap;
      if (groupId == null || candidate['id'] == groupId) {
        group = candidate;
        break;
      }
    }
    setState(() {
      _activeOshi = oshi;
      _selectedGroup = group;
      _pins = [];
    });
    final color = oshi?['member_color_hex'] ??
        oshi?['group_theme_color_hex'] ??
        group?['theme_color_hex'];
    if (color != null) widget.onThemeColorChanged(hexToColor(color as String));
  }

  Future<void> _refreshOshis({int? activeId, Set<int>? previousIds}) async {
    final oshis = (await widget.api.getUserOshis()).cast<JsonMap>();
    if (!mounted) return;
    JsonMap? selected;
    for (final oshi in oshis) {
      if ((previousIds != null && !previousIds.contains(oshi['id'])) ||
          (previousIds == null && oshi['id'] == activeId)) {
        selected = oshi;
        break;
      }
    }
    setState(() => _userOshis = oshis);
    _selectOshi(selected ?? (oshis.isEmpty ? null : oshis.first));
    await _loadPinsAndRankings();
  }

  Future<void> _loadPinsAndRankings() async {
    final groupId = _activeGroupId;
    if (groupId == null) return;
    try {
      final pins = await widget.api.getPins(groupId);
      final rankings = await widget.api.getGroupRankings();
      if (!mounted || _activeGroupId != groupId) return;
      setState(() {
        _pins = pins;
        _rankings = rankings;
      });
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _showOshiDialog({JsonMap? oshi}) async {
    if (_groups.isEmpty) return;
    int groupId = (oshi?['group_id'] ?? _groups.first['id']) as int;
    int? memberId = oshi?['member_id'] as int?;
    DateTime startedAt = oshi == null
        ? DateTime.now()
        : DateTime.parse(oshi['started_at'] as String);
    List<dynamic> members;
    try {
      members = await widget.api.getGroupMembers(groupId);
    } catch (e) {
      _showError(e);
      return;
    }
    if (!mounted) return;
    bool loading = false;
    bool saving = false;
    bool membersFailed = false;
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(oshi == null ? '新しい推しを追加' : '推しを編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (oshi == null)
                  DropdownButtonFormField<int>(
                    initialValue: groupId,
                    decoration: const InputDecoration(labelText: 'グループ'),
                    items: _groups.map((group) => DropdownMenuItem<int>(
                      value: group['id'] as int,
                      child: Text(group['name'] as String),
                    )).toList(),
                    onChanged: saving ? null : (value) async {
                      if (value == null || value == groupId) return;
                      setDialogState(() {
                        groupId = value;
                        memberId = null;
                        members = [];
                        loading = true;
                        membersFailed = false;
                        error = null;
                      });
                      try {
                        final fetched = await widget.api.getGroupMembers(value);
                        if (!dialogContext.mounted || groupId != value) return;
                        setDialogState(() {
                          members = fetched;
                          loading = false;
                        });
                      } catch (e) {
                        if (!dialogContext.mounted || groupId != value) return;
                        setDialogState(() {
                          error = e.toString();
                          loading = false;
                          membersFailed = true;
                        });
                      }
                    },
                  ),
                DropdownButtonFormField<int>(
                  key: ValueKey('$groupId-$memberId'),
                  initialValue: memberId,
                  decoration: const InputDecoration(labelText: 'メンバー'),
                  hint: const Text('箱推し（グループ全体）'),
                  items: [
                    const DropdownMenuItem<int>(
                      value: null,
                      child: Text('箱推し（グループ全体）'),
                    ),
                    ...members.map((member) => DropdownMenuItem<int>(
                      value: member['id'] as int,
                      child: Text(member['name'] as String),
                    )),
                  ],
                  onChanged: loading || saving ? null : (value) {
                    setDialogState(() => memberId = value);
                  },
                ),
                ListTile(
                  title: const Text('推し始めた日'),
                  subtitle: Text(startedAt.toIso8601String().split('T').first),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: saving ? null : () async {
                    final date = await showDatePicker(
                      context: dialogContext,
                      initialDate: startedAt,
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2100),
                    );
                    if (date != null && dialogContext.mounted) {
                      setDialogState(() => startedAt = date);
                    }
                  },
                ),
                if (loading) const CircularProgressIndicator(),
                if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: loading || saving || membersFailed ? null : () async {
                setDialogState(() {
                  saving = true;
                  error = null;
                });
                try {
                  final date = startedAt.toIso8601String().split('T').first;
                  final previousIds = _userOshis.map((item) => item['id'] as int).toSet();
                  if (oshi == null) {
                    await widget.api.addUserOshi(groupId, memberId: memberId, startedAt: date, isPrimary: _userOshis.isEmpty);
                  } else {
                    await widget.api.updateUserOshi(oshi['id'] as int, memberId: memberId, startedAt: date, isPrimary: oshi['is_primary'] as bool);
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  await _refreshOshis(
                    activeId: _activeOshi?['id'] as int?,
                    previousIds: oshi == null ? previousIds : null,
                  );
                } catch (e) {
                  if (dialogContext.mounted) {
                    setDialogState(() {
                      saving = false;
                      error = e.toString();
                    });
                  } else {
                    _showError(e);
                  }
                }
              },
              child: const Text('保存する'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteOshi(JsonMap oshi) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('推しを削除'),
        content: Text('${oshi['group_name']}を削除しますか？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('キャンセル')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('削除')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteUserOshi(oshi['id'] as int);
      await _refreshOshis(activeId: _activeOshi?['id'] as int?);
    } catch (e) {
      _showError(e);
    }
  }

  void _showAddPinDialog(LatLng point) {
    final nameCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    String status = 'VISITED';
    bool isSaving = false;
    String? errorMessage;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('$_activeGroupName の聖地ピンを追加'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '場所名（例: 横浜アリーナ、MVロケ地）'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'VISITED', label: Text('行った！'), icon: Icon(Icons.check_circle)),
                  ButtonSegment(value: 'WANT_TO_GO', label: Text('行きたい'), icon: Icon(Icons.star)),
                ],
                selected: {status},
                onSelectionChanged: (val) => setDialogState(() => status = val.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: memoCtrl,
                decoration: const InputDecoration(labelText: '思い出メモ（任意）'),
                maxLines: 2,
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(errorMessage!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('キャンセル')),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final groupId = _activeGroupId;
                      if (nameCtrl.text.trim().isEmpty || groupId == null) return;
                      setDialogState(() {
                        isSaving = true;
                        errorMessage = null;
                      });
                      try {
                        await widget.api.createPin(
                          groupId: groupId,
                          placeName: nameCtrl.text.trim(),
                          lat: point.latitude,
                          lng: point.longitude,
                          status: status,
                          memo: memoCtrl.text.trim().isEmpty ? null : memoCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadPinsAndRankings();
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          errorMessage = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: const Text('保存する'),
            ),
          ],
        ),
      ),
    );
  }

  void _showPinDetail(Map<String, dynamic> pin) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(
                  label: Text(pin['status'] == 'VISITED' ? '訪問済み' : '行きたい'),
                  backgroundColor: widget.themeColor.withValues(alpha: 0.2),
                ),
                const SizedBox(width: 8),
                Text('by ${pin['username']}', style: const TextStyle(color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 8),
            Text(pin['place_name'], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (pin['memo'] != null) ...[
              const SizedBox(height: 8),
              Text(pin['memo']),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    await widget.api.toggleLike(pin['id']);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _loadPinsAndRankings();
                  },
                  icon: const Icon(Icons.favorite),
                  label: Text('いいね (${pin['likes_count']})'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final daysCount = _activeOshi == null
        ? null
        : DateTime.now().difference(DateTime.parse(_activeOshi!['started_at'] as String)).inDays + 1;
    final groupName = _activeOshi?['group_name'] ?? _selectedGroup?['name'] ?? 'OshiMap';
    final memberName = _activeOshi?['member_name'];
    final title = memberName == null ? '$groupName' : '$groupName ($memberName)';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: widget.themeColor.withValues(alpha: 0.15),
        title: Row(
          children: [
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
            if (daysCount != null) ...[
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: widget.themeColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  '推してから $daysCount 日目',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ),
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          // タブ1: 聖地マップ
          Stack(
            children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: const LatLng(35.6580, 139.7016), // 渋谷周辺
                  initialZoom: 11.5,
                  onTap: (_, point) => _showAddPinDialog(point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.starwarsk.oshimap',
                  ),
                  MarkerLayer(
                    markers: _pins.map((pin) {
                      final isVisited = pin['status'] == 'VISITED';
                      return Marker(
                        point: LatLng(pin['latitude'], pin['longitude']),
                        width: 44,
                        height: 44,
                        child: GestureDetector(
                          onTap: () => _showPinDetail(pin),
                          child: Icon(
                            isVisited ? Icons.location_on : Icons.star_rounded,
                            color: isVisited ? widget.themeColor : Colors.amber,
                            size: 40,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Text(
                      '地図の好きな場所をタップして「$_activeGroupName」の聖地・思い出ピンを追加！',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // タブ2: 推しグループ対抗ユーザー数チャート
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('推しグループ対抗 ファン数チャート', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ..._rankings.map((item) {
                final color = hexToColor(item['theme_color_hex']);
                return Card(
                  child: ListTile(
                    leading: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.grey.shade400)),
                      child: CircleAvatar(backgroundColor: color, child: const Icon(Icons.music_note, color: Colors.white)),
                    ),
                    title: Text(item['group_name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                    trailing: Text('${item['fan_count']} 人', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                );
              }),
            ],
          ),

          // タブ3: 推し設定・テーマ変更
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('マイ推し一覧 (${_userOshis.length} / $_maxOshiSlots 枠)', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ..._userOshis.map((oshi) {
                final selected = _activeOshi?['id'] == oshi['id'];
                final color = hexToColor((oshi['member_color_hex'] ?? oshi['group_theme_color_hex']) as String);
                final member = oshi['member_name'];
                return Card(
                  color: selected ? color.withValues(alpha: 0.2) : null,
                  child: ListTile(
                    leading: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.grey.shade400)),
                      child: CircleAvatar(backgroundColor: color),
                    ),
                    title: Text(oshi['group_name'] as String),
                    subtitle: Text(member == null ? '箱推し（グループ全体）' : member as String),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (selected) const Icon(Icons.check_circle),
                        IconButton(
                          icon: const Icon(Icons.edit),
                          tooltip: '編集',
                          onPressed: () => _showOshiDialog(oshi: oshi),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete),
                          tooltip: '削除',
                          onPressed: () => _deleteOshi(oshi),
                        ),
                      ],
                    ),
                    onTap: () async {
                      _selectOshi(oshi);
                      await _loadPinsAndRankings();
                    },
                  ),
                );
              }),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _userOshis.length >= _maxOshiSlots || _groups.isEmpty
                    ? null
                    : () => _showOshiDialog(),
                icon: const Icon(Icons.add),
                label: const Text('新しい推しを追加'),
              ),
              const Divider(),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: widget.onLogout,
                  icon: const Icon(Icons.logout),
                  label: const Text('ログアウト'),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          setState(() => _tabIndex = idx);
          _loadPinsAndRankings();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map), label: '推しマップ'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: '対抗チャート'),
          NavigationDestination(icon: Icon(Icons.favorite), label: '推し設定'),
        ],
      ),
    );
  }
}