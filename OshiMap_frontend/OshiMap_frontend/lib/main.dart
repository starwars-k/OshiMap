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
  Color _themeColor = const Color(0xFFFF69B4);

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
  Map<String, dynamic>? _selectedGroup;
  List<dynamic> _pins = [];
  List<dynamic> _rankings = [];
  final DateTime _oshiStartDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final groups = await widget.api.getGroups();
    if (groups.isNotEmpty) {
      setState(() {
        _groups = groups;
        _selectedGroup = groups.first as Map<String, dynamic>;
      });
      widget.onThemeColorChanged(hexToColor(_selectedGroup!['theme_color_hex'] as String));
      await _loadPinsAndRankings();
    }
  }

  Future<void> _loadPinsAndRankings() async {
    if (_selectedGroup == null) return;
    final pins = await widget.api.getPins(_selectedGroup!['id'] as int);
    final rankings = await widget.api.getGroupRankings();
    setState(() {
      _pins = pins;
      _rankings = rankings;
    });
  }

  void _showAddPinDialog(LatLng point) {
    final nameCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    String status = 'VISITED';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${_selectedGroup?['name']} の聖地ピンを追加'),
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
                  ButtonSegment<String>(value: 'VISITED', label: Text('行った！'), icon: Icon(Icons.check_circle)),
                  ButtonSegment<String>(value: 'WANT_TO_GO', label: Text('行きたい'), icon: Icon(Icons.star)),
                ],
                selected: <String>{status},
                onSelectionChanged: (val) => setDialogState(() => status = val.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: memoCtrl,
                decoration: const InputDecoration(labelText: '思い出メモ（任意）'),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('キャンセル')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || _selectedGroup == null) return;
                await widget.api.createPin(
                  groupId: _selectedGroup!['id'] as int,
                  placeName: nameCtrl.text.trim(),
                  lat: point.latitude,
                  lng: point.longitude,
                  status: status,
                  memo: memoCtrl.text.trim().isEmpty ? null : memoCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadPinsAndRankings();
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
            Text(pin['place_name'] as String, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (pin['memo'] != null) ...[
              const SizedBox(height: 8),
              Text(pin['memo'] as String),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    await widget.api.toggleLike(pin['id'] as int);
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
    final daysCount = DateTime.now().difference(_oshiStartDate).inDays + 1;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: widget.themeColor.withValues(alpha: 0.15),
        title: Row(
          children: [
            Text((_selectedGroup?['name'] as String?) ?? 'OshiMap', style: const TextStyle(fontWeight: FontWeight.bold)),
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
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'ログアウト',
            onPressed: widget.onLogout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          Stack(
            children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: const LatLng(35.6580, 139.7016),
                  initialZoom: 11.5,
                  onTap: (_, point) => _showAddPinDialog(point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.starwarsk.oshimap',
                  ),
                  MarkerLayer(
                    markers: _pins.map((item) {
                      final pin = item as Map<String, dynamic>;
                      final isVisited = pin['status'] == 'VISITED';
                      return Marker(
                        point: LatLng((pin['latitude'] as num).toDouble(), (pin['longitude'] as num).toDouble()),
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
                      '地図の好きな場所をタップして「${_selectedGroup?['name']}」の聖地・思い出ピンを追加！',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ),
            ],
          ),
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('推しグループ対抗 ファン数チャート', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ..._rankings.map((item) {
                final rank = item as Map<String, dynamic>;
                final color = hexToColor(rank['theme_color_hex'] as String);
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: color, child: const Icon(Icons.music_note, color: Colors.white)),
                    title: Text(rank['group_name'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                    trailing: Text('${rank['fan_count']} 人', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                );
              }),
            ],
          ),
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('推しグループを選択（テーマカラー連動）', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ..._groups.map((item) {
                final g = item as Map<String, dynamic>;
                final selected = _selectedGroup?['id'] == g['id'];
                return Card(
                  color: selected ? hexToColor(g['theme_color_hex'] as String).withValues(alpha: 0.2) : null,
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: hexToColor(g['theme_color_hex'] as String)),
                    title: Text(g['name'] as String),
                    subtitle: Text((g['agency_category'] as String?) ?? ''),
                    trailing: selected ? const Icon(Icons.check_circle) : null,
                    onTap: () async {
                      setState(() => _selectedGroup = g);
                      widget.onThemeColorChanged(hexToColor(g['theme_color_hex'] as String));
                      await widget.api.addUserOshi(g['id'] as int, _oshiStartDate.toIso8601String().split('T').first);
                      await _loadPinsAndRankings();
                    },
                  ),
                );
              }),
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