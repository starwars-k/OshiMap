// ignore: deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'globe_map_widget.dart';
import 'oshipedia_screen.dart';
import 'profile_tab.dart';
import 'settings_screen.dart';

void main() {
  runApp(const OshiMapApp());
}

Color hexToColor(String hex) {
  final buffer = StringBuffer();
  if (hex.length == 6 || hex.length == 7) buffer.write('ff');
  buffer.write(hex.replaceFirst('#', ''));
  return Color(int.parse(buffer.toString(), radix: 16));
}

class _ExpenseDonutPainter extends CustomPainter {
  final List<int> values;
  final List<Color> colors;

  const _ExpenseDonutPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<int>(0, (sum, value) => sum + value);
    if (total == 0) return;
    final radius = math.min(size.width, size.height) / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius - 12);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28
      ..strokeCap = StrokeCap.butt;
    double startAngle = -math.pi / 2;
    for (var index = 0; index < values.length; index++) {
      final sweep = values[index] / total * math.pi * 2;
      if (sweep <= 0) continue;
      paint.color = colors[index % colors.length];
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _ExpenseDonutPainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.colors != colors;
  }
}

class OshiGroupCarousel extends StatelessWidget {
  final List<dynamic> groups;
  final int? activeGroupId;
  final ValueChanged<JsonMap> onSelected;
  final Color themeColor;

  const OshiGroupCarousel({
    super.key,
    required this.groups,
    required this.activeGroupId,
    required this.onSelected,
    required this.themeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'マイ推しグループ',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFF8FAFC),
                ),
              ),
            ),
            const Text(
              'グループを選択',
              style: TextStyle(fontSize: 12, color: Color(0xFFCBD5E1)),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 108,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: groups.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final group = Map<String, dynamic>.from(groups[index] as Map);
              final id = (group['id'] as num).toInt();
              final name = group['name']?.toString() ?? '';
              final iconUrl = group['icon_url']?.toString() ?? '';
              final groupColor = themeColor;
              final selected = id == activeGroupId;
              return GestureDetector(
                onTap: () => onSelected(group),
                child: SizedBox(
                  width: 76,
                  height: 104,
                  child: Column(
                    children: [
                      Container(
                        width: 76,
                        height: 76,
                        padding: selected
                            ? const EdgeInsets.all(3)
                            : EdgeInsets.zero,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: selected
                              ? [
                                  BoxShadow(
                                    color: themeColor.withValues(alpha: 0.72),
                                    blurRadius: 16,
                                    spreadRadius: 2,
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipOval(
                          child: iconUrl.isNotEmpty
                              ? Image.network(iconUrl, fit: BoxFit.cover)
                              : Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        groupColor,
                                        groupColor.withValues(alpha: 0.55),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    name.isEmpty
                                        ? '?'
                                        : name.substring(
                                            0,
                                            name.runes.length == 0 ? 0 : 1,
                                          ),
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 76,
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TimelinePhotoCarousel extends StatefulWidget {
  final List<String> photos;
  final Color themeColor;
  const _TimelinePhotoCarousel({
    required this.photos,
    required this.themeColor,
  });

  @override
  State<_TimelinePhotoCarousel> createState() => _TimelinePhotoCarouselState();
}

class _TimelinePhotoCarouselState extends State<_TimelinePhotoCarousel> {
  int photoIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 280,
          child: PageView.builder(
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => photoIndex = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: GestureDetector(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => Dialog(
                      child: InteractiveViewer(
                        child: Image.network(widget.photos[i]),
                      ),
                    ),
                  ),
                  child: Image.network(widget.photos[i], fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            widget.photos.length,
            (i) => Container(
              width: i == photoIndex ? 16 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: i == photoIndex
                    ? widget.themeColor
                    : Colors.grey.shade400,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class OshiMapApp extends StatefulWidget {
  const OshiMapApp({super.key});

  @override
  State<OshiMapApp> createState() => _OshiMapAppState();
}

class _OshiMapAppState extends State<OshiMapApp> {
  static const List<String> _onboardingPresetNames = [
    'FRUITS ZIPPER',
    'CANDY TUNE',
    'SWEET STEADY',
    'CUTIE STREET',
    'SixTONES',
    'なにわ男子',
    'King & Prince',
    'timelesz',
    'Hey! Say! JUMP',
    'WEST.',
    'Travis Japan',
    'Aぇ! group',
    '嵐',
    'M!LK',
    '超特急',
    'DISH//',
    'SUPER★DRAGON',
    'さくらしめじ',
    "ONE N' ONLY",
    '原因は自分にある。',
    'BUDDiiS',
    'ICEx',
    'Lienel',
    'Mrs. GREEN APPLE',
    'RADWIMPS',
    'SEKAI NO OWARI',
    'Official髭男dism',
    'King Gnu',
    'back number',
    'YOASOBI',
    'BUMP OF CHICKEN',
    'ONE OK ROCK',
    '米津玄師',
    'Ado',
    'あいみょん',
    'Vaundy',
    '藤井風',
    '優里',
    '乃木坂46',
    '櫻坂46',
    '日向坂46',
    'NiziU',
    'Snow Man',
    'Aimer',
    'Creepy Nuts',
    'ずっと真夜中でいいのに。',
    'ヨルシカ',
    'サザンオールスターズ',
    'スピッツ',
    'Perfume',
    'TWICE',
    'IVE',
    'LE SSERAFIM',
  ];

  final ApiClient _api = ApiClient();
  bool _isLoggedIn = false;
  bool _loading = true;
  bool _hasLoadedOshis = false;
  bool _isOnboardingSubmitting = false;
  JsonMap? _selectedOnboardingGroup;
  List<JsonMap> _onboardingInitialGroups = [];
  List<JsonMap> _onboardingDisplayedGroups = [];
  final Map<String, String> _onboardingPhotoCache = {};
  final Set<String> _onboardingPhotoRequests = {};
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final TextEditingController _onboardingSearchController =
      TextEditingController();
  Timer? _onboardingSearchDebounce;
  int _onboardingSearchRequestSeq = 0;
  bool _isForcingLogout = false;
  bool _bootstrapLoading = false;
  bool _bootstrapError = false;
  String _bootstrapErrorMessage = '';
  bool _warmServerStatus = false;
  Timer? _bootstrapTimer;
  Color _themeColor = const Color(0xFFFF69B4); // デフォルト: M!LKピンク
  String _wallpaper = 'default';
  int _oshiActivityTab = 5;
  Map<int, bool> _activityTabVisible = {
    0: true,
    1: true,
    2: true,
    3: true,
    4: true,
  };
  int? _expenseFilterGroupId;
  String _expensePeriodMode = 'all';
  int _expenseFilterYear = DateTime.now().year;
  int _expenseFilterMonth = DateTime.now().month;
  DateTime _onboardingStartedAt = DateTime.now();
  JsonMap? _me;
  JsonMap? _activeOshi;
  bool _isDarkMode = true;
  bool _mapManuallyDragged = false;
  List<dynamic> _todos = [];
  List<dynamic> _expenses = [];
  List<dynamic> _groups = [];
  List<JsonMap> _userOshis = [];
  List<JsonMap> _liveCounters = [];
  int _maxOshiSlots = 0;
  int _tabIndex = 1;
  final GlobeMapController _globeController = GlobeMapController();
  int? get _activeGroupId => _userOshis.isEmpty
      ? null
      : (_userOshis.first['group_id'] as num?)?.toInt();

  @override
  void initState() {
    super.initState();
    _api.warmupHealth();
    _checkLogin();
  }

  Future<void> _checkLogin() async {
    final token = await _api.getToken();
    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool('is_dark_mode') ?? true;
    if (token != null) {
      final cachedMe = prefs.getString('cached_me');
      final cachedOshis = prefs.getString('cached_user_oshis');
      JsonMap? me;
      List<JsonMap> oshis = [];
      if (cachedMe != null) {
        try {
          final decoded = jsonDecode(cachedMe);
          if (decoded is Map) {
            final candidate = Map<String, dynamic>.from(decoded);
            if (ApiClient.isValidUserData(candidate)) me = candidate;
          }
        } catch (_) {}
      }
      if (me == null) await prefs.remove('cached_me');
      if (cachedOshis != null) {
        try {
          final decoded = jsonDecode(cachedOshis);
          if (decoded is List) {
            oshis = decoded
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _isLoggedIn = true;
          _me = me;
          _userOshis = oshis;
          _activeOshi = oshis.isEmpty ? null : oshis.first;
          _hasLoadedOshis = true;
          _loading = me == null || oshis.isEmpty;
          _bootstrapLoading = me == null || oshis.isEmpty;
        });
      }
      await _bootstrapStartup();
    } else {
      if (mounted)
        setState(() {
          _isLoggedIn = false;
          _loading = false;
          _hasLoadedOshis = false;
          _me = null;
          _activeOshi = null;
          _userOshis = [];
        });
    }
  }

  void _startBootstrapOverlay() {
    _bootstrapTimer?.cancel();
    _warmServerStatus = false;
    setState(() {
      _bootstrapLoading = true;
      _bootstrapError = false;
      _bootstrapErrorMessage = '';
    });
    _bootstrapTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _warmServerStatus = true);
    });
  }

  Future<void> _forceReturnToLogin(String message) async {
    if (_isForcingLogout) return;
    _isForcingLogout = true;
    _bootstrapTimer?.cancel();
    _onboardingSearchDebounce?.cancel();
    _onboardingSearchRequestSeq++;
    try {
      await _api.clearAuthSessionCache();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _bootstrapLoading = false;
        _bootstrapError = false;
        _bootstrapErrorMessage = '';
        _warmServerStatus = false;
        _isLoggedIn = false;
        _me = null;
        _activeOshi = null;
        _groups = [];
        _expenses = [];
        _todos = [];
        _userOshis = [];
        _liveCounters = [];
        _hasLoadedOshis = false;
        _isOnboardingSubmitting = false;
        _selectedOnboardingGroup = null;
        _onboardingInitialGroups = [];
        _onboardingDisplayedGroups = [];
        _onboardingSearchController.clear();
        _maxOshiSlots = 0;
        _tabIndex = 1;
        _oshiActivityTab = 5;
        _expenseFilterGroupId = null;
        _onboardingStartedAt = DateTime.now();
        _wallpaper = 'default';
        _onboardingPhotoCache.clear();
        _onboardingPhotoRequests.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.clearSnackBars();
        messenger?.showSnackBar(SnackBar(content: Text(message)));
        _isForcingLogout = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _bootstrapLoading = false;
          _isLoggedIn = false;
          _me = null;
          _activeOshi = null;
          _userOshis = [];
          _groups = [];
          _hasLoadedOshis = false;
        });
      }
      _isForcingLogout = false;
    }
  }

  Future<void> _bootstrapStartup() async {
    _startBootstrapOverlay();
    try {
      final results = await Future.wait<Object>([
        _api.getMe(),
        _api.getUserOshis(),
        _api.getGroups(),
      ]);
      final me = results[0] as JsonMap;
      if (!ApiClient.isValidUserData(me)) {
        await _forceReturnToLogin(
          'ユーザー情報を読み込めなかったため、ログイン画面に戻りました。再度ログインしてください。',
        );
        return;
      }
      final oshis = (results[1] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final groups = (results[2] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_me', jsonEncode(me));
      await prefs.setString('cached_user_oshis', jsonEncode(oshis));
      final appTheme = me['app_theme_color']?.toString();
      if (appTheme != null && appTheme.isNotEmpty)
        _updateThemeColor(hexToColor(appTheme));
      if (!mounted) return;
      final mergedOnboardingGroups = _mergeOnboardingPresetGroups(groups);
      setState(() {
        _me = me;
        _userOshis = oshis;
        _activeOshi = oshis.isEmpty ? null : oshis.first;
        _groups = results[2] as List<dynamic>;
        _onboardingInitialGroups = mergedOnboardingGroups;
        _onboardingDisplayedGroups = mergedOnboardingGroups;
        _hasLoadedOshis = true;
        _isLoggedIn = true;
        _loading = false;
      });
      await prefs.setInt(
        'active_oshi_group_id',
        oshis.isEmpty ? 0 : ((oshis.first['group_id'] as num?)?.toInt() ?? 0),
      );
      if (!mounted) return;
      setState(() => _bootstrapLoading = false);
      _bootstrapTimer?.cancel();
    } catch (error) {
      await _forceReturnToLogin('ユーザー情報を読み込めなかったため、ログイン画面に戻りました。再度ログインしてください。');
    } finally {
      _bootstrapTimer?.cancel();
      if (mounted) {
        setState(() {
          _bootstrapLoading = false;
          _loading = false;
          _warmServerStatus = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _bootstrapTimer?.cancel();
    _onboardingSearchDebounce?.cancel();
    _onboardingSearchController.dispose();
    super.dispose();
  }

  void _updateThemeColor(Color color) {
    setState(() => _themeColor = color);
  }

  List<JsonMap> _mergeOnboardingPresetGroups(List<JsonMap> groups) {
    final merged = <JsonMap>[];
    final indexByName = <String, int>{};

    for (final group in groups) {
      final name = group['name']?.toString().trim() ?? '';
      final key = _normalizeOshiGroupName(name);
      if (name.isEmpty || key.isEmpty) continue;
      final id = _positiveIdFromJsonMap(group);
      final existingIndex = indexByName[key];
      if (existingIndex == null) {
        indexByName[key] = merged.length;
        merged.add(group);
      } else {
        final existingId = _positiveIdFromJsonMap(merged[existingIndex]);
        if (existingId <= 0 && id > 0) merged[existingIndex] = group;
      }
    }

    for (final presetName in _onboardingPresetNames) {
      final key = _normalizeOshiGroupName(presetName);
      if (!indexByName.containsKey(key)) {
        indexByName[key] = merged.length;
        merged.add(<String, dynamic>{'name': presetName, 'id': null});
      }
    }
    return merged;
  }

  void _onOnboardingSearchChanged(String value) {
    _onboardingSearchDebounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _onboardingSearchRequestSeq++;
      setState(() {
        _onboardingDisplayedGroups = List<JsonMap>.from(
          _onboardingInitialGroups,
        );
      });
      return;
    }
    String norm(String name) =>
        name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    JsonMap preferPositiveId(JsonMap a, JsonMap b) =>
        _positiveIdFromJsonMap(a) > 0
        ? a
        : (_positiveIdFromJsonMap(b) > 0 ? b : a);
    List<JsonMap> dedupeFiltered(List<JsonMap> source) {
      final normalizedQuery = norm(query);
      final byName = <String, JsonMap>{};
      for (final group in source) {
        final name = group['name']?.toString() ?? '';
        final normalizedName = norm(name);
        if (!normalizedName.contains(normalizedQuery)) continue;
        final existing = byName[normalizedName];
        byName[normalizedName] = existing == null
            ? group
            : preferPositiveId(existing, group);
      }
      return byName.values.toList();
    }

    final local = dedupeFiltered([
      ..._onboardingInitialGroups,
      ..._groups.whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
    ]);
    setState(() => _onboardingDisplayedGroups = local);
    final requestSeq = ++_onboardingSearchRequestSeq;
    _onboardingSearchDebounce = Timer(
      const Duration(milliseconds: 250),
      () async {
        try {
          final results = await _api.searchRealOshiGroups(query);
          if (!mounted || requestSeq != _onboardingSearchRequestSeq) return;
          setState(
            () => _onboardingDisplayedGroups = dedupeFiltered(<JsonMap>[
              ...local,
              ...results,
            ]),
          );
        } catch (_) {
          if (!mounted || requestSeq != _onboardingSearchRequestSeq) return;
        }
      },
    );
  }

  Future<void> _resolveOnboardingGroupPhoto(JsonMap group) async {
    final name = group['name']?.toString().trim() ?? '';
    if (name.isEmpty) return;
    final cacheKey = name.toLowerCase();
    if (_onboardingPhotoCache.containsKey(cacheKey) ||
        _onboardingPhotoRequests.contains(cacheKey)) {
      return;
    }
    _onboardingPhotoRequests.add(cacheKey);
    try {
      final candidates = await _api.searchRealOshiGroups(name);
      JsonMap? match;
      for (final candidate in candidates) {
        final candidateName =
            candidate['name']?.toString().trim().toLowerCase() ?? '';
        if (candidateName == cacheKey) {
          match = candidate;
          break;
        }
      }
      if (match == null) {
        for (final candidate in candidates) {
          final candidateName =
              candidate['name']?.toString().trim().toLowerCase() ?? '';
          if (candidateName.isNotEmpty &&
              (candidateName.contains(cacheKey) ||
                  cacheKey.contains(candidateName))) {
            match = candidate;
            break;
          }
        }
      }
      final rawUrl = match?['icon_url']?.toString();
      final photoUrl = _api.resolveImageUrl(rawUrl);
      if (!mounted || photoUrl.isEmpty) return;
      group['icon_url'] = photoUrl;
      _onboardingPhotoCache[cacheKey] = photoUrl;
      setState(() {});
    } catch (_) {
    } finally {
      _onboardingPhotoRequests.remove(cacheKey);
    }
  }

  int _positiveIdFromJsonMap(Map<String, dynamic> data) {
    final candidates = <Object?>[
      data['id'],
      data['group_id'],
      if (data['data'] is Map)
        Map<String, dynamic>.from(data['data'] as Map)['id'],
      if (data['data'] is Map)
        Map<String, dynamic>.from(data['data'] as Map)['group_id'],
      if (data['group'] is Map)
        Map<String, dynamic>.from(data['group'] as Map)['id'],
      if (data['data'] is Map && (data['data'] as Map)['group'] is Map)
        Map<String, dynamic>.from((data['data'] as Map)['group'] as Map)['id'],
    ];
    for (final value in candidates) {
      final parsed = value is num
          ? value.toInt()
          : int.tryParse(value?.toString().trim() ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return 0;
  }

  bool _isRecoverableDuplicateOshi(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('409') ||
        message.contains('conflict') ||
        message.contains('duplicate') ||
        message.contains('already') ||
        message.contains('既に') ||
        message.contains('登録済');
  }

  String _normalizeOshiGroupName(String name) {
    return name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  Future<void> _completeOnboarding() async {
    if (_isOnboardingSubmitting) return;
    if (_selectedOnboardingGroup == null) {
      const message = 'グループが選択されていません';
      debugPrint('Onboarding submission failed: $message');
      _scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
      _scaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text(message)),
      );
      return;
    }

    if (!mounted) return;
    setState(() => _isOnboardingSubmitting = true);
    try {
      final rawSelected = _selectedOnboardingGroup!;
      final name = rawSelected['name']?.toString().trim() ?? '';
      if (name.isEmpty) throw Exception('グループ名を取得できませんでした');

      final selectedId = _positiveIdFromJsonMap(rawSelected);
      final selected = <String, dynamic>{
        'name': name,
        'summary': rawSelected['summary']?.toString().trim() ?? '',
        'icon_url': rawSelected['icon_url']?.toString(),
        'id': selectedId > 0 ? selectedId : null,
      };
      int groupId = selectedId;

      if (groupId <= 0) {
        final normalizedName = _normalizeOshiGroupName(name);
        final backendCandidates = <Map<String, dynamic>>[
          ..._onboardingInitialGroups,
          ..._onboardingDisplayedGroups,
          ..._groups.whereType<Map>().map(
            (group) => Map<String, dynamic>.from(group),
          ),
        ];
        for (final group in backendCandidates) {
          final candidateName = group['name']?.toString() ?? '';
          if (_normalizeOshiGroupName(candidateName) == normalizedName) {
            final existingId = _positiveIdFromJsonMap(group);
            if (existingId > 0) {
              groupId = existingId;
              break;
            }
          }
        }
      }

      if (groupId <= 0) {
        try {
          final created = await _api.createRealOshiGroup(
            name: name,
            summary: selected['summary']?.toString(),
            iconUrl: selected['icon_url']?.toString(),
          );
          groupId = _positiveIdFromJsonMap(created);
          if (groupId > 0) selected['id'] = groupId;
        } catch (_) {
          // Continue to the fresh list lookup below.
        }
      }

      var fetchedCount = 0;
      if (groupId <= 0) {
        final fetchedGroups = await _api.getGroups();
        fetchedCount = fetchedGroups.length;
        final normalizedName = _normalizeOshiGroupName(name);
        for (final group in fetchedGroups) {
          if (group is Map) {
            final candidateName = group['name']?.toString() ?? '';
            if (_normalizeOshiGroupName(candidateName) == normalizedName) {
              final existingId = _positiveIdFromJsonMap(
                Map<String, dynamic>.from(group),
              );
              if (existingId > 0) {
                groupId = existingId;
                selected['id'] = existingId;
                break;
              }
            }
          }
        }
      }
      if (groupId <= 0) {
        throw Exception(
          'グループは既に存在しますが、再取得した一覧からIDを取得できませんでした。再取得件数: $fetchedCount件, 対象: $name',
        );
      }
      if (groupId <= 0) {
        throw Exception('有効なグループIDを取得できませんでした');
      }

      if (selected['summary']?.toString().trim().isEmpty != false ||
          selected['icon_url']?.toString().trim().isEmpty != false) {
        final backendCandidates = await _api.searchRealOshiGroups(name);
        for (final candidate in backendCandidates) {
          if (candidate['name']?.toString().trim().toLowerCase() ==
              name.toLowerCase()) {
            final existingId = _positiveIdFromJsonMap(candidate);
            if (existingId > 0) {
              groupId = existingId;
              selected['id'] = existingId;
              selected['summary'] =
                  candidate['summary']?.toString().trim() ??
                  selected['summary'];
              selected['icon_url'] =
                  candidate['icon_url']?.toString() ?? selected['icon_url'];
              break;
            }
          }
        }
      }

      final startedAt =
          '${_onboardingStartedAt.year.toString().padLeft(4, '0')}-${_onboardingStartedAt.month.toString().padLeft(2, '0')}-${_onboardingStartedAt.day.toString().padLeft(2, '0')}';

      var fetchedOshis = (await _api.getUserOshis())
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .cast<JsonMap>()
          .toList();
      var alreadyRegistered = fetchedOshis.any(
        (oshi) => _positiveIdFromJsonMap(oshi) == groupId,
      );

      if (!alreadyRegistered) {
        try {
          await _api.addUserOshi(
            groupId,
            startedAt: startedAt,
            isPrimary: true,
          );
        } catch (error) {
          if (_isRecoverableDuplicateOshi(error)) {
            alreadyRegistered = true;
          } else {
            rethrow;
          }
        }
      }

      final refreshed = (await _api.getUserOshis())
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .cast<JsonMap>()
          .toList();
      if (refreshed.isNotEmpty) fetchedOshis = refreshed;

      JsonMap? activeOshiGroup;
      for (final oshi in fetchedOshis) {
        if (_positiveIdFromJsonMap(oshi) == groupId) {
          activeOshiGroup = oshi;
          break;
        }
      }
      activeOshiGroup ??= <String, dynamic>{
        'group_id': groupId,
        'group_name': name,
        'started_at': startedAt,
        'is_primary': true,
      };

      fetchedOshis.removeWhere(
        (oshi) => _positiveIdFromJsonMap(oshi) == groupId,
      );
      fetchedOshis.insert(0, activeOshiGroup);

      final me = await _api.getMe();
      if (!ApiClient.isValidUserData(me) && _me == null) {
        throw Exception('ユーザー情報を読み込めませんでした（HTTP 401 またはセッション切れ）');
      }
      final cacheMe = ApiClient.isValidUserData(me) ? me : _me;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_me', jsonEncode(cacheMe));
      await prefs.setString('cached_user_oshis', jsonEncode(fetchedOshis));
      await prefs.setInt('active_oshi_group_id', groupId);

      if (!mounted) return;
      setState(() {
        if (cacheMe != null) _me = cacheMe;
        _userOshis = fetchedOshis;
        _groups = <dynamic>[
          ..._groups,
          if (!(_groups as List<dynamic>).any(
            (group) =>
                group is Map &&
                (group['id'] is num && (group['id'] as num).toInt() == groupId),
          ))
            selected,
        ];
        _activeOshi = activeOshiGroup;
        _selectedOnboardingGroup = null;
        _tabIndex = 1;
        _hasLoadedOshis = true;
      });
    } catch (error, stackTrace) {
      debugPrint('Onboarding submission exception: $error\n$stackTrace');
      if (!mounted) return;
      final message = error.toString().replaceFirst(
        RegExp(r'^Exception:\\s*'),
        '',
      );
      _scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
      _scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Text('推しグループの設定に失敗しました: $message'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOnboardingSubmitting = false);
      }
    }
  }

  Widget _buildOshiOnboardingScreen() {
    final background = _isDarkMode
        ? const Color(0xFF080B16)
        : const Color(0xFFFFFFFF);
    final surface = _isDarkMode
        ? const Color(0xFF11172B)
        : const Color(0xFFFFFFFF);
    final primary = _isDarkMode
        ? const Color(0xFFF8FAFC)
        : const Color(0xFF0F172A);
    final secondary = _isDarkMode
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF475569);
    final border = _isDarkMode
        ? const Color(0xFF334155)
        : const Color(0xFFCBD5E1);
    final selected = _selectedOnboardingGroup;
    final username = (_me?['username']?.toString().trim().isNotEmpty ?? false)
        ? _me!['username'].toString().trim()
        : 'ユーザー';

    Widget photoItem(JsonMap group) {
      final name = group['name']?.toString() ?? '';
      final cacheKey = name.trim().toLowerCase();
      var iconUrl =
          _onboardingPhotoCache[cacheKey] ??
          _api.resolveImageUrl(group['icon_url']?.toString());
      if (iconUrl.isEmpty) {
        iconUrl = '';
        _resolveOnboardingGroupPhoto(group);
      }
      final isSelected =
          selected != null &&
          ((selected['id'] != null && selected['id'] == group['id']) ||
              (selected['name']?.toString() == name));
      return GestureDetector(
        onTap: () => setState(() {
          final cleanName = group['name']?.toString().trim() ?? '';
          if (cleanName.isEmpty) return;
          final id = (group['id'] as num?)?.toInt();
          _selectedOnboardingGroup = <String, dynamic>{
            'id': id != null && id > 0 ? id : null,
            'name': cleanName,
            'summary': group['summary']?.toString().trim() ?? '',
            'icon_url': group['icon_url']?.toString(),
          };
        }),
        child: SizedBox(
          width: 76,
          height: 104,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: isSelected
                          ? Border.all(color: _themeColor, width: 3)
                          : Border.all(color: Colors.transparent, width: 3),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: _themeColor.withValues(alpha: 0.42),
                                blurRadius: 14,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                    padding: const EdgeInsets.all(2),
                    child: ClipOval(
                      child: iconUrl.isNotEmpty
                          ? Image.network(
                              iconUrl,
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      _themeColor,
                                      _themeColor.withValues(alpha: 0.55),
                                    ],
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  name.isEmpty
                                      ? '?'
                                      : String.fromCharCode(name.runes.first),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    _themeColor,
                                    _themeColor.withValues(alpha: 0.55),
                                  ],
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                name.isEmpty
                                    ? '?'
                                    : String.fromCharCode(name.runes.first),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                    ),
                  ),
                  if (isSelected)
                    Positioned(
                      right: -2,
                      top: 0,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: _themeColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: background, width: 2),
                        ),
                        child: const Icon(
                          Icons.check,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: 76,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: primary,
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    constraints: const BoxConstraints(maxWidth: 280),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _themeColor.withValues(
                        alpha: _isDarkMode ? 0.14 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _themeColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_outline,
                          size: 16,
                          color: _themeColor,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _themeColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '推しグループを選ぼう',
                    style: TextStyle(
                      color: primary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'まずは1つ選んで推しマップをはじめましょう',
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _onboardingSearchController,
                    onChanged: _onOnboardingSearchChanged,
                    style: TextStyle(color: primary),
                    decoration: InputDecoration(
                      hintText: 'グループ名を検索...',
                      hintStyle: TextStyle(color: secondary),
                      filled: true,
                      fillColor: surface,
                      prefixIcon: Icon(Icons.search, color: secondary),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: _themeColor, width: 2),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 18,
                    runSpacing: 12,
                    children: _onboardingDisplayedGroups
                        .map(photoItem)
                        .toList(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                12 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _onboardingStartedAt,
                        firstDate: DateTime(1990),
                        lastDate: DateTime.now(),
                      );
                      if (date != null && mounted) {
                        setState(() => _onboardingStartedAt = date);
                      }
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '推し始めた日',
                            style: TextStyle(
                              color: primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${_onboardingStartedAt.year.toString().padLeft(4, '0')}-${_onboardingStartedAt.month.toString().padLeft(2, '0')}-${_onboardingStartedAt.day.toString().padLeft(2, '0')}',
                            style: TextStyle(color: secondary),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.calendar_today,
                            size: 18,
                            color: _themeColor,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: selected == null || _isOnboardingSubmitting
                          ? null
                          : () => unawaited(
                              _completeOnboarding().catchError((
                                Object error,
                                StackTrace stackTrace,
                              ) {
                                debugPrint(
                                  'Onboarding submit future error: $error\n$stackTrace',
                                );
                              }),
                            ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _themeColor,
                        disabledBackgroundColor: _themeColor.withValues(
                          alpha: 0.28,
                        ),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: _isDarkMode
                            ? const Color(0xFF94A3B8)
                            : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _isOnboardingSubmitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'このグループで始める',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _expenseCategories = ['チケット', 'グッズ', '遠征・交通', 'カフェ・コラボ', 'その他'];
  static const _expenseCategoryColors = [
    Color(0xFFE91E63),
    Color(0xFF42A5F5),
    Color(0xFFFFA726),
    Color(0xFF66BB6A),
    Color(0xFF7E57C2),
  ];
  Future<void> _showTodoDialog() async {}
  Future<void> _showExpenseDialog() async {}
  Future<void> _showUsernameDialog() async {}
  Future<void> _showPasswordDialog() async {}
  Future<void> _showWallpaperDialog() async {}
  Future<void> _showOshiDialog({JsonMap? oshi}) async {}
  Future<void> _deleteOshi(JsonMap oshi) async {}
  Future<void> _loadActivity() async {}
  Future<void> _loadPinsAndRankings() async {}
  void _selectOshi(JsonMap? oshi) {}
  Future<void> _showLocationInfoSheet(
    double lat,
    double lng, {
    String featureName = '',
  }) async {}

  BoxDecoration _unusedWallpaperDecoration() {
    switch (_wallpaper) {
      case 'pink_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFF5F8), Color(0xFFFFC1D8)],
          ),
        );
      case 'blue_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF3F8FF), Color(0xFFC4DCF8)],
          ),
        );
      case 'gold_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFFBF0), Color(0xFFF3D49A)],
          ),
        );
      case 'dark_stage':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF24212C), Color(0xFF15141A)],
          ),
        );
      default:
        return BoxDecoration(
          color: !_isDarkMode ? Colors.white : const Color(0xFF080B16),
        );
    }
  }

  Widget _unusedBuildTodoTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _showTodoDialog,
            icon: const Icon(Icons.add),
            label: const Text('+ 推しごとリスト追加'),
          ),
        ),
        const SizedBox(height: 8),
        ..._todos.map(
          (todo) => Card(
            child: CheckboxListTile(
              value: todo['is_completed'] as bool,
              title: Text(todo['title'] as String),
              subtitle: Text(
                todo['due_date'] == null ? '期限なし' : '期限: ${todo['due_date']}',
              ),
              secondary: IconButton(
                icon: const Icon(Icons.delete),
                onPressed: () async {
                  await _api.deleteTodo(todo['id'] as int);
                  await _loadActivity();
                },
              ),
              onChanged: (_) async {
                await _api.toggleTodo(todo['id'] as int);
                await _loadActivity();
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _unusedBuildExpenseTab() {
    final filtered = _expenseFilterGroupId == null
        ? _expenses
        : _expenses
              .where((e) => e['group_id'] == _expenseFilterGroupId)
              .toList();
    final allTotal = _expenses.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );
    final groupTotals = <int, int>{};
    for (final expense in _expenses) {
      final id = expense['group_id'] as int;
      groupTotals[id] =
          (groupTotals[id] ?? 0) + (expense['amount'] as num).toInt();
    }
    final categoryTotals = <String, int>{};
    for (final category in _expenseCategories) categoryTotals[category] = 0;
    for (final expense in filtered) {
      final category = expense['category'] as String;
      categoryTotals[category] =
          (categoryTotals[category] ?? 0) + (expense['amount'] as num).toInt();
    }
    final filteredTotal = filtered.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '全推し合算 合計金額${_expensePeriodMode == 'all'
                      ? '（すべて）'
                      : _expensePeriodMode == 'month'
                      ? '（${_expenseFilterYear}年${_expenseFilterMonth}月）'
                      : '（${_expenseFilterYear}年）'}',
                ),
                Text(
                  '¥$allTotal',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 72,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: groupTotals.entries.map((entry) {
                      String name = '';
                      for (final expense in _expenses) {
                        if (expense['group_id'] == entry.key) {
                          name = expense['group_name'] as String;
                          break;
                        }
                      }
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text('¥${entry.value}'),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        ActionChip(
          avatar: const Icon(Icons.calendar_month, size: 18),
          label: Text(
            _expensePeriodMode == 'all'
                ? '期間: すべて'
                : _expensePeriodMode == 'month'
                ? '期間: ${_expenseFilterYear}年${_expenseFilterMonth}月'
                : '期間: ${_expenseFilterYear}年',
          ),
          onPressed: _showExpensePeriodPicker,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int?>(
          initialValue: _expenseFilterGroupId,
          decoration: const InputDecoration(labelText: '表示フィルター'),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('全推し合算')),
            ..._groups.map(
              (group) => DropdownMenuItem<int?>(
                value: group['id'] as int,
                child: Text(group['name'] as String),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _expenseFilterGroupId = value),
        ),
        const SizedBox(height: 8),
        const Text('カテゴリー別割合バー', style: TextStyle(fontWeight: FontWeight.bold)),
        if (filteredTotal > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 18,
              child: Row(
                children: _expenseCategories.asMap().entries.map((entry) {
                  final amount = categoryTotals[entry.value] ?? 0;
                  if (amount == 0) return const SizedBox.shrink();
                  return Expanded(
                    flex: amount,
                    child: Container(color: _expenseCategoryColors[entry.key]),
                  );
                }).toList(),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: _expenseCategories.asMap().entries.map((entry) {
            final amount = categoryTotals[entry.value] ?? 0;
            final percent = filteredTotal == 0
                ? 0
                : (amount * 100 / filteredTotal).round();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _expenseCategoryColors[entry.key],
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Text('${entry.value} ¥$amount ($percent%)'),
              ],
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _showExpenseDialog,
            icon: const Icon(Icons.add),
            label: const Text('出費を記録'),
          ),
        ),
        ...filtered.map((expense) {
          final categoryIndex = _expenseCategories.indexOf(
            expense['category'] as String,
          );
          final color = categoryIndex >= 0
              ? _expenseCategoryColors[categoryIndex]
              : _expenseCategoryColors.last;
          return Card(
            child: ListTile(
              leading: Chip(
                label: Text(expense['category'] as String),
                backgroundColor: color.withValues(alpha: 0.25),
              ),
              title: Text(expense['title'] as String),
              subtitle: Text(
                '${expense['group_name']}  •  ${expense['spent_date']}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '¥${expense['amount']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      await _api.deleteExpense(expense['id'] as int);
                      await _loadActivity();
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _unusedBuildOshiSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'マイ推し一覧 (${_userOshis.length} / $_maxOshiSlots 枠)',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        ..._userOshis.map((oshi) {
          final selected = _activeOshi?['id'] == oshi['id'];
          final color = hexToColor(
            oshi['member_color_hex']?.toString() ?? '#EC4899',
          );
          final member = oshi['member_name'];
          return Card(
            color: selected ? color.withValues(alpha: 0.2) : null,
            child: ListTile(
              leading: CircleAvatar(backgroundColor: color),
              title: Text(oshi['group_name'] as String),
              subtitle: Text(member == null ? '箱推し（グループ全体）' : member as String),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) const Icon(Icons.check_circle),
                  IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () => _showOshiDialog(oshi: oshi),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => _deleteOshi(oshi),
                  ),
                ],
              ),
              onTap: () async {
                _selectOshi(oshi);
                await _loadActivity();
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
      ],
    );
  }

  Widget _unusedBuildActivityTab() {
    return Container(
      decoration: _wallpaperDecoration(),
      child: Column(
        children: [
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('タイムライン')),
              ButtonSegment(value: 1, label: Text('出費')),
              ButtonSegment(value: 2, label: Text('対抗チャート')),
            ],
            selected: {_oshiActivityTab},
            onSelectionChanged: (values) =>
                setState(() => _oshiActivityTab = values.first),
          ),
          Expanded(
            child: IndexedStack(
              index: _oshiActivityTab,
              children: [
                _buildTodoTab(),
                _buildExpenseTab(),
                _buildOshiSettingsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _unusedBuildSettingsTab() {
    final points = (_me?['points'] as num?)?.toInt() ?? 0;
    return Container(
      decoration: _wallpaperDecoration(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _me?['username'] as String? ?? '',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(_me?['email'] as String? ?? ''),
                  const SizedBox(height: 12),
                  Text(
                    '保有ポイント数 $points pt',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text('推し枠 (${_userOshis.length} / $_maxOshiSlots 枠)'),
                ],
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.person),
            title: const Text('ユーザーネーム変更'),
            onTap: _showUsernameDialog,
          ),
          OshipediaTransferButton(api: _api, userOshis: _userOshis),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _showPasswordDialog,
              icon: const Icon(Icons.lock),
              label: const Text('パスワード変更'),
            ),
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('ダークモード'),
                  value: _isDarkMode,
                  onChanged: (value) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('is_dark_mode', value);
                    setState(() => _isDarkMode = value);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.wallpaper),
                  title: const Text('壁紙設定'),
                  subtitle: const Text('壁紙を変更'),
                  onTap: _showWallpaperDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.logout),
              label: const Text('ログアウト'),
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _wallpaperDecoration() {
    switch (_wallpaper) {
      case 'pink_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFF5F8), Color(0xFFFFC1D8)],
          ),
        );
      case 'blue_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF3F8FF), Color(0xFFC4DCF8)],
          ),
        );
      case 'gold_grad':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFFBF0), Color(0xFFF3D49A)],
          ),
        );
      case 'dark_stage':
        return const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF24212C), Color(0xFF15141A)],
          ),
        );
      default:
        return const BoxDecoration();
    }
  }

  Widget _buildTodoTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: _showTodoDialog,
          icon: const Icon(Icons.add),
          label: const Text('+ 推しごとリスト追加'),
        ),
      ),
      ..._todos.map(
        (todo) => Card(
          child: CheckboxListTile(
            value: todo['is_completed'] as bool,
            title: Text(todo['title'] as String),
            subtitle: Text(
              todo['due_date'] == null ? '期限なし' : '期限: ${todo['due_date']}',
            ),
            secondary: IconButton(
              icon: const Icon(Icons.delete),
              onPressed: () async {
                await _api.deleteTodo(todo['id'] as int);
                await _loadActivity();
              },
            ),
            onChanged: (_) async {
              await _api.toggleTodo(todo['id'] as int);
              await _loadActivity();
            },
          ),
        ),
      ),
    ],
  );

  Future<void> _showExpensePeriodPicker() async {
    var mode = _expensePeriodMode;
    var year = _expenseFilterYear;
    var month = _expenseFilterMonth;
    final currentYear = DateTime.now().year;
    final yearsWithData = _expenses
        .map((e) {
          final date = e['spent_date']?.toString() ?? '';
          return date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null;
        })
        .whereType<int>()
        .toSet();
    final years = <int>{currentYear, ...yearsWithData};
    final yearValues =
        years.where((value) => value >= 2020 && value <= currentYear).toList()
          ..sort((a, b) => b.compareTo(a));
    if (!yearValues.contains(year)) year = currentYear;
    var yearIndex = yearValues.indexOf(year);
    if (yearIndex < 0) yearIndex = 0;
    var monthIndex = month - 1;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (popupContext) => StatefulBuilder(
        builder: (popupContext, setPickerState) {
          final surface = _isDarkMode ? const Color(0xFF111827) : Colors.white;
          final text = _isDarkMode ? Colors.white : const Color(0xFF0F172A);
          return Container(
            height: 390,
            color: surface,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _isDarkMode
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        CupertinoButton(
                          child: const Text('キャンセル'),
                          onPressed: () => Navigator.pop(popupContext),
                        ),
                        Text(
                          '期間フィルター',
                          style: TextStyle(
                            color: text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        CupertinoButton(
                          child: const Text('完了'),
                          onPressed: () {
                            setState(() {
                              _expensePeriodMode = mode;
                              _expenseFilterYear = year;
                              _expenseFilterMonth = month;
                            });
                            Navigator.pop(popupContext);
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: CupertinoSlidingSegmentedControl<String>(
                      groupValue: mode,
                      children: const {
                        'all': Text('すべて'),
                        'month': Text('月ごと'),
                        'year': Text('年ごと'),
                      },
                      onValueChanged: (value) {
                        if (value != null) {
                          setPickerState(() => mode = value);
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: mode == 'all'
                        ? Center(
                            child: Text(
                              '全期間の出費を表示します',
                              style: TextStyle(color: text),
                            ),
                          )
                        : mode == 'year'
                        ? CupertinoPicker(
                            itemExtent: 32,
                            scrollController: FixedExtentScrollController(
                              initialItem: yearIndex,
                            ),
                            onSelectedItemChanged: (index) {
                              year = yearValues[index];
                            },
                            children: yearValues
                                .map(
                                  (value) => Center(
                                    child: Text(
                                      '${value}年',
                                      style: TextStyle(color: text),
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: CupertinoPicker(
                                  itemExtent: 32,
                                  scrollController: FixedExtentScrollController(
                                    initialItem: yearIndex,
                                  ),
                                  onSelectedItemChanged: (index) =>
                                      year = yearValues[index],
                                  children: yearValues
                                      .map(
                                        (value) => Center(
                                          child: Text(
                                            '${value}年',
                                            style: TextStyle(color: text),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              Expanded(
                                child: CupertinoPicker(
                                  itemExtent: 32,
                                  scrollController: FixedExtentScrollController(
                                    initialItem: monthIndex,
                                  ),
                                  onSelectedItemChanged: (index) =>
                                      month = index + 1,
                                  children: List.generate(
                                    12,
                                    (index) => Center(
                                      child: Text(
                                        '${index + 1}月',
                                        style: TextStyle(color: text),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildExpenseTab() {
    final filtered = _expenseFilterGroupId == null
        ? _expenses
        : _expenses
              .where((e) => e['group_id'] == _expenseFilterGroupId)
              .toList();
    final allTotal = _expenses.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );
    final groupTotals = <int, int>{};
    for (final expense in _expenses) {
      final id = expense['group_id'] as int;
      groupTotals[id] =
          (groupTotals[id] ?? 0) + (expense['amount'] as num).toInt();
    }
    final categoryTotals = {
      for (final category in _expenseCategories) category: 0,
    };
    for (final expense in filtered) {
      final category = expense['category'] as String;
      categoryTotals[category] =
          (categoryTotals[category] ?? 0) + (expense['amount'] as num).toInt();
    }
    final total = filtered.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '全推し合算 合計金額${_expensePeriodMode == 'all'
                      ? '（すべて）'
                      : _expensePeriodMode == 'month'
                      ? '（${_expenseFilterYear}年${_expenseFilterMonth}月）'
                      : '（${_expenseFilterYear}年）'}',
                ),
                Text(
                  '¥$allTotal',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(
                  height: 72,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: groupTotals.entries.map((entry) {
                      final name =
                          _expenses.firstWhere(
                                (e) => e['group_id'] == entry.key,
                              )['group_name']
                              as String;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [Text(name), Text('¥${entry.value}')],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: const Icon(Icons.calendar_month, size: 18),
            label: Text(
              _expensePeriodMode == 'all'
                  ? '期間: すべて'
                  : _expensePeriodMode == 'month'
                  ? '期間: ${_expenseFilterYear}年${_expenseFilterMonth}月'
                  : '期間: ${_expenseFilterYear}年',
            ),
            onPressed: _showExpensePeriodPicker,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int?>(
          initialValue: _expenseFilterGroupId,
          decoration: const InputDecoration(labelText: '表示フィルター'),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('全推し合算')),
            ..._groups.map(
              (g) => DropdownMenuItem<int?>(
                value: g['id'] as int,
                child: Text(g['name'] as String),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _expenseFilterGroupId = value),
        ),
        const Text('カテゴリー別割合', style: TextStyle(fontWeight: FontWeight.bold)),
        if (total > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: SizedBox(
              height: 190,
              child: CustomPaint(
                painter: _ExpenseDonutPainter(
                  values: _expenseCategories
                      .map((category) => categoryTotals[category] ?? 0)
                      .toList(),
                  colors: _expenseCategoryColors,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('合計', style: TextStyle(fontSize: 12)),
                      Text(
                        '¥$total',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Column(
          children: _expenseCategories.asMap().entries.map((entry) {
            final amount = categoryTotals[entry.value] ?? 0;
            final percent = total == 0 ? 0 : (amount * 100 / total).round();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _expenseCategoryColors[entry.key],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(entry.value)),
                  Text(
                    '¥$amount',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: 42, child: Text('$percent%')),
                ],
              ),
            );
          }).toList(),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _showExpenseDialog,
            icon: const Icon(Icons.add),
            label: const Text('出費を記録'),
          ),
        ),
        ...filtered.map((expense) {
          final index = _expenseCategories.indexOf(
            expense['category'] as String,
          );
          final color = index >= 0
              ? _expenseCategoryColors[index]
              : _expenseCategoryColors.last;
          return Card(
            child: ListTile(
              leading: Chip(
                label: Text(expense['category'] as String),
                backgroundColor: color.withValues(alpha: 0.25),
              ),
              title: Text(expense['title'] as String),
              subtitle: Text(
                '${expense['group_name']}  •  ${expense['spent_date']}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '¥${expense['amount']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      await _api.deleteExpense(expense['id'] as int);
                      await _loadActivity();
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Future<void> _showRealOshiSearchModal() async {
    final searchCtrl = TextEditingController();
    List<JsonMap> candidates = [];
    JsonMap? selected;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '実在グループを検索して作成',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'グループ名・アーティスト名',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (q) async {
                    candidates = await _api.searchRealOshiGroups(q);
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () async {
                    candidates = await _api.searchRealOshiGroups(
                      searchCtrl.text,
                    );
                    setSheetState(() {});
                  },
                  child: const Text('検索'),
                ),
                if (candidates.isNotEmpty)
                  SizedBox(
                    height: 220,
                    child: ListView(
                      children: candidates
                          .map(
                            (c) => RadioListTile<JsonMap>(
                              value: c,
                              groupValue: selected,
                              title: Text(c['name'].toString()),
                              subtitle: Text(c['summary']?.toString() ?? ''),
                              onChanged: (v) =>
                                  setSheetState(() => selected = v),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: selected == null
                        ? null
                        : () async {
                            final candidate = selected!;
                            final existingId =
                                (candidate['existing_group_id'] as num?)
                                    ?.toInt();
                            int groupId;
                            if (existingId != null) {
                              groupId = existingId;
                            } else {
                              final created = await _api.createRealOshiGroup(
                                name: candidate['name'].toString(),
                                summary: candidate['summary']?.toString(),
                              );
                              groupId = (created['id'] as num).toInt();
                            }
                            await _api.addUserOshi(
                              groupId,
                              startedAt: DateTime.now()
                                  .toIso8601String()
                                  .split('T')
                                  .first,
                              isPrimary: true,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    child: const Text('作成して推し登録'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOshiSettingsTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        'マイ推し一覧 (${_userOshis.length} / $_maxOshiSlots 枠)',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      ..._userOshis.map((oshi) {
        final selected = _activeOshi?['id'] == oshi['id'];
        final colorHex = oshi['member_color_hex']?.toString() ?? '#EC4899';
        final color = hexToColor(colorHex);
        return Card(
          color: selected ? color.withValues(alpha: 0.2) : null,
          child: ListTile(
            leading: CircleAvatar(backgroundColor: color),
            title: Text(oshi['group_name'] as String),
            subtitle: Text(oshi['member_name'] as String? ?? '箱推し（グループ全体）'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) const Icon(Icons.check_circle),
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () => _showOshiDialog(oshi: oshi),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => _deleteOshi(oshi),
                ),
              ],
            ),
            onTap: () async {
              _selectOshi(oshi);
              await _loadActivity();
              await _loadPinsAndRankings();
            },
          ),
        );
      }),
      OutlinedButton.icon(
        onPressed: _showRealOshiSearchModal,
        icon: const Icon(Icons.travel_explore),
        label: const Text('実在グループを検索して作成'),
      ),
      FilledButton.icon(
        onPressed: _userOshis.length >= _maxOshiSlots
            ? null
            : () => _showOshiDialog(),
        icon: const Icon(Icons.add),
        label: const Text('新しい推しを追加'),
      ),
    ],
  );

  Widget _buildActivityTab() => Container(
    decoration: _wallpaperDecoration(),
    child: Column(
      children: [
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OshiGroupCarousel(
            groups: _groups,
            activeGroupId: _activeGroupId,
            themeColor: _themeColor,
            onSelected: (group) {
              JsonMap? oshi;
              for (final item in _userOshis) {
                if (item['group_id'] == group['id']) oshi = item;
              }
              _selectOshi(oshi);
              _loadActivity();
              _loadPinsAndRankings();
            },
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('タイムライン')),
            ButtonSegment(value: 1, label: Text('出費')),
            ButtonSegment(value: 2, label: Text('出費')),
          ],
          selected: {_oshiActivityTab},
          onSelectionChanged: (values) =>
              setState(() => _oshiActivityTab = values.first),
        ),
        Expanded(
          child: IndexedStack(
            index: _oshiActivityTab,
            children: [
              _buildTodoTab(),
              _buildExpenseTab(),
              _buildOshiSettingsTab(),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _showLiveCounterDialog({JsonMap? counter}) async {
    var date =
        DateTime.tryParse(counter?['event_date']?.toString() ?? '') ??
        DateTime.now().add(const Duration(days: 7));
    var useTime = counter?['event_time'] != null;
    var time = TimeOfDay.now();
    if (counter?['event_time'] != null) {
      final parts = counter!['event_time'].toString().split(':');
      if (parts.length == 2)
        time = TimeOfDay(
          hour: int.tryParse(parts[0]) ?? 0,
          minute: int.tryParse(parts[1]) ?? 0,
        );
    }
    final title = TextEditingController(
      text: counter?['title']?.toString() ?? '',
    );
    final memo = TextEditingController(
      text: counter?['memo']?.toString() ?? '',
    );
    final venue = TextEditingController(
      text: counter?['location_name']?.toString() ?? '',
    );
    double? lat = (counter?['lat'] as num?)?.toDouble();
    double? lng = (counter?['lng'] as num?)?.toDouble();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(counter == null ? 'ライブカウンター追加' : 'ライブカウンター編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: '題名'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '日付: ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                  ),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 365),
                      ),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                    );
                    if (picked != null) setDialogState(() => date = picked);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('時間（任意）'),
                  value: useTime,
                  onChanged: (v) => setDialogState(() => useTime = v),
                ),
                if (useTime)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '時間: ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                    ),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: time,
                      );
                      if (picked != null) setDialogState(() => time = picked);
                    },
                  ),
                TextField(
                  controller: memo,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'メモ（詳細）'),
                ),
                TextField(
                  controller: venue,
                  decoration: const InputDecoration(labelText: '場所（推しマップ連動）'),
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
                final payload = <String, dynamic>{
                  'title': title.text,
                  'event_date':
                      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                  'event_time': useTime
                      ? '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}'
                      : null,
                  'memo': memo.text,
                  'location_name': venue.text,
                  'lat': lat,
                  'lng': lng,
                  'group_id': _activeGroupId,
                };
                if (counter == null)
                  await _api.createLiveCounter(payload);
                else
                  await _api.updateLiveCounter(
                    (counter['id'] as num).toInt(),
                    payload,
                  );
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadActivity();
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveCounterTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'ライブカウンター',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          FilledButton.icon(
            onPressed: _showLiveCounterDialog,
            icon: const Icon(Icons.add),
            label: const Text('追加'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (_liveCounters.isEmpty)
        const Card(child: ListTile(title: Text('カウンターはまだありません'))),
      ..._liveCounters.map((counter) {
        final lat = (counter['lat'] as num?)?.toDouble();
        final lng = (counter['lng'] as num?)?.toDouble();
        final venue = counter['location_name']?.toString() ?? '';
        return Card(
          child: ListTile(
            title: Text(counter['title']?.toString() ?? ''),
            subtitle: Text(
              '${counter['event_date']}${counter['event_time'] != null ? ' ${counter['event_time']}' : ''}${venue.isNotEmpty ? '\n$venue' : ''}',
            ),
            isThreeLine: venue.isNotEmpty,
            onTap: lat == null || lng == null
                ? null
                : () {
                    setState(() => _tabIndex = 1);
                    _mapManuallyDragged = true;
                    _globeController.jumpTo(lat, lng, zoom: 14);
                    _showLocationInfoSheet(lat, lng, featureName: venue);
                  },
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () => _showLiveCounterDialog(counter: counter),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await _api.deleteLiveCounter(
                      (counter['id'] as num).toInt(),
                    );
                    await _loadActivity();
                  },
                ),
              ],
            ),
          ),
        );
      }),
    ],
  );

  Widget _buildSettingsTab() => Container(
    decoration: _wallpaperDecoration(),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _me?['username'] as String? ?? '',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(_me?['email'] as String? ?? ''),
                const SizedBox(height: 12),
                Text(
                  '保有ポイント数 ${(_me?['points'] as num?)?.toInt() ?? 0} pt',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('推し枠 (${_userOshis.length} / $_maxOshiSlots 枠)'),
              ],
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.person),
          title: const Text('ユーザーネーム変更'),
          onTap: _showUsernameDialog,
        ),
        const SizedBox(height: 20),
        OshipediaTransferButton(api: _api, userOshis: _userOshis),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _showPasswordDialog,
            icon: const Icon(Icons.lock),
            label: const Text('パスワード変更'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.logout),
            label: const Text('ログアウト'),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final publicProfileId = int.tryParse(
      Uri.base.queryParameters['profile'] ?? '',
    );
    if (publicProfileId != null && publicProfileId > 0) {
      return MaterialApp(
        title: '推しマップ プロフィール',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
        home: PublicProfileScreen(api: _api, userId: publicProfileId),
      );
    }
    if (_loading || _bootstrapLoading) {
      final background = _isDarkMode
          ? const Color(0xFF080B16)
          : const Color(0xFFF4F6FB);
      final foreground = _isDarkMode ? Colors.white : const Color(0xFF1E293B);
      return MaterialApp(
        navigatorKey: _navigatorKey,
        scaffoldMessengerKey: _scaffoldMessengerKey,
        debugShowCheckedModeBanner: false,
        themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
        theme: ThemeData(
          brightness: _isDarkMode ? Brightness.dark : Brightness.light,
          scaffoldBackgroundColor: background,
          colorScheme: ColorScheme.fromSeed(
            seedColor: _themeColor,
            brightness: _isDarkMode ? Brightness.dark : Brightness.light,
          ),
          progressIndicatorTheme: ProgressIndicatorThemeData(
            color: _themeColor,
          ),
        ),
        home: Scaffold(
          backgroundColor: background,
          body: Center(
            child: _bootstrapError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          size: 48,
                          color: _themeColor,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _bootstrapErrorMessage.isEmpty
                              ? '読み込みに失敗しました'
                              : _bootstrapErrorMessage,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: foreground),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: () => _bootstrapStartup(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _themeColor,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('再読み込み'),
                        ),
                      ],
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: _themeColor),
                      const SizedBox(height: 20),
                      Text(
                        _warmServerStatus
                            ? 'サーバーを起動しています（初回は少し時間がかかります）...'
                            : '推しデータを読み込み中...',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      );
    }

    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      title: '推しマップ',
      debugShowCheckedModeBanner: false,
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        brightness: _isDarkMode ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: _isDarkMode
            ? const Color(0xFF080B16)
            : const Color(0xFFF4F6FB),
        canvasColor: _isDarkMode
            ? const Color(0xFF11172B)
            : const Color(0xFFFFFFFF),
        cardColor: _isDarkMode
            ? const Color(0xFF11172B)
            : const Color(0xFFFFFFFF),
        dividerColor: _isDarkMode
            ? const Color(0xFF334155)
            : const Color(0xFFCBD5E1),
        textTheme: TextTheme(
          bodyLarge: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF0F172A),
          ),
          bodyMedium: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF0F172A),
          ),
          bodySmall: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFCBD5E1)
                : const Color(0xFF475569),
          ),
          titleLarge: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF0F172A),
          ),
          titleMedium: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF0F172A),
          ),
          titleSmall: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFCBD5E1)
                : const Color(0xFF475569),
          ),
        ),
        iconTheme: IconThemeData(
          color: _isDarkMode
              ? const Color(0xFFF8FAFC)
              : const Color(0xFF0F172A),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: _isDarkMode
              ? const Color(0xFF11172B)
              : const Color(0xFFFFFFFF),
          labelStyle: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFCBD5E1)
                : const Color(0xFF475569),
          ),
          hintStyle: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFCBD5E1)
                : const Color(0xFF475569),
          ),
          border: OutlineInputBorder(
            borderSide: BorderSide(
              color: _isDarkMode
                  ? const Color(0xFF334155)
                  : const Color(0xFFCBD5E1),
            ),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: _isDarkMode
              ? const Color(0xFF11172B)
              : const Color(0xFFFFFFFF),
          titleTextStyle: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF0F172A),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
          contentTextStyle: TextStyle(
            color: _isDarkMode
                ? const Color(0xFFCBD5E1)
                : const Color(0xFF475569),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: _isDarkMode
              ? const Color(0xFF11172B)
              : const Color(0xFFFFFFFF),
          modalBackgroundColor: _isDarkMode
              ? const Color(0xFF11172B)
              : const Color(0xFFFFFFFF),
        ),
        dropdownMenuTheme: const DropdownMenuThemeData(
          textStyle: TextStyle(color: Color(0xFFF8FAFC)),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: _themeColor,
          brightness: _isDarkMode ? Brightness.dark : Brightness.light,
          surface: _isDarkMode
              ? const Color(0xFF11172B)
              : const Color(0xFFFFFFFF),
        ).copyWith(primary: _themeColor, secondary: _themeColor),
        useMaterial3: true,
        fontFamily: 'Noto Sans JP',
        fontFamilyFallback: const [
          'Noto Sans JP',
          'Hiragino Kaku Gothic ProN',
          'Hiragino Sans',
          'Yu Gothic',
          'Meiryo',
          'sans-serif',
        ],
      ),
      home: !_isLoggedIn || !ApiClient.isValidUserData(_me)
          ? AuthScreen(api: _api, onAuthenticated: _bootstrapStartup)
          : (_hasLoadedOshis && _userOshis.isEmpty
                ? _buildOshiOnboardingScreen()
                : MainHomeScreen(
                    api: _api,
                    themeColor: _themeColor,
                    isDarkMode: _isDarkMode,
                    onDarkModeChanged: (value) async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('is_dark_mode', value);
                      setState(() => _isDarkMode = value);
                    },
                    onThemeColorChanged: _updateThemeColor,
                    onLogout: () async {
                      await _api.clearToken();
                      setState(() {
                        _isLoggedIn = false;
                        _hasLoadedOshis = false;
                        _me = null;
                        _activeOshi = null;
                        _userOshis = [];
                      });
                    },
                    onUserInfoUnavailable: _forceReturnToLogin,
                    onOshisChanged: (oshis) {
                      if (!mounted) return;
                      setState(() {
                        _userOshis = oshis;
                        _activeOshi = oshis.isEmpty ? null : _activeOshi;
                        _hasLoadedOshis = true;
                      });
                    },
                  )),
    );
  }
}

// ==========================================
// 1. ログイン / 新規登録画面
// ==========================================
class AuthScreen extends StatefulWidget {
  final ApiClient api;
  final Future<void> Function() onAuthenticated;

  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isSignup = false;
  bool _passwordVisible = false;
  final _usernameCtrl = TextEditingController();
  final _identifierCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _loginFormKey = GlobalKey<FormState>();
  final _signupFormKey = GlobalKey<FormState>();
  String? _error;
  bool _submitting = false;

  Future<void> _submit() async {
    final formKey = _isSignup ? _signupFormKey : _loginFormKey;
    if (!(formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_isSignup) {
        await widget.api.signup(
          _usernameCtrl.text.trim(),
          _emailCtrl.text.trim(),
          _passwordCtrl.text,
        );
      } else {
        await widget.api.login(_identifierCtrl.text, _passwordCtrl.text);
      }

      await widget.onAuthenticated();
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      debugPrint('Auth ${_isSignup ? 'register' : 'login'} failed: $message');
      if (!_isSignup) {
        setState(() => _error = 'メールアドレス（ユーザー名）またはパスワードが正しくありません');
      } else {
        setState(() => _error = message.isEmpty ? '登録に失敗しました' : message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showPasswordResetDialog() async {
    final emailCtrl = TextEditingController(text: _emailCtrl.text);
    var step = 1;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final codeCtrl = TextEditingController();
          final newPasswordCtrl = TextEditingController();
          return AlertDialog(
            title: Text(step == 1 ? 'パスワード再設定（1/2）' : 'パスワード再設定（2/2）'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: step == 1
                  ? [
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'メールアドレス'),
                      ),
                    ]
                  : [
                      TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '6桁の確認コード',
                        ),
                      ),
                      TextField(
                        controller: newPasswordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: '新しいパスワード',
                        ),
                      ),
                    ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed: () async {
                  try {
                    if (step == 1) {
                      final result = await widget.api.requestPasswordReset(
                        emailCtrl.text.trim(),
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              result['message']?.toString() ?? '確認コードを送信しました',
                            ),
                          ),
                        );
                      }
                      setDialogState(() => step = 2);
                    } else {
                      final result = await widget.api.confirmPasswordReset(
                        email: emailCtrl.text.trim(),
                        code: codeCtrl.text.trim(),
                        newPassword: newPasswordCtrl.text,
                      );
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              result['message']?.toString() ?? 'パスワードを変更しました',
                            ),
                          ),
                        );
                      }
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            e.toString().replaceFirst('Exception: ', ''),
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text(step == 1 ? '確認コードを送信' : 'パスワードを変更'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF4F8), Color(0xFFF5F0FF), Color(0xFFEAF6FF)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Card(
                  elevation: 10,
                  shadowColor: const Color(0x33E91E63),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          color: Color(0xFFF46198),
                          size: 68,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'OshiMap',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '推し活と聖地巡礼をひとつに',
                          style: TextStyle(color: Color(0xFF6B6570)),
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF2EDF3),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(() {
                                    _isSignup = false;
                                    _error = null;
                                  }),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    height: 42,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: !_isSignup
                                          ? Colors.white
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      boxShadow: !_isSignup
                                          ? const [
                                              BoxShadow(
                                                color: Color(0x1F000000),
                                                blurRadius: 6,
                                                offset: Offset(0, 2),
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Text(
                                      'ログイン',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: !_isSignup
                                            ? const Color(0xFFE91E63)
                                            : const Color(0xFF777177),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(() {
                                    _isSignup = true;
                                    _error = null;
                                  }),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    height: 42,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: _isSignup
                                          ? Colors.white
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      boxShadow: _isSignup
                                          ? const [
                                              BoxShadow(
                                                color: Color(0x1F000000),
                                                blurRadius: 6,
                                                offset: Offset(0, 2),
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Text(
                                      '新規登録',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _isSignup
                                            ? const Color(0xFFE91E63)
                                            : const Color(0xFF777177),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (_error != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE57373),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: Color(0xFFC62828),
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: const TextStyle(
                                      color: Color(0xFFC62828),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_isSignup)
                          Form(
                            key: _signupFormKey,
                            child: Column(
                              children: [
                                TextFormField(
                                  controller: _usernameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'ユーザーネーム',
                                    helperText: 'ログインIDとしても使えます',
                                    prefixIcon: Icon(Icons.person_outline),
                                    border: OutlineInputBorder(),
                                  ),
                                  validator: (value) {
                                    final username = value?.trim() ?? '';
                                    if (username.isEmpty) {
                                      return 'ユーザーネームを入力してください';
                                    }
                                    if (username.contains('@')) {
                                      return 'ユーザーネームに @ は使用できません';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email],
                                  decoration: const InputDecoration(
                                    labelText: 'メールアドレス',
                                    prefixIcon: Icon(Icons.email_outlined),
                                    border: OutlineInputBorder(),
                                  ),
                                  validator: (value) {
                                    final email = value?.trim() ?? '';
                                    if (email.isEmpty) {
                                      return 'メールアドレスを入力してください';
                                    }
                                    if (!email.contains('@')) {
                                      return '正しいメールアドレスを入力してください';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          )
                        else
                          Form(
                            key: _loginFormKey,
                            child: TextFormField(
                              controller: _identifierCtrl,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [
                                AutofillHints.username,
                                AutofillHints.email,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'メールアドレス または ユーザーネーム',
                                prefixIcon: Icon(Icons.person_outline),
                                border: OutlineInputBorder(),
                              ),
                              validator: (value) {
                                if ((value?.trim() ?? '').isEmpty) {
                                  return 'メールアドレスまたはユーザーネームを入力してください';
                                }
                                return null;
                              },
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: !_passwordVisible,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'パスワード',
                            prefixIcon: const Icon(Icons.lock_outline),
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _passwordVisible
                                  ? 'パスワードを隠す'
                                  : 'パスワードを表示',
                              onPressed: () => setState(
                                () => _passwordVisible = !_passwordVisible,
                              ),
                              icon: Icon(
                                _passwordVisible
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if ((value ?? '').isEmpty) {
                              return 'パスワードを入力してください';
                            }
                            if (_isSignup && value!.length < 6) {
                              return 'パスワードは6文字以上で入力してください';
                            }
                            return null;
                          },
                          onFieldSubmitted: (_) =>
                              _submitting ? null : _submit(),
                        ),
                        if (!_isSignup) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _showPasswordResetDialog,
                              child: const Text('パスワードをお忘れですか？'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFE91E63),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _submitting ? null : _submit,
                            child: _submitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _isSignup ? '新規アカウント作成' : 'ログイン',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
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
class PasswordChangePage extends StatefulWidget {
  final ApiClient api;

  const PasswordChangePage({super.key, required this.api});

  @override
  State<PasswordChangePage> createState() => _PasswordChangePageState();
}

class _PasswordChangePageState extends State<PasswordChangePage> {
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _submitting = false;
  String? _error;

  bool get _meetsLength => _newController.text.length >= 6;
  bool get _matchesConfirm =>
      _confirmController.text.isNotEmpty &&
      _newController.text == _confirmController.text;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final current = _currentController.text;
    final newPassword = _newController.text;
    final confirm = _confirmController.text;
    if (current.isEmpty || newPassword.isEmpty || confirm.isEmpty) {
      setState(() => _error = 'すべての項目を入力してください');
      return;
    }
    if (newPassword != confirm) {
      setState(() => _error = '新しいパスワードと確認用パスワードが一致しません');
      return;
    }
    if (newPassword.length < 6) {
      setState(() => _error = '新しいパスワードは6文字以上で入力してください');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.api.updatePassword(current, newPassword);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('パスワードを変更しました')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final okColor = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final ngColor = isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
    return Scaffold(
      appBar: AppBar(title: const Text('パスワード変更')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _currentController,
                obscureText: true,
                onChanged: (_) => setState(() => _error = null),
                decoration: const InputDecoration(
                  labelText: '現在のパスワード',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _newController,
                obscureText: true,
                onChanged: (_) => setState(() => _error = null),
                decoration: const InputDecoration(
                  labelText: '新しいパスワード',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    _meetsLength ? Icons.check_circle_outline : Icons.close,
                    size: 18,
                    color: _meetsLength ? okColor : ngColor,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '新しいパスワードが6文字以上',
                    style: TextStyle(
                      color: _meetsLength ? okColor : ngColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _confirmController,
                obscureText: true,
                onChanged: (_) => setState(() => _error = null),
                decoration: const InputDecoration(
                  labelText: '新しいパスワード（確認）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    _matchesConfirm ? Icons.check_circle_outline : Icons.close,
                    size: 18,
                    color: _matchesConfirm ? okColor : ngColor,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '確認用パスワードが一致',
                    style: TextStyle(
                      color: _matchesConfirm ? okColor : ngColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('変更'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MainHomeScreen extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final bool isDarkMode;
  final ValueChanged<Color> onThemeColorChanged;
  final ValueChanged<bool> onDarkModeChanged;
  final VoidCallback onLogout;
  final Future<void> Function(String message) onUserInfoUnavailable;
  final ValueChanged<List<JsonMap>> onOshisChanged;

  const MainHomeScreen({
    super.key,
    required this.api,
    required this.themeColor,
    required this.isDarkMode,
    required this.onThemeColorChanged,
    required this.onDarkModeChanged,
    required this.onLogout,
    required this.onUserInfoUnavailable,
    required this.onOshisChanged,
  });

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _ReactionPill extends StatelessWidget {
  final String emoji;
  final int count;
  final bool selected;
  final Color themeColor;
  final VoidCallback onTap;
  const _ReactionPill({
    required this.emoji,
    required this.count,
    required this.selected,
    required this.themeColor,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? themeColor.withValues(alpha: 0.16)
              : Theme.of(context).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? themeColor : Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 16)),
            if (count > 0) ...[
              const SizedBox(width: 3),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? themeColor : null,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _MainHomeScreenState extends State<MainHomeScreen> {
  Timer? _pinActionSnackTimer;
  int _tabIndex = 1;
  List<dynamic> _groups = [];
  JsonMap? _selectedGroup;
  List<JsonMap> _userOshis = [];
  JsonMap? _activeOshi;
  int _maxOshiSlots = 0;
  List<dynamic> _pins = [];
  List<dynamic> _rankings = [];
  JsonMap? _me;
  int? _currentUserId;
  int _points = 0;
  List<dynamic> _officialSpots = [];
  String _mapFilter = 'ALL';
  String _wallpaper = 'default';
  int _oshiActivityTab = 5;
  Map<int, bool> _activityTabVisible = {
    0: true,
    1: true,
    2: true,
    3: true,
    4: true,
  };
  List<dynamic> _todos = [];
  List<dynamic> _expenses = [];
  int? _expenseFilterGroupId;
  String _expensePeriodMode = 'all';
  int _expenseFilterYear = DateTime.now().year;
  int _expenseFilterMonth = DateTime.now().month;
  final ScrollController _rankingScrollController = ScrollController();
  int? _oshipediaGroupId;
  bool _pendingRankingScroll = true;
  final Map<int, GlobalKey> _rankingItemKeys = {};
  bool _showRankingChart = true;
  bool _showRankingCount = false;
  double? _homeLat;
  double? _homeLng;
  String? _homeAddress;
  double? _currentLat;
  double? _currentLng;
  final GlobeMapController _globeController = GlobeMapController();
  bool _isModalOpen = false;
  bool _isSavingHome = false;
  bool _isPinEditorOpen = false;
  List<String> _mapSearchHistory = [];
  bool _showMapSearchHistory = false;
  final TextEditingController _placeSearchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _placeSearchDebounce;
  List<JsonMap> _placeSearchResults = [];
  bool _isSearchingPlace = false;
  int _searchRequestSeq = 0;
  bool _isMapInteracting = false;
  DateTime? _suppressMapTapUntil;
  bool _showMapTapInstruction = false;
  int _todoSegment = 0;
  String _todoSort = '期限日';
  bool _mapManuallyDragged = false;
  bool _isOpeningLocationSheet = false;
  bool _isDarkMode = true;
  DateTime? _lastLocationSheetAt;
  double? _lastLocationSheetLat;
  double? _lastLocationSheetLng;
  List<JsonMap> _liveCounters = [];

  void _suppressMapTaps([int milliseconds = 1200]) {
    _suppressMapTapUntil = DateTime.now().add(
      Duration(milliseconds: milliseconds),
    );
  }

  bool get _isMapTapSuppressed =>
      _suppressMapTapUntil != null &&
      DateTime.now().isBefore(_suppressMapTapUntil!);

  @override
  void didUpdateWidget(covariant MainHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDarkMode != widget.isDarkMode &&
        _isDarkMode != widget.isDarkMode) {
      setState(() => _isDarkMode = widget.isDarkMode);
    }
  }

  Future<T?> _runDurationAwareAction<T>(
    Future<T> Function() action, {
    bool predictedLong = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    Timer? overlayTimer;
    bool overlayShown = false;
    final shouldShowNow = predictedLong || ApiClient.shouldPredictLongAction;

    overlayTimer = Timer(
      Duration(milliseconds: shouldShowNow ? 0 : 400),
      () async {
        if (!mounted) return;
        overlayShown = true;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const PopScope(
            canPop: false,
            child: Scaffold(
              backgroundColor: Color(0xB3FFFFFF),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('読み込み中...', style: TextStyle(fontSize: 16)),
                    SizedBox(height: 8),
                    Text(
                      'サーバー起動中のため少しお時間がかかる場合があります',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    try {
      return await action();
    } finally {
      stopwatch.stop();
      overlayTimer.cancel();
      if (overlayShown && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  static const _expenseCategories = ['チケット', 'グッズ', '遠征・交通', 'カフェ・コラボ', 'その他'];
  static const _expenseCategoryColors = [
    Color(0xFFE91E63),
    Color(0xFF42A5F5),
    Color(0xFFFFA726),
    Color(0xFF66BB6A),
    Color(0xFF7E57C2),
  ];

  int? get _activeGroupId {
    if (_userOshis.isEmpty) return null;
    if (_activeOshi != null && _activeOshi!['group_id'] != null) {
      return (_activeOshi!['group_id'] as num).toInt();
    }
    if (_selectedGroup != null && _selectedGroup!['id'] != null) {
      return (_selectedGroup!['id'] as num).toInt();
    }
    return null;
  }

  DateTime? _oshiLockedUntil(JsonMap oshi) {
    final value = oshi['locked_until']?.toString();
    if (value == null || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  bool _oshiIsLocked(JsonMap oshi) {
    if (oshi['is_locked'] == true) return true;
    final until = _oshiLockedUntil(oshi);
    return until != null && DateTime.now().isBefore(until);
  }

  String _oshiRemainingLabel(JsonMap oshi) {
    final until = _oshiLockedUntil(oshi);
    if (until == null) return '変更・削除ロック中';
    var remaining = until.difference(DateTime.now());
    if (remaining.isNegative) remaining = Duration.zero;
    final days = remaining.inHours ~/ 24;
    final hours = remaining.inHours % 24;
    if (days > 0) return '変更・削除まであと$days日$hours時間';
    return '変更・削除まであと${remaining.inHours}時間';
  }

  List<Map<String, dynamic>> get _combinedMarkers {
    final markers = <Map<String, dynamic>>[];
    if (_currentLat != null && _currentLng != null) {
      markers.add({
        'id': -2147483647,
        'latitude': _currentLat,
        'longitude': _currentLng,
        'place_name': '現在地',
        'is_official': false,
        'is_self': true,
        'marker_type': 'current_location',
        'is_current_location': true,
        'marker_color': '#1A73E8',
        'marker_shape': 'double_ring',
        'marker_icon': 'person',
      });
    }
    if (_homeLat != null && _homeLng != null) {
      markers.add({
        'id': -2147483646,
        'latitude': _homeLat,
        'longitude': _homeLng,
        'place_name': '自宅',
        'is_official': false,
        'is_home': true,
        'marker_color': '#F59E0B',
        'marker_shape': 'home',
        'marker_icon': 'home',
        'marker_label': '自宅',
      });
    }
    if (_mapFilter == 'ALL' || _mapFilter == 'OFFICIAL') {
      markers.addAll(
        _officialSpots.map((spot) {
          final map = Map<String, dynamic>.from(spot as Map);
          map['is_official'] = true;
          map['place_name'] = map['title'];
          return map;
        }),
      );
    }
    if (_mapFilter != 'OFFICIAL') {
      markers.addAll(
        _pins
            .where((pin) {
              final map = pin as Map<String, dynamic>;
              return map['latitude'] != null && map['longitude'] != null;
            })
            .where((pin) {
              final map = pin as Map<String, dynamic>;
              if (_mapFilter == 'VISITED') return map['status'] == 'VISITED';
              if (_mapFilter == 'WANT_TO_GO')
                return map['status'] == 'WANT_TO_GO';
              if (_mapFilter == 'MINE')
                return _currentUserId != null &&
                    map['user_id'] == _currentUserId;
              return true;
            })
            .map((pin) {
              final map = Map<String, dynamic>.from(pin as Map);
              map['is_official'] = false;
              return map;
            }),
      );
    }
    return markers;
  }

  String get _activeGroupName {
    return (_activeOshi?['group_name'] as String?) ??
        (_selectedGroup?['name'] as String?) ??
        '推しマップ';
  }

  Future<void> _moveToCurrentLocation() async {
    _suppressMapTaps(1500);
    final pos = await _runDurationAwareAction(
      GlobeMapController.getCurrentPosition,
    );
    if (pos != null) {
      if (!mounted) return;
      setState(() {
        _currentLat = pos.lat;
        _currentLng = pos.lng;
      });
      _suppressMapTaps(1200);
      _globeController.jumpTo(pos.lat, pos.lng, zoom: 15.0);
      _suppressMapTaps(800);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('現在地を取得できませんでした')));
    }
  }

  Future<void> _showLocationInfoSheet(
    double lat,
    double lng, {
    String featureName = '',
    String featureCategory = '',
  }) async {
    if (_isPinEditorOpen || _isModalOpen) return;
    final now = DateTime.now();
    if (_isOpeningLocationSheet ||
        (_lastLocationSheetLat != null &&
            (lat - _lastLocationSheetLat!).abs() < 0.00001 &&
            (lng - _lastLocationSheetLng!).abs() < 0.00001 &&
            _lastLocationSheetAt != null &&
            now.difference(_lastLocationSheetAt!) <
                const Duration(milliseconds: 700))) {
      return;
    }
    _isOpeningLocationSheet = true;
    _lastLocationSheetAt = now;
    _lastLocationSheetLat = lat;
    _lastLocationSheetLng = lng;
    setState(() {
      _isModalOpen = true;
    });
    final nearby = _combinedMarkers.where((pin) {
      final pinLat = (pin['latitude'] as num?)?.toDouble();
      final pinLng = (pin['longitude'] as num?)?.toDouble();
      if (pinLat == null || pinLng == null) return false;
      final dLat = (pinLat - lat).abs();
      final dLng = (pinLng - lng).abs();
      return dLat < 0.002 && dLng < 0.002;
    }).toList();
    String? reverseLabel;
    List<JsonMap> nearbyPlaces = const <JsonMap>[];
    JsonMap richInfo = const <String, dynamic>{};
    bool sheetLookupStarted = false;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          if (!sheetLookupStarted) {
            sheetLookupStarted = true;
            unawaited(() async {
              final results = await Future.wait([
                widget.api.reverseGeocode(lat, lng),
                widget.api.searchNearbyPlaces(lat, lng),
                widget.api.fetchPlaceRichInfo(lat, lng, hintName: featureName),
              ]);
              final label = results[0] as String?;
              final places = (results[1] as List).cast<JsonMap>();
              final rich = results[2] as JsonMap;
              if (!sheetContext.mounted) return;
              setSheetState(() {
                reverseLabel = label;
                nearbyPlaces = places;
                richInfo = rich;
              });
            }());
          }
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    () {
                      final detailMap = Map<String, dynamic>.from(
                        (richInfo['details'] as Map?) ?? const {},
                      );
                      final richName =
                          detailMap['name:ja']?.toString() ??
                          detailMap['name']?.toString() ??
                          detailMap['name:en']?.toString();
                      if (!ApiClient.isGenericPlaceName(featureName)) {
                        return featureName;
                      }
                      if (!ApiClient.isGenericPlaceName(richName)) {
                        return richName!;
                      }
                      if (!ApiClient.isGenericPlaceName(reverseLabel)) {
                        return reverseLabel!;
                      }
                      if (nearby.isNotEmpty) {
                        final label =
                            nearby.first['place_name']?.toString() ??
                            nearby.first['title']?.toString();
                        if (!ApiClient.isGenericPlaceName(label)) return label!;
                      }
                      if (nearbyPlaces.isNotEmpty) {
                        final label = nearbyPlaces.first['name']?.toString();
                        if (!ApiClient.isGenericPlaceName(label)) return label!;
                      }
                      final category = featureCategory.toLowerCase();
                      if (category.contains('lake') ||
                          category.contains('water') ||
                          category.contains('reservoir') ||
                          category.contains('pond')) {
                        return '湖沼・水辺エリア';
                      }
                      if (category.contains('school') ||
                          category.contains('university') ||
                          category.contains('college') ||
                          category.contains('kindergarten')) {
                        return '学校・教育施設エリア';
                      }
                      if (category.contains('park') ||
                          category.contains('garden')) {
                        return '公園・緑地エリア';
                      }
                      return '選択した場所';
                    }(),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if ((richInfo['photos'] as List<dynamic>? ?? const [])
                      .isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 180,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: (richInfo['photos'] as List<dynamic>).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.network(
                            (richInfo['photos'] as List<dynamic>)[i].toString(),
                            width: 280,
                            height: 180,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    '住所',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (richInfo['address']?.toString().isNotEmpty == true
                            ? richInfo['address'].toString()
                            : reverseLabel) ??
                        '住所を確認中…',
                  ),
                  if (richInfo['opening_hours']?.toString().isNotEmpty ==
                      true) ...[
                    const SizedBox(height: 8),
                    Text('営業時間: ${richInfo['opening_hours']}'),
                  ],
                  if (richInfo['phone']?.toString().isNotEmpty == true)
                    Text('電話: ${richInfo['phone']}'),
                  if (richInfo['website']?.toString().isNotEmpty == true)
                    Text('Web: ${richInfo['website']}'),
                  const SizedBox(height: 12),
                  const Text(
                    '周辺の建物・ランドマーク・駅・POI',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  if (nearbyPlaces.isEmpty && nearby.isEmpty)
                    const Text('周辺スポットを確認中…')
                  else ...[
                    ...nearbyPlaces
                        .take(8)
                        .map(
                          (place) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.place_outlined),
                            title: Text(place['name'].toString()),
                            subtitle: Text(
                              place['address'].toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ...nearby
                        .take(5)
                        .map(
                          (pin) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.location_on),
                            title: Text(
                              pin['place_name']?.toString() ??
                                  pin['title']?.toString() ??
                                  '聖地',
                            ),
                          ),
                        ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        final title = nearby.isNotEmpty
                            ? (nearby.first['place_name']?.toString() ??
                                  nearby.first['title']?.toString())
                            : (nearbyPlaces.isNotEmpty
                                  ? nearbyPlaces.first['name']?.toString()
                                  : null);
                        _showAddPinDialog(
                          lat,
                          lng,
                          initialTitle: title ?? '選択した場所',
                          initialMemo: reverseLabel,
                        );
                      },
                      icon: const Icon(Icons.add_location_alt),
                      label: const Text('聖地ピンを追加'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    _isOpeningLocationSheet = false;
    if (mounted) setState(() => _isModalOpen = false);
  }

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(() {
      if (mounted) {
        setState(() {
          _showMapSearchHistory =
              _searchFocusNode.hasFocus &&
              _placeSearchController.text.trim().isEmpty &&
              _mapSearchHistory.isNotEmpty;
          if (!_searchFocusNode.hasFocus) _placeSearchResults = [];
        });
      }
    });
    _initData();
    _loadInitialCurrentLocation();
    _loadMapSearchHistory();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() => _isDarkMode = prefs.getBool('is_dark_mode') ?? true);
    });
  }

  @override
  void dispose() {
    _rankingScrollController.dispose();
    _placeSearchDebounce?.cancel();
    _placeSearchController.dispose();
    _searchFocusNode.dispose();
    _pinActionSnackTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadMapSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _mapSearchHistory =
          prefs.getStringList('map_search_history')?.take(10).toList() ??
          <String>[];
    });
  }

  Future<void> _saveMapSearchHistory(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    setState(() {
      _mapSearchHistory = [
        clean,
        ..._mapSearchHistory.where((item) => item != clean),
      ].take(10).toList();
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('map_search_history', _mapSearchHistory);
  }

  Future<void> _loadInitialCurrentLocation() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedLat = prefs.getDouble('cached_current_lat');
    final cachedLng = prefs.getDouble('cached_current_lng');
    if (cachedLat != null && cachedLng != null && mounted) {
      setState(() {
        _currentLat = cachedLat;
        _currentLng = cachedLng;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_mapManuallyDragged) {
          _globeController.jumpTo(cachedLat, cachedLng, zoom: 13.5);
        }
      });
    }
    final pos = await GlobeMapController.getCurrentPosition();
    if (!mounted || pos == null) return;
    setState(() {
      _currentLat = pos.lat;
      _currentLng = pos.lng;
    });
    await prefs.setDouble('cached_current_lat', pos.lat);
    await prefs.setDouble('cached_current_lng', pos.lng);
    if (!_mapManuallyDragged) {
      _globeController.jumpTo(pos.lat, pos.lng, zoom: 14.5);
    }
  }

  Future<void> _showActivityTabSettingsSheet() async {
    final labels = <int, String>{
      0: 'タイムライン',
      1: '推しごとリスト',
      2: '出費',
      3: '対抗チャート',
      4: 'ライブカウンター',
    };
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'タブ表示設定',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                for (final entry in labels.entries)
                  SwitchListTile(
                    title: Text(entry.value),
                    value: _activityTabVisible[entry.key] ?? true,
                    onChanged: (value) async {
                      setSheetState(
                        () => _activityTabVisible[entry.key] = value,
                      );
                      setState(() {});
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setStringList(
                        'activity_visible_tabs',
                        _activityTabVisible.entries
                            .where((item) => item.value)
                            .map((item) => '${item.key}')
                            .toList(),
                      );
                      if (_oshiActivityTab != 5 &&
                          !(_activityTabVisible[_oshiActivityTab] ?? true)) {
                        final first = _activityTabVisible.entries
                            .where((item) => item.value)
                            .map((item) => item.key)
                            .fold<int?>(null, (value, item) => value ?? item);
                        setState(() => _oshiActivityTab = first ?? 5);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _initData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedActivityTabs = prefs.getStringList('activity_visible_tabs');
    if (savedActivityTabs != null) {
      for (var i = 0; i < 5; i++) {
        _activityTabVisible[i] = savedActivityTabs.contains('$i');
      }
    }
    try {
      final initial = await Future.wait<Object>([
        widget.api.getMe(),
        widget.api.getGroups(),
        widget.api.getUserOshis(),
        widget.api.getAppConfig(),
      ]);
      final me = initial[0] as JsonMap;
      if (!ApiClient.isValidUserData(me)) {
        await widget.onUserInfoUnavailable(
          'ユーザー情報を読み込めなかったため、ログイン画面に戻りました。再度ログインしてください。',
        );
        return;
      }
      final groups = initial[1] as List<dynamic>;
      final oshis = (initial[2] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final config = initial[3] as JsonMap;
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _maxOshiSlots = me['max_oshi_slots'] as int;
        _currentUserId = (me['id'] as num?)?.toInt();
        _points = (me['points'] as num?)?.toInt() ?? 0;
        _userOshis = oshis.cast<JsonMap>();
        _me = me;
        _wallpaper = (me['wallpaper_url'] as String?) ?? 'default';
        _showRankingChart = config['show_group_ranking_chart'] as bool? ?? true;
        _showRankingCount =
            config['show_group_ranking_count'] as bool? ?? false;
        _homeLat = (me['home_latitude'] as num?)?.toDouble();
        _homeLng = (me['home_longitude'] as num?)?.toDouble();
      });
      widget.onOshisChanged(oshis.cast<JsonMap>());
      final appTheme = me['app_theme_color']?.toString();
      if (appTheme != null && appTheme.isNotEmpty) {
        widget.onThemeColorChanged(hexToColor(appTheme));
      }
      _homeAddress = await widget.api.getCachedHomeAddress();
      if (_homeLat != null &&
          _homeLng != null &&
          (_homeAddress == null || _homeAddress!.isEmpty)) {
        final address = await widget.api.reverseGeocode(_homeLat!, _homeLng!);
        if (address != null) {
          await widget.api.saveCachedHomeAddress(address);
          if (mounted) setState(() => _homeAddress = address);
        }
      }
      _selectOshi(_userOshis.isEmpty ? null : _userOshis.first);
      await _loadActivity();
      await _loadPinsAndRankings();
      if (_homeLat != null && _homeLng != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _globeController.flyTo(_homeLat!, _homeLng!, zoom: 11.5);
        });
      }
    } catch (e) {
      final message = e.toString();
      if (message.contains('ユーザー情報を読み込めませんでした')) {
        await widget.onUserInfoUnavailable(
          'ユーザー情報を読み込めなかったため、ログイン画面に戻りました。再度ログインしてください。',
        );
        return;
      }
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
      _activeOshi = oshi == null || (_userOshis.isEmpty) ? null : oshi;
      _selectedGroup = group;
      _pins = [];
    });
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
    widget.onOshisChanged(oshis);
    _selectOshi(selected ?? (oshis.isEmpty ? null : oshis.first));
    await _loadPinsAndRankings();
  }

  Future<void> _loadPinsAndRankings() async {
    _pendingRankingScroll = true;
    final groupId = _activeGroupId;
    try {
      final results = await Future.wait<Object>([
        widget.api.getGroupRankings(),
        groupId == null
            ? Future<List<dynamic>>.value(<dynamic>[])
            : widget.api.getPins(groupId),
        widget.api.getOfficialSpots(groupId: groupId),
      ]);
      final rankings = (results[0] as List<dynamic>).cast<JsonMap>();
      final pins = results[1] as List<dynamic>;
      final officialSpots = results[2] as List<dynamic>;
      if (!mounted || _activeGroupId != groupId) return;
      setState(() {
        _pins = pins;
        _officialSpots = officialSpots;
        rankings.sort((a, b) {
          final ac = ((a['fan_count'] as num?)?.toInt());
          final bc = ((b['fan_count'] as num?)?.toInt());
          if (ac != null && bc != null) {
            final countOrder = bc.compareTo(ac);
            if (countOrder != 0) return countOrder;
          } else {
            final ar = ((a['ratio'] as num?)?.toDouble() ?? 0);
            final br = ((b['ratio'] as num?)?.toDouble() ?? 0);
            final ratioOrder = br.compareTo(ar);
            if (ratioOrder != 0) return ratioOrder;
          }
          bool owned(JsonMap item) {
            final id =
                (item['group_id'] as num?)?.toInt() ??
                (item['id'] as num?)?.toInt();
            final name = item['group_name']?.toString();
            return _userOshis.any(
              (oshi) =>
                  (oshi['group_id'] as num?)?.toInt() == id ||
                  name != null && oshi['group_name']?.toString() == name,
            );
          }

          return owned(a) == owned(b)
              ? 0
              : owned(a)
              ? -1
              : 1;
        });
        num lastValue = -1;
        int rank = 0;
        for (var i = 0; i < rankings.length; i++) {
          final value =
              (rankings[i]['fan_count'] as num?) ??
              (rankings[i]['ratio'] as num?) ??
              0;
          if (value != lastValue) {
            rank = i + 1;
            lastValue = value;
          }
          rankings[i]['rank'] = rank;
        }
        _rankings = rankings;
      });
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _loadActivity() async {
    try {
      final results = await Future.wait<Object>([
        widget.api.getTodos(groupId: _activeGroupId),
        widget.api.getExpenses(),
        widget.api.getLiveCounters(),
      ]);
      final todos = results[0] as List<dynamic>;
      final expenses = results[1] as List<dynamic>;
      final counters = (results[2] as List<JsonMap>);
      if (!mounted) return;
      setState(() {
        _todos = todos;
        _expenses = expenses;
        _liveCounters = counters;
      });
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _refreshAllData() async {
    if (!mounted) return;
    setState(() {});
    try {
      await _runDurationAwareAction(
        () =>
            Future.wait([_loadActivity(), _loadPinsAndRankings()])
                .then((_) => true),
      );
    } catch (e) {
      if (mounted) setState(() {});
    }
  }

  Future<void> _showOshiProfileSheet() async {
    setState(() => _isModalOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) {
          final visited = _pins
              .where((pin) => pin['status'] == 'VISITED')
              .length;
          final wantToGo = _pins
              .where((pin) => pin['status'] == 'WANT_TO_GO')
              .length;
          final expenseTotal = _expenses.fold<int>(
            0,
            (sum, expense) => sum + (expense['amount'] as num).toInt(),
          );
          final activeBadge = _activeOshi == null
              ? '推し未登録'
              : '${_activeOshi!['group_name']}${_activeOshi!['member_name'] != null ? ' (${_activeOshi!['member_name']})' : ''}';
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _me?['username'] as String? ?? 'ユーザー',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Chip(label: Text(activeBadge)),
                    const SizedBox(height: 16),
                    const Text(
                      '推し歴カウンター',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._userOshis.map((oshi) {
                      final startedAt = oshi['started_at'] as String?;
                      final name =
                          '${oshi['group_name']}${oshi['member_name'] != null ? ' (${oshi['member_name']})' : ''}';
                      if (startedAt == null || startedAt.isEmpty)
                        return Text('$name: 開始日未設定');
                      final date = DateTime.tryParse(startedAt);
                      if (date == null) return Text('$name: 開始日未設定');
                      final days = DateTime.now().difference(date).inDays + 1;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('$name: 推し始めてから ${days < 1 ? 1 : days} 日目'),
                      );
                    }),
                    const SizedBox(height: 16),
                    const Text(
                      '推し活サマリー',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.7,
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('訪問済み聖地'),
                                Text(
                                  '$visited ヶ所',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('行きたい聖地'),
                                Text(
                                  '$wantToGo ヶ所',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('保有ポイント'),
                                Text(
                                  '$_points pt',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('累計推し活出費'),
                                Text(
                                  '¥$expenseTotal',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _isModalOpen = false;
          _isPinEditorOpen = false;
        });
      }
    }
  }

  Future<void> _performPlaceSearch(String q) async {
    final query = q.trim();
    if (query.isEmpty) {
      setState(() => _placeSearchResults = []);
      return;
    }
    await _saveMapSearchHistory(query);
    final seq = ++_searchRequestSeq;
    final results = await widget.api.searchPlaces(query);
    if (!mounted || seq != _searchRequestSeq) return;
    if (results.isNotEmpty) {
      final result = results.first;
      final lat = (result['lat'] as num).toDouble();
      final lng = (result['lng'] as num).toDouble();
      final name = result['name']?.toString() ?? query;
      _placeSearchController.text = name;
      _placeSearchDebounce?.cancel();
      setState(() {
        _placeSearchResults = [];
        _showMapSearchHistory = false;
      });
      _searchFocusNode.unfocus();
      _mapManuallyDragged = true;
      _globeController.jumpTo(lat, lng, zoom: 14.5);
      await _showLocationInfoSheet(lat, lng, featureName: name);
    }
  }

  Future<void> _predictPlaceSearch(String q) async {
    final query = q.trim();
    if (query.isEmpty) {
      setState(() {
        _placeSearchResults = [];
        _showMapSearchHistory =
            _searchFocusNode.hasFocus && _mapSearchHistory.isNotEmpty;
      });
      return;
    }
    final seq = ++_searchRequestSeq;
    final localResults = <JsonMap>[];
    for (final spot in _officialSpots) {
      final title = spot['title']?.toString() ?? '';
      if (title.contains(query)) {
        localResults.add({
          'name': title,
          'subtitle': spot['description']?.toString() ?? '',
          'lat': (spot['latitude'] as num).toDouble(),
          'lng': (spot['longitude'] as num).toDouble(),
        });
      }
    }
    for (final pin in _pins) {
      final title = pin['place_name']?.toString() ?? '';
      if (title.contains(query)) {
        localResults.add({
          'name': title,
          'subtitle': pin['memo']?.toString() ?? '',
          'lat': (pin['latitude'] as num).toDouble(),
          'lng': (pin['longitude'] as num).toDouble(),
        });
      }
    }
    final remoteResults = await widget.api.searchPlaces(query);
    if (!mounted || seq != _searchRequestSeq || _tabIndex != 1) return;
    final results = <JsonMap>[...localResults];
    for (final result in remoteResults) {
      final name = result['name']?.toString() ?? '';
      if (name.isNotEmpty && !results.any((item) => item['name'] == name)) {
        results.add(result);
      }
    }
    setState(() {
      _placeSearchResults = results;
      _showMapSearchHistory = false;
      _isSearchingPlace = false;
    });
  }

  Future<void> _showEditPinDialog(Map<String, dynamic> pin) async {
    setState(() {
      _isModalOpen = true;
      _isPinEditorOpen = true;
    });
    final titleCtrl = TextEditingController(
      text: pin['place_name']?.toString() ?? pin['title']?.toString(),
    );
    final memoCtrl = TextEditingController(text: pin['memo']?.toString() ?? '');
    String status = pin['status'] as String? ?? 'VISITED';
    String visibility = pin['visibility']?.toString() ?? 'PUBLIC';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('聖地ピンを編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: '場所名'),
                ),
                TextField(
                  controller: memoCtrl,
                  decoration: const InputDecoration(labelText: 'メモ'),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'VISITED', label: Text('訪問済み')),
                    ButtonSegment(value: 'WANT_TO_GO', label: Text('行きたい')),
                  ],
                  selected: {status},
                  onSelectionChanged: (values) =>
                      setDialogState(() => status = values.first),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'PUBLIC', label: Text('全体へ共有')),
                    ButtonSegment(value: 'PRIVATE', label: Text('自身のみ')),
                  ],
                  selected: {visibility},
                  onSelectionChanged: (values) =>
                      setDialogState(() => visibility = values.first),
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
                if (titleCtrl.text.trim().isEmpty) return;
                await widget.api.updatePin(
                  pinId: (pin['id'] as num).toInt(),
                  title: titleCtrl.text.trim(),
                  memo: memoCtrl.text.trim(),
                  status: status,
                  visibility: visibility,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadPinsAndRankings();
                _showPinActionSnackBar(
                  title: titleCtrl.text.trim(),
                  action: '編集',
                  undo: () async {
                    await widget.api.updatePin(
                      pinId: (pin['id'] as num).toInt(),
                      title:
                          pin['place_name']?.toString() ??
                          pin['title']?.toString() ??
                          titleCtrl.text.trim(),
                      memo: pin['memo']?.toString() ?? '',
                      status: pin['status']?.toString() ?? 'VISITED',
                      visibility: pin['visibility']?.toString() ?? 'PUBLIC',
                    );
                  },
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _isPinEditorOpen = false;
        _isModalOpen = false;
      });
    }
  }

  Future<void> _showOshiDialog({JsonMap? oshi}) async {
    if (_groups.isEmpty) return;
    int groupId = (oshi?['group_id'] is num
        ? (oshi!['group_id'] as num).toInt()
        : (_groups.first['id'] as num).toInt());
    int? memberId = oshi?['member_id'] is num
        ? (oshi!['member_id'] as num).toInt()
        : null;
    DateTime startedAt = oshi == null
        ? DateTime.now()
        : DateTime.parse(oshi['started_at'] as String);
    String groupQuery = '';
    final groupSearchCtrl = TextEditingController();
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
        builder: (dialogContext, setDialogState) {
          String norm(String s) =>
              s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
          final filteredGroups = oshi != null
              ? _groups
              : (groupQuery.trim().isEmpty
                    ? _groups
                    : _groups.where((g) {
                        final name = g['name']?.toString() ?? '';
                        return norm(name).contains(norm(groupQuery));
                      }).toList());
          if (oshi == null &&
              filteredGroups.isNotEmpty &&
              !filteredGroups.any((g) => (g['id'] as num).toInt() == groupId)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!dialogContext.mounted) return;
              setDialogState(() {
                groupId = (filteredGroups.first['id'] as num).toInt();
                memberId = null;
                members = [];
                loading = true;
              });
              widget.api
                  .getGroupMembers(groupId)
                  .then((fetched) {
                    if (dialogContext.mounted) {
                      setDialogState(() {
                        members = fetched;
                        loading = false;
                      });
                    }
                  })
                  .catchError((_) {
                    if (dialogContext.mounted) {
                      setDialogState(() => loading = false);
                    }
                  });
            });
          }
          return AlertDialog(
            title: Text(oshi == null ? '新しい推しを追加' : '推しを編集'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (oshi == null) ...[
                    TextField(
                      controller: groupSearchCtrl,
                      onChanged: (value) =>
                          setDialogState(() => groupQuery = value),
                      decoration: InputDecoration(
                        hintText: 'グループ名を検索...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: groupQuery.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  groupSearchCtrl.clear();
                                  setDialogState(() => groupQuery = '');
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OshiGroupCarousel(
                    groups: filteredGroups,
                    activeGroupId: groupId,
                    themeColor: widget.themeColor,
                    onSelected: (group) async {
                      final value = (group['id'] as num).toInt();
                      setDialogState(() {
                        groupId = value;
                        memberId = null;
                        members = [];
                        loading = true;
                      });
                      try {
                        final fetched = await widget.api.getGroupMembers(value);
                        if (!dialogContext.mounted || groupId != value) return;
                        setDialogState(() {
                          members = fetched;
                          loading = false;
                        });
                      } catch (_) {
                        if (dialogContext.mounted)
                          setDialogState(() => loading = false);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  if (oshi == null && filteredGroups.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('該当するグループが見つかりません'),
                    ),
                  if (oshi == null)
                    DropdownButtonFormField<int>(
                      key: ValueKey('group-dd-${norm(groupQuery)}-$groupId'),
                      initialValue: filteredGroups.isEmpty
                          ? null
                          : ((filteredGroups.any(
                                  (g) => (g['id'] as num).toInt() == groupId,
                                ))
                                ? groupId
                                : (filteredGroups.first['id'] as num).toInt()),
                      decoration: const InputDecoration(labelText: 'グループ'),
                      items: filteredGroups
                          .map(
                            (group) => DropdownMenuItem<int>(
                              value: group['id'] as int,
                              child: Text(group['name'] as String),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) async {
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
                                final fetched = await widget.api
                                    .getGroupMembers(value);
                                if (!dialogContext.mounted || groupId != value)
                                  return;
                                setDialogState(() {
                                  members = fetched;
                                  loading = false;
                                });
                              } catch (e) {
                                if (!dialogContext.mounted || groupId != value)
                                  return;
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
                      ...members.map(
                        (member) => DropdownMenuItem<int>(
                          value: member['id'] as int,
                          child: Text(member['name'] as String),
                        ),
                      ),
                    ],
                    onChanged: loading || saving
                        ? null
                        : (value) {
                            setDialogState(() => memberId = value);
                          },
                  ),
                  ListTile(
                    title: const Text('推し始めた日'),
                    subtitle: Text(
                      oshi == null
                          ? startedAt.toIso8601String().split('T').first
                          : '${startedAt.toIso8601String().split('T').first}（登録後は変更不可）',
                    ),
                    trailing: Icon(
                      oshi == null ? Icons.calendar_today : Icons.lock_outline,
                    ),
                    onTap: saving || oshi != null
                        ? null
                        : () async {
                            final date = await showDatePicker(
                              context: dialogContext,
                              initialDate: startedAt,
                              firstDate: DateTime(1990),
                              lastDate: DateTime.now(),
                            );
                            if (date != null && dialogContext.mounted) {
                              setDialogState(() => startedAt = date);
                            }
                          },
                  ),
                  if (loading) const CircularProgressIndicator(),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed:
                    loading ||
                        saving ||
                        membersFailed ||
                        (oshi == null && filteredGroups.isEmpty)
                    ? null
                    : () async {
                        setDialogState(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          final date = startedAt
                              .toIso8601String()
                              .split('T')
                              .first;
                          final previousIds = _userOshis
                              .map((item) => item['id'] as int)
                              .toSet();
                          if (oshi == null) {
                            await widget.api.addUserOshi(
                              groupId,
                              memberId: memberId,
                              startedAt: date,
                              isPrimary: _userOshis.isEmpty,
                            );
                          } else {
                            await widget.api.updateUserOshi(
                              oshi['id'] as int,
                              memberId: memberId,
                              startedAt: date,
                              isPrimary: oshi['is_primary'] as bool,
                            );
                          }
                          if (dialogContext.mounted)
                            Navigator.pop(dialogContext);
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
          );
        },
      ),
    );
    groupSearchCtrl.dispose();
  }

  Future<void> _deleteOshi(JsonMap oshi) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('推しを削除'),
        content: Text('${oshi['group_name']}を削除しますか？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    final finalConfirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _isDarkMode ? const Color(0xFF131B31) : Colors.white,
        titleTextStyle: TextStyle(
          color: _isDarkMode
              ? const Color(0xFFF8FAFC)
              : const Color(0xFF0F172A),
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
        contentTextStyle: TextStyle(
          color: _isDarkMode
              ? const Color(0xFFF8FAFC)
              : const Color(0xFF0F172A),
        ),
        title: const Text('本当にアカウントを削除しますか？'),
        content: const Text('この操作は取り消せません。推し登録・マップピン・出費・やること等のデータがすべて削除されます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('完全に削除する'),
          ),
        ],
      ),
    );
    if (finalConfirmed != true) return;
    try {
      await widget.api.deleteUserOshi(oshi['id'] as int);
      await _refreshOshis(activeId: _activeOshi?['id'] as int?);
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _showAddPinDialog(
    double lat,
    double lng, {
    String? initialTitle,
    String? initialMemo,
  }) async {
    final nameCtrl = TextEditingController(text: initialTitle);
    final memoCtrl = TextEditingController(text: initialMemo);
    String status = 'VISITED';
    bool isWikiSpot = false;
    String spotType = 'EVENT_SPOT';
    bool isSaving = false;
    String? errorMessage;
    final prefs = await SharedPreferences.getInstance();
    String visibility = prefs.getString('last_post_visibility') ?? 'PUBLIC';
    List<({String name, Uint8List bytes})> selectedImages = [];

    setState(() {
      _isModalOpen = true;
      _isPinEditorOpen = true;
    });
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('$_activeGroupName の聖地ピンを追加'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('自分の聖地ピン')),
                  ButtonSegment(value: true, label: Text('みんなの聖地Wikiに追加')),
                ],
                selected: {isWikiSpot},
                onSelectionChanged: isSaving
                    ? null
                    : (values) =>
                          setDialogState(() => isWikiSpot = values.first),
              ),
              const SizedBox(height: 12),
              if (isWikiSpot)
                DropdownButtonFormField<String>(
                  initialValue: spotType,
                  decoration: const InputDecoration(labelText: 'スポットタイプ'),
                  items: const [
                    DropdownMenuItem(value: 'LIVE_VENUE', child: Text('ライブ会場')),
                    DropdownMenuItem(
                      value: 'MV_LOCATION',
                      child: Text('MVロケ地'),
                    ),
                    DropdownMenuItem(
                      value: 'EVENT_SPOT',
                      child: Text('イベント・聖地'),
                    ),
                    DropdownMenuItem(
                      value: 'COLLAB_CAFE',
                      child: Text('コラボカフェ'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => spotType = value ?? 'EVENT_SPOT'),
                ),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '場所名（例: 横浜アリーナ、MVロケ地）',
                ),
              ),
              const SizedBox(height: 12),
              if (!isWikiSpot) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'VISITED',
                      label: Text('行った！'),
                      icon: Icon(Icons.check_circle),
                    ),
                    ButtonSegment(
                      value: 'WANT_TO_GO',
                      label: Text('行きたい'),
                      icon: Icon(Icons.star),
                    ),
                  ],
                  selected: {status},
                  onSelectionChanged: (val) =>
                      setDialogState(() => status = val.first),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'PUBLIC', label: Text('全体へ共有')),
                    ButtonSegment(value: 'PRIVATE', label: Text('自身のみ')),
                  ],
                  selected: {visibility},
                  onSelectionChanged: isSaving
                      ? null
                      : (values) =>
                            setDialogState(() => visibility = values.first),
                ),
              ],
              TextField(
                controller: memoCtrl,
                decoration: InputDecoration(
                  labelText: isWikiSpot ? '説明（任意）' : '思い出メモ（任意）',
                ),
                maxLines: 2,
              ),
              if (!isWikiSpot) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: isSaving || selectedImages.length >= 4
                      ? null
                      : () async {
                          final files = await ImagePicker().pickMultiImage(
                            limit: 4 - selectedImages.length,
                            maxWidth: 1600,
                            imageQuality: 85,
                          );
                          final additions =
                              <({String name, Uint8List bytes})>[];
                          for (final file in files) {
                            if (selectedImages.length + additions.length >= 4)
                              break;
                            additions.add((
                              name: file.name,
                              bytes: await file.readAsBytes(),
                            ));
                          }
                          setDialogState(
                            () => selectedImages = [
                              ...selectedImages,
                              ...additions,
                            ],
                          );
                        },
                  icon: const Icon(Icons.add_photo_alternate),
                  label: Text('写真を追加 (${selectedImages.length}/4)'),
                ),
                if (selectedImages.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 72,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: selectedImages.asMap().entries.map((entry) {
                        final index = entry.key;
                        final img = entry.value;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  img.bytes,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: 0,
                                right: 0,
                                child: IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.cancel, size: 20),
                                  onPressed: isSaving
                                      ? null
                                      : () => setDialogState(() {
                                          selectedImages = [
                                            ...selectedImages.take(index),
                                            ...selectedImages.skip(index + 1),
                                          ];
                                        }),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ],
              if (errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(errorMessage!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final groupId = _activeGroupId;
                      if (nameCtrl.text.trim().isEmpty || groupId == null)
                        return;
                      setDialogState(() {
                        isSaving = true;
                        errorMessage = null;
                      });
                      try {
                        final pinMemo = memoCtrl.text.trim();
                        if (isWikiSpot) {
                          await widget.api.createOfficialSpot(
                            groupId: groupId,
                            spotType: spotType,
                            title: nameCtrl.text.trim(),
                            description: pinMemo.isEmpty ? null : pinMemo,
                            latitude: lat,
                            longitude: lng,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadPinsAndRankings();
                          final me = await widget.api.getMe();
                          if (mounted)
                            setState(() {
                              _me = me;
                              _points =
                                  (me['points'] as num?)?.toInt() ?? _points;
                            });
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('+15pt 獲得！聖地Wikiに追加しました'),
                              ),
                            );
                          }
                          return;
                        }
                        final uploadedUrls = <String>[];
                        for (final img in selectedImages) {
                          uploadedUrls.add(
                            await widget.api.uploadImage(img.bytes, img.name),
                          );
                        }
                        final result = await widget.api.createPin(
                          groupId: groupId,
                          placeName: nameCtrl.text.trim(),
                          lat: lat,
                          lng: lng,
                          status: status,
                          memo: pinMemo.isEmpty ? null : pinMemo,
                          visibility: visibility,
                          photoUrls: uploadedUrls,
                        );
                        await prefs.setString(
                          'last_post_visibility',
                          visibility,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        await _loadPinsAndRankings();
                        final me = await widget.api.getMe();
                        if (mounted) setState(() => _me = me);
                        if (mounted) {
                          final title = nameCtrl.text.trim();
                          final createdId = (result['id'] as num?)?.toInt();
                          _showPinActionSnackBar(
                            title: title,
                            action: '追加',
                            undo: () async {
                              if (createdId != null) {
                                await widget.api.deletePin(createdId);
                              }
                            },
                          );
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          errorMessage = e.toString().replaceFirst(
                            'Exception: ',
                            '',
                          );
                        });
                      }
                    },
              child: const Text('保存する'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() => _isModalOpen = false);
  }

  Future<bool> _confirmDeletePin() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('聖地ピンを削除しますか？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  void _showPinActionSnackBar({
    required String title,
    required String action,
    required Future<void> Function() undo,
  }) {
    if (!mounted) return;
    _pinActionSnackTimer?.cancel();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('「$title」を$actionしました'),
        action: SnackBarAction(
          label: 'キャンセル',
          onPressed: () async {
            await undo();
            await _refreshAllData();
          },
        ),
      ),
    );
    _pinActionSnackTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  Future<void> _deletePinWithUndo(Map<String, dynamic> pin) async {
    if (!await _confirmDeletePin()) return;
    final copy = Map<String, dynamic>.from(pin);
    try {
      await widget.api.deletePin((pin['id'] as num).toInt());
      await _loadPinsAndRankings();
      _showPinActionSnackBar(
        title:
            pin['place_name']?.toString() ?? pin['title']?.toString() ?? '聖地',
        action: '削除',
        undo: () async {
          await widget.api.createPin(
            groupId:
                (copy['group_id'] as num?)?.toInt() ?? (_activeGroupId ?? 0),
            placeName:
                copy['place_name']?.toString() ??
                copy['title']?.toString() ??
                '聖地',
            lat: (copy['latitude'] as num).toDouble(),
            lng: (copy['longitude'] as num).toDouble(),
            status: copy['status']?.toString() ?? 'VISITED',
            memo: copy['memo']?.toString(),
            visibility: copy['visibility']?.toString() ?? 'PUBLIC',
            photoUrls:
                (copy['photos'] as List?)?.map((e) => e.toString()).toList() ??
                const [],
          );
        },
      );
    } catch (e) {
      _showError(e);
    }
  }

  void _showPinDetail(Map<String, dynamic> pin) {
    if (pin['is_official'] == true) {
      setState(() => _isModalOpen = true);
      showModalBottomSheet(
        context: context,
        builder: (ctx) {
          const spotLabels = {
            'LIVE_VENUE': 'ライブ会場',
            'MV_LOCATION': 'MVロケ地',
            'EVENT_SPOT': 'イベント・聖地',
            'COLLAB_CAFE': 'コラボカフェ',
          };
          final spotType = pin['spot_type'] as String? ?? 'EVENT_SPOT';
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Chip(
                  label: Text('公式スポット'),
                  backgroundColor: Color(0xFFEDE9FE),
                  side: BorderSide(color: Color(0xFF7C3AED)),
                  labelStyle: TextStyle(
                    color: Color(0xFF7C3AED),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(spotLabels[spotType] ?? spotType),
                const SizedBox(height: 8),
                Text(
                  pin['title'] as String? ?? '',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if ((pin['description'] as String? ?? '').isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(pin['description'] as String),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showAddPinDialog(
                        (pin['latitude'] as num).toDouble(),
                        (pin['longitude'] as num).toDouble(),
                        initialTitle: pin['title'] as String?,
                      );
                    },
                    child: const Text('この場所を自分のピンに記録'),
                  ),
                ),
              ],
            ),
          );
        },
      ).whenComplete(() {
        if (mounted) setState(() => _isModalOpen = false);
      });
      return;
    }
    final photos =
        (pin['photos'] as List?)?.map((e) => e.toString()).toList() ??
        <String>[];
    setState(() => _isModalOpen = true);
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
                Chip(
                  label: Text(
                    pin['visibility'] == 'PRIVATE' || pin['is_public'] == false
                        ? '個人'
                        : '全ユーザー',
                  ),
                  backgroundColor: pin['visibility'] == 'PRIVATE'
                      ? const Color(0xFFE5E7EB)
                      : const Color(0xFFDCFCE7),
                ),
                const SizedBox(width: 8),
                Text(
                  'by ${pin['username']}',
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('場所名', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              pin['place_name'],
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (pin['memo'] != null) ...[
              const SizedBox(height: 8),
              Text(pin['memo']),
            ],
            if (photos.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 150,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: photos
                      .map(
                        (url) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => showDialog<void>(
                              context: ctx,
                              builder: (_) => Dialog(
                                child: InteractiveViewer(
                                  child: Image.network(url),
                                ),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 150,
                                height: 150,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    await widget.api.toggleLike(pin['id']);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _loadPinsAndRankings();
                    _showPinActionSnackBar(
                      title: pin['place_name']?.toString() ?? '聖地',
                      action: 'いいね',
                      undo: () async =>
                          widget.api.toggleLike((pin['id'] as num).toInt()),
                    );
                  },
                  icon: const Icon(Icons.favorite),
                  label: Text('いいね (${pin['likes_count']})'),
                ),
              ],
            ),
            if (_currentUserId != null && pin['user_id'] == _currentUserId) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('編集する'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showEditPinDialog(pin);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('削除'),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _deletePinWithUndo(pin);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _isModalOpen = false);
    });
  }

  Future<void> _showTodoDialog() async {
    final groupId =
        _activeGroupId ??
        (_groups.isEmpty ? null : (_groups.first['id'] as num).toInt());
    if (groupId == null) return;
    final titleCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    DateTime? dueDate;
    TimeOfDay? dueTime;
    String priority = 'MEDIUM';
    int selectedGroupId = groupId;
    bool hasDueDate = false;
    bool hasDueTime = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2F2F7),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.9,
          child: Column(
            children: [
              AppBar(
                automaticallyImplyLeading: false,
                backgroundColor: const Color(0xFFF2F2F7),
                title: const Text('推しごとを追加'),
                actions: [
                  TextButton(
                    onPressed: () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      await widget.api.createTodo(
                        groupId: selectedGroupId,
                        title: titleCtrl.text.trim(),
                        dueDate: hasDueDate
                            ? dueDate?.toIso8601String().split('T').first
                            : null,
                        dueTime: hasDueTime && dueTime != null
                            ? '${dueTime!.hour.toString().padLeft(2, '0')}:${dueTime!.minute.toString().padLeft(2, '0')}'
                            : null,
                        memo: memoCtrl.text.trim(),
                        priority: priority,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadActivity();
                    },
                    child: const Text('追加'),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _groupedTodoCard([
                      TextField(
                        controller: titleCtrl,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          hintText: 'タイトル',
                        ),
                      ),
                      const Divider(height: 1),
                      TextField(
                        controller: memoCtrl,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          hintText: 'メモ',
                        ),
                        maxLines: 3,
                      ),
                    ]),
                    const SizedBox(height: 16),
                    _groupedTodoCard([
                      DropdownButtonFormField<int>(
                        initialValue: selectedGroupId,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          labelText: '推しグループ',
                        ),
                        items: _groups
                            .map(
                              (g) => DropdownMenuItem<int>(
                                value: (g['id'] as num).toInt(),
                                child: Text(g['name'].toString()),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setSheetState(
                          () => selectedGroupId = v ?? selectedGroupId,
                        ),
                      ),
                      const Divider(height: 1),
                      DropdownButtonFormField<String>(
                        initialValue: priority,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          labelText: '優先度',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'HIGH', child: Text('高')),
                          DropdownMenuItem(value: 'MEDIUM', child: Text('中')),
                          DropdownMenuItem(value: 'LOW', child: Text('低')),
                        ],
                        onChanged: (v) =>
                            setSheetState(() => priority = v ?? 'MEDIUM'),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    _groupedTodoCard([
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('期限日'),
                        value: hasDueDate,
                        onChanged: (v) async {
                          if (v) {
                            final date = await showDatePicker(
                              context: ctx,
                              initialDate: dueDate ?? DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (date != null)
                              setSheetState(() {
                                dueDate = date;
                                hasDueDate = true;
                              });
                          } else {
                            setSheetState(() => hasDueDate = false);
                          }
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('期限時刻'),
                        value: hasDueTime,
                        onChanged: (v) async {
                          if (v) {
                            final time = await showTimePicker(
                              context: ctx,
                              initialTime: dueTime ?? TimeOfDay.now(),
                            );
                            if (time != null)
                              setSheetState(() {
                                dueTime = time;
                                hasDueTime = true;
                              });
                          } else {
                            setSheetState(() => hasDueTime = false);
                          }
                        },
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showExpenseDialog() async {
    if (_groups.isEmpty) return;
    int groupId = _activeGroupId ?? (_groups.first['id'] as int);
    String category = _expenseCategories.first;
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    DateTime spentDate = DateTime.now();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('出費を記録'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: groupId,
                  decoration: const InputDecoration(labelText: '推し'),
                  items: _groups
                      .map(
                        (group) => DropdownMenuItem<int>(
                          value: group['id'] as int,
                          child: Text(group['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => groupId = value!),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'カテゴリー'),
                  items: _expenseCategories
                      .map(
                        (item) =>
                            DropdownMenuItem(value: item, child: Text(item)),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => category = value!),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'タイトル'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '金額'),
                ),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(spentDate.toIso8601String().split('T').first),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final date = await showDatePicker(
                      context: ctx,
                      initialDate: spentDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (date != null) setDialogState(() => spentDate = date);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: memoCtrl,
                  decoration: const InputDecoration(labelText: 'メモ（任意)'),
                  maxLines: 2,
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
                final amount = int.tryParse(amountCtrl.text);
                if (titleCtrl.text.trim().isEmpty || amount == null) return;
                await widget.api.createExpense(
                  groupId: groupId,
                  category: category,
                  title: titleCtrl.text.trim(),
                  amount: amount,
                  spentDate: spentDate.toIso8601String().split('T').first,
                  memo: memoCtrl.text.trim().isEmpty
                      ? null
                      : memoCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadActivity();
              },
              child: const Text('記録'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showHomeLocationDialog() async {
    double selectedLat = _currentLat ?? _homeLat ?? 35.6580;
    double selectedLng = _currentLng ?? _homeLng ?? 139.7016;
    String? selectedAddress = _homeAddress;
    bool resolvingAddress = false;
    int addressSeq = 0;
    bool initialAddressResolved = false;
    Future<void> resolveSelectedAddress(
      double lat,
      double lng,
      void Function(VoidCallback) update,
    ) async {
      final seq = ++addressSeq;
      resolvingAddress = true;
      update(() {});
      final address = await widget.api.reverseGeocode(lat, lng);
      if (seq == addressSeq) {
        update(() {
          selectedAddress = address;
          resolvingAddress = false;
        });
      }
    }

    if (_currentLat == null || _currentLng == null) {
      final pos = await GlobeMapController.getCurrentPosition();
      if (pos != null) {
        selectedLat = pos.lat;
        selectedLng = pos.lng;
        if (mounted) {
          setState(() {
            _currentLat = pos.lat;
            _currentLng = pos.lng;
          });
        }
      }
    }
    final searchController = TextEditingController();
    final mapController = GlobeMapController();
    List<JsonMap> searchResults = [];
    setState(() => _isModalOpen = true);
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            if (!initialAddressResolved &&
                (selectedLat != null && selectedLng != null) &&
                selectedAddress == null) {
              initialAddressResolved = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                resolveSelectedAddress(
                  selectedLat,
                  selectedLng,
                  setDialogState,
                );
              });
            }
            return Dialog.fullscreen(
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: searchController,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '住所・地域・駅・場所名で検索',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: (query) async {
                                searchResults =
                                    await _runDurationAwareAction(
                                      () => widget.api.searchPlaces(query),
                                    ) ??
                                    [];
                                setDialogState(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: '検索',
                            onPressed: () async {
                              searchResults =
                                  await _runDurationAwareAction(
                                    () => widget.api.searchPlaces(
                                      searchController.text,
                                    ),
                                  ) ??
                                  [];
                              setDialogState(() {});
                            },
                            icon: const Icon(Icons.search),
                          ),
                        ],
                      ),
                    ),
                    if (searchResults.isNotEmpty)
                      SizedBox(
                        height: 150,
                        child: ListView(
                          children: searchResults
                              .map(
                                (result) => ListTile(
                                  dense: true,
                                  title: Text(result['name'].toString()),
                                  subtitle: Text(result['subtitle'].toString()),
                                  onTap: () {
                                    selectedLat = (result['lat'] as num)
                                        .toDouble();
                                    selectedLng = (result['lng'] as num)
                                        .toDouble();
                                    mapController.flyTo(
                                      selectedLat,
                                      selectedLng,
                                      zoom: 14,
                                    );
                                    resolveSelectedAddress(
                                      selectedLat,
                                      selectedLng,
                                      setDialogState,
                                    );
                                    setDialogState(() {});
                                  },
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    Expanded(
                      child: GlobeMapWidget(
                        controller: mapController,
                        initialLat: selectedLat,
                        initialLng: selectedLng,
                        initialZoom: 11.5,
                        pins: [
                          if (selectedLat != _currentLat ||
                              selectedLng != _currentLng)
                            {
                              'id': -2147483646,
                              'latitude': selectedLat,
                              'longitude': selectedLng,
                              'place_name': '選択した自宅候補',
                              'is_official': false,
                            },
                        ],
                        currentLat: _currentLat,
                        currentLng: _currentLng,
                        homeLat: _homeLat,
                        homeLng: _homeLng,
                        themeColorHex:
                            '#${widget.themeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
                        interactive: true,
                        onMapTap: (lat, lng) {
                          setDialogState(() {
                            selectedLat = lat;
                            selectedLng = lng;
                          });
                          resolveSelectedAddress(lat, lng, setDialogState);
                        },
                        onPinTap: (_) {},
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _homeLat == selectedLat && _homeLng == selectedLng
                                ? '設定済み'
                                : '地図をタップして位置を選択',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: Theme.of(ctx).dividerColor,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '選択中の場所',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                if (resolvingAddress)
                                  const Row(
                                    children: [
                                      SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Text('住所を取得中...'),
                                    ],
                                  )
                                else
                                  Text(
                                    selectedAddress ?? '地図をタップするか現在地を取得してください',
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              TextButton.icon(
                                onPressed: () async {
                                  final pos =
                                      await GlobeMapController.getCurrentPosition();
                                  if (pos == null) {
                                    if (!ctx.mounted) return;
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(
                                        content: Text('現在地を取得できませんでした'),
                                      ),
                                    );
                                    return;
                                  }
                                  setDialogState(() {
                                    selectedLat = pos.lat;
                                    selectedLng = pos.lng;
                                    _currentLat = pos.lat;
                                    _currentLng = pos.lng;
                                  });
                                  resolveSelectedAddress(
                                    pos.lat,
                                    pos.lng,
                                    setDialogState,
                                  );
                                  mapController.flyTo(
                                    pos.lat,
                                    pos.lng,
                                    zoom: 14,
                                  );
                                },
                                icon: const Icon(Icons.my_location),
                                label: const Text('現在地'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await widget.api.updateHomeLocation(
                                    null,
                                    null,
                                  );
                                  await widget.api.saveCachedHomeAddress(null);
                                  if (!mounted) return;
                                  setState(() {
                                    _homeLat = null;
                                    _homeLng = null;
                                    _homeAddress = null;
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                                child: const Text('解除'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('キャンセル'),
                              ),
                              FilledButton(
                                onPressed: _isSavingHome
                                    ? null
                                    : () async {
                                        setState(() => _isSavingHome = true);
                                        setDialogState(() {});
                                        try {
                                          await widget.api.updateHomeLocation(
                                            selectedLat,
                                            selectedLng,
                                          );
                                          final address = await widget.api
                                              .reverseGeocode(
                                                selectedLat,
                                                selectedLng,
                                              );
                                          await widget.api
                                              .saveCachedHomeAddress(address);
                                          if (!mounted) return;
                                          setState(() {
                                            _homeLat = selectedLat;
                                            _homeLng = selectedLng;
                                            _homeAddress = address;
                                            _isSavingHome = false;
                                          });
                                          if (ctx.mounted) Navigator.pop(ctx);
                                        } catch (_) {
                                          if (mounted) {
                                            setState(
                                              () => _isSavingHome = false,
                                            );
                                          }
                                        } finally {
                                          if (ctx.mounted)
                                            setDialogState(() {});
                                        }
                                      },
                                child: _isSavingHome
                                    ? const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                          SizedBox(width: 8),
                                          Text('情報設定中...'),
                                        ],
                                      )
                                    : const Text('保存'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _isModalOpen = false);
    }
  }

  Future<void> _showUsernameDialog() async {
    final ctrl = TextEditingController(text: _me?['username'] as String?);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ユーザーネーム変更'),
        content: TextField(controller: ctrl),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              await widget.api.updateUsername(ctrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              final me = await widget.api.getMe();
              if (mounted) setState(() => _me = me);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _showProfileEditDialog() async {
    final usernameCtrl = TextEditingController(
      text: _me?['username']?.toString() ?? '',
    );
    final emailCtrl = TextEditingController(
      text: _me?['email']?.toString() ?? '',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('プロフィール編集'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: usernameCtrl,
              decoration: const InputDecoration(labelText: 'ユーザーネーム'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: emailCtrl,
              decoration: const InputDecoration(labelText: 'メールアドレス'),
              keyboardType: TextInputType.emailAddress,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final updated = await widget.api.updateProfile(
                  username: usernameCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (mounted) {
                  setState(() {
                    _me ??= <String, dynamic>{};
                    _me!['username'] = updated['username'];
                    _me!['email'] = updated['email'];
                  });
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text(
                        e.toString().replaceFirst('Exception: ', ''),
                      ),
                    ),
                  );
                }
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPasswordDialog() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => PasswordChangePage(api: widget.api)),
    );
  }

  Future<void> _showWallpaperDialog() async {
    final presets = {
      'default': 'デフォルト',
      'pink_grad': 'ピンク',
      'blue_grad': 'ブルー',
      'gold_grad': 'ゴールド',
      'dark_stage': 'ダークステージ',
    };
    String selected = _wallpaper;
    final customCtrl = TextEditingController(
      text: selected.startsWith('http') ? selected : '',
    );
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '壁紙変更',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: presets.entries
                      .map(
                        (entry) => ChoiceChip(
                          label: Text(entry.value),
                          selected: selected == entry.key,
                          onSelected: (_) =>
                              setSheetState(() => selected = entry.key),
                        ),
                      )
                      .toList(),
                ),
                TextField(
                  controller: customCtrl,
                  decoration: const InputDecoration(labelText: 'カスタムURL'),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      selected = customCtrl.text.trim().isEmpty
                          ? selected
                          : customCtrl.text.trim();
                      await widget.api.updateWallpaper(selected);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) setState(() => _wallpaper = selected);
                    },
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _wallpaperDecoration() {
    if (_isDarkMode) {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF080B16),
            Color.lerp(const Color(0xFF080B16), widget.themeColor, 0.24)!,
          ],
        ),
      );
    }
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFFFFFFF),
          Color.lerp(const Color(0xFFFFFFFF), widget.themeColor, 0.14)!,
        ],
      ),
    );
  }

  Widget _groupedTodoCard(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Column(children: children),
  );

  Widget _buildTodoTab() {
    var todos = List<dynamic>.from(_todos);
    if (_todoSegment == 0) {
      todos = todos.where((t) => t['is_completed'] != true).toList();
    } else if (_todoSegment == 1) {
      todos = todos.where((t) => t['is_favorite'] == true).toList();
    } else {
      todos = todos.where((t) => t['is_completed'] == true).toList();
    }
    if (_todoSort == 'タイトル (A–Z)') {
      todos.sort(
        (a, b) => (a['title'] ?? '').toString().compareTo(
          (b['title'] ?? '').toString(),
        ),
      );
    } else {
      todos.sort((a, b) {
        final ad = a['due_date']?.toString();
        final bd = b['due_date']?.toString();
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final sections = <String, List<dynamic>>{};
    for (final todo in todos) {
      String section = '期限なし';
      final date = todo['due_date']?.toString();
      if (date != null && date.isNotEmpty) {
        final d = DateTime.tryParse(date);
        if (d != null) {
          final dd = DateTime(d.year, d.month, d.day);
          if (dd == today)
            section = '今日が期限';
          else if (dd == tomorrow)
            section = '明日が期限';
          else
            section = '${d.month}月${d.day}日期限';
        }
      }
      sections.putIfAbsent(section, () => []).add(todo);
    }
    return Container(
      color: const Color(0xFFF2F2F7),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _todoSegment,
                    children: const {
                      0: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('未完了'),
                      ),
                      1: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('重要'),
                      ),
                      2: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('完了'),
                      ),
                    },
                    onValueChanged: (v) =>
                        setState(() => _todoSegment = v ?? 0),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _showTodoDialog,
                  icon: const Icon(Icons.add),
                  label: const Text('推しごとを追加'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text(
                  '並べ替え',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                DropdownButton<String>(
                  value: _todoSort,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: '期限日', child: Text('期限日')),
                    DropdownMenuItem(
                      value: 'タイトル (A–Z)',
                      child: Text('タイトル (A–Z)'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _todoSort = v ?? '期限日'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: sections.entries.expand((entry) {
                return [
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: Text(
                      entry.key,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.black54,
                      ),
                    ),
                  ),
                  _groupedTodoCard([
                    for (var i = 0; i < entry.value.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      Builder(
                        builder: (context) {
                          final todo = entry.value[i];
                          final completed = todo['is_completed'] == true;
                          final priority =
                              todo['priority']?.toString() ?? 'MEDIUM';
                          final priorityLabel = priority == 'HIGH'
                              ? '高'
                              : priority == 'LOW'
                              ? '低'
                              : '中';
                          final colorHex = '#FF69B4';
                          final groupColor = hexToColor(colorHex);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: InkWell(
                              onTap: () async {
                                await widget.api.toggleTodo(todo['id'] as int);
                                await _loadActivity();
                              },
                              child: Icon(
                                completed
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: completed
                                    ? widget.themeColor
                                    : Colors.grey,
                              ),
                            ),
                            title: Text(
                              todo['title']?.toString() ?? '',
                              style: TextStyle(
                                decoration: completed
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: completed ? Colors.grey : Colors.black,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  todo['memo']?.toString() ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    if (todo['due_date'] != null)
                                      Chip(
                                        label: Text(
                                          todo['due_date'].toString(),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    if (todo['due_time'] != null)
                                      Chip(
                                        label: Text(
                                          todo['due_time'].toString(),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    Chip(
                                      label: Text(priorityLabel),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    Chip(
                                      label: Text(
                                        todo['group_name']?.toString() ?? '',
                                      ),
                                      backgroundColor: groupColor.withValues(
                                        alpha: 0.18,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    todo['is_favorite'] == true
                                        ? Icons.star
                                        : Icons.star_border,
                                    color: todo['is_favorite'] == true
                                        ? Colors.amber
                                        : Colors.grey,
                                  ),
                                  onPressed: () async {
                                    await widget.api.updateTodo(
                                      todoId: (todo['id'] as num).toInt(),
                                      groupId: (todo['group_id'] as num)
                                          .toInt(),
                                      title: todo['title'].toString(),
                                      dueDate: todo['due_date']?.toString(),
                                      dueTime: todo['due_time']?.toString(),
                                      memo: todo['memo']?.toString(),
                                      priority: priority,
                                      isFavorite: todo['is_favorite'] != true,
                                      isCompleted: completed,
                                    );
                                    await _loadActivity();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.more_horiz),
                                  onPressed: () async {
                                    await showCupertinoModalPopup<void>(
                                      context: context,
                                      builder: (ctx) => CupertinoActionSheet(
                                        actions: [
                                          CupertinoActionSheetAction(
                                            isDestructiveAction: true,
                                            onPressed: () async {
                                              Navigator.pop(ctx);
                                              await widget.api.deleteTodo(
                                                (todo['id'] as num).toInt(),
                                              );
                                              await _loadActivity();
                                            },
                                            child: const Text('削除'),
                                          ),
                                        ],
                                        cancelButton:
                                            CupertinoActionSheetAction(
                                              onPressed: () =>
                                                  Navigator.pop(ctx),
                                              child: const Text('キャンセル'),
                                            ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ]),
                ];
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenseTab() {
    final periodFiltered = _expenses.where((e) {
      final date = e['spent_date']?.toString() ?? '';
      if (_expensePeriodMode == 'month') {
        return date.startsWith(
          '${_expenseFilterYear.toString().padLeft(4, '0')}-${_expenseFilterMonth.toString().padLeft(2, '0')}',
        );
      }
      if (_expensePeriodMode == 'year') {
        return date.startsWith(_expenseFilterYear.toString().padLeft(4, '0'));
      }
      return true;
    }).toList();
    final filtered = _expenseFilterGroupId == null
        ? periodFiltered
        : periodFiltered
              .where((e) => e['group_id'] == _expenseFilterGroupId)
              .toList();
    final allTotal = periodFiltered.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );
    final totals = <int, int>{};
    for (final e in periodFiltered)
      totals[e['group_id'] as int] =
          (totals[e['group_id'] as int] ?? 0) + (e['amount'] as num).toInt();
    final categoryTotals = {for (final c in _expenseCategories) c: 0};
    for (final e in filtered) {
      final c = e['category'] as String;
      categoryTotals[c] =
          (categoryTotals[c] ?? 0) + (e['amount'] as num).toInt();
    }
    final total = filtered.fold<int>(
      0,
      (sum, e) => sum + (e['amount'] as num).toInt(),
    );
    final configuredGroupIds = <int>{};
    for (final oshi in _userOshis) {
      final id = (oshi['group_id'] as num?)?.toInt();
      if (id != null) configuredGroupIds.add(id);
    }
    if (_expenseFilterGroupId != null &&
        !configuredGroupIds.contains(_expenseFilterGroupId)) {
      _expenseFilterGroupId = null;
    }
    final configuredGroups = <JsonMap>[];
    for (final oshi in _userOshis) {
      final id = (oshi['group_id'] as num?)?.toInt();
      final name = oshi['group_name']?.toString();
      if (id != null &&
          name != null &&
          name.isNotEmpty &&
          !configuredGroups.any((g) => g['id'] == id)) {
        configuredGroups.add({'id': id, 'name': name});
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('全推し合算 合計金額'),
                Text(
                  '¥$allTotal',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(
                  height: 72,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: totals.entries.map((entry) {
                      final name =
                          _expenses.firstWhere(
                                (e) => e['group_id'] == entry.key,
                              )['group_name']
                              as String;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [Text(name), Text('¥${entry.value}')],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        DropdownButtonFormField<int?>(
          initialValue: _expenseFilterGroupId,
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('全推し合算')),
            ...configuredGroups.map(
              (g) => DropdownMenuItem<int?>(
                value: g['id'] as int,
                child: Text(g['name'] as String),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _expenseFilterGroupId = value),
        ),
        const Text('カテゴリー別割合バー', style: TextStyle(fontWeight: FontWeight.bold)),
        if (total > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 18,
              child: Row(
                children: _expenseCategories.asMap().entries.map((entry) {
                  final amount = categoryTotals[entry.value] ?? 0;
                  if (amount == 0) return const SizedBox.shrink();
                  return Expanded(
                    flex: amount,
                    child: Container(color: _expenseCategoryColors[entry.key]),
                  );
                }).toList(),
              ),
            ),
          ),
        Wrap(
          children: _expenseCategories.asMap().entries.map((entry) {
            final amount = categoryTotals[entry.value] ?? 0;
            final percent = total == 0 ? 0 : (amount * 100 / total).round();
            return Padding(
              padding: const EdgeInsets.all(4),
              child: Text('${entry.value} ¥$amount ($percent%)'),
            );
          }).toList(),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _showExpenseDialog,
            icon: const Icon(Icons.add),
            label: const Text('+ 出費を記録'),
          ),
        ),
        ...filtered.map(
          (e) => Card(
            child: ListTile(
              title: Text(e['title'] as String),
              subtitle: Text('${e['group_name']}  •  ${e['spent_date']}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '¥${e['amount']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      await widget.api.deleteExpense(e['id'] as int);
                      await _loadActivity();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOshiSettingsTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        'マイ推し一覧 (${_userOshis.length} / $_maxOshiSlots 枠)',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      ..._userOshis.map((oshi) {
        final selected = _activeOshi?['id'] == oshi['id'];
        final color = hexToColor(
          oshi['member_color_hex']?.toString() ?? '#FF69B4',
        );
        return Card(
          color: selected ? color.withValues(alpha: 0.2) : null,
          child: ListTile(
            leading: CircleAvatar(backgroundColor: color),
            title: Text(oshi['group_name'] as String),
            subtitle: Text(oshi['member_name'] as String? ?? '箱推し（グループ全体）'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) const Icon(Icons.check_circle),
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () => _showOshiDialog(oshi: oshi),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => _deleteOshi(oshi),
                ),
              ],
            ),
            onTap: () async {
              _selectOshi(oshi);
              await _loadActivity();
              await _loadPinsAndRankings();
            },
          ),
        );
      }),
      FilledButton.icon(
        onPressed: _userOshis.length >= _maxOshiSlots || _groups.isEmpty
            ? null
            : () => _showOshiDialog(),
        icon: const Icon(Icons.add),
        label: const Text('新しい推しを追加'),
      ),
    ],
  );

  Widget _buildOshiSettingsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'マイ推し一覧 (${_userOshis.length} / $_maxOshiSlots 枠)',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      ..._userOshis.map((oshi) {
        final selected = _activeOshi?['id'] == oshi['id'];
        final colorHex = oshi['member_color_hex']?.toString() ?? '#FF69B4';
        final color = hexToColor(colorHex);
        return Card(
          color: selected ? color.withValues(alpha: 0.2) : null,
          child: ListTile(
            leading: CircleAvatar(backgroundColor: color),
            title: Text(oshi['group_name'] as String),
            subtitle: Text(oshi['member_name'] as String? ?? '箱推し（グループ全体）'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) const Icon(Icons.check_circle),
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () => _showOshiDialog(oshi: oshi),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => _deleteOshi(oshi),
                ),
              ],
            ),
            onTap: () async {
              _selectOshi(oshi);
              await _loadActivity();
              await _loadPinsAndRankings();
            },
          ),
        );
      }),
      FilledButton.icon(
        onPressed: _userOshis.length >= _maxOshiSlots || _groups.isEmpty
            ? null
            : () => _showOshiDialog(),
        icon: const Icon(Icons.add),
        label: const Text('新しい推しを追加'),
      ),
    ],
  );

  Widget _buildRankingTab() {
    if (!_showRankingChart) {
      return const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('現在この機能は非表示に設定されています'),
          ),
        ),
      );
    }
    final rankings = _rankings
        .where((raw) {
          final item = raw as JsonMap;
          final fanCount = item['fan_count'];
          return fanCount is! num || fanCount.toInt() > 0;
        })
        .cast<JsonMap>()
        .toList();
    final myGroupIds = _userOshis
        .map((o) => (o['group_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final myGroupNames = _userOshis
        .map((o) => o['group_name']?.toString())
        .whereType<String>()
        .toSet();
    bool isOwned(JsonMap item) {
      final groupId =
          (item['group_id'] as num?)?.toInt() ?? (item['id'] as num?)?.toInt();
      return groupId != null && myGroupIds.contains(groupId) ||
          myGroupNames.contains(item['group_name']?.toString());
    }

    rankings.sort((a, b) {
      final aCount = (a['fan_count'] as num?)?.toInt();
      final bCount = (b['fan_count'] as num?)?.toInt();
      final aScore = aCount ?? (a['ratio'] as num?)?.toDouble() ?? 0;
      final bScore = bCount ?? (b['ratio'] as num?)?.toDouble() ?? 0;
      final scoreOrder = bScore.compareTo(aScore);
      if (scoreOrder != 0) return scoreOrder;
      return isOwned(a) == isOwned(b)
          ? 0
          : isOwned(a)
          ? -1
          : 1;
    });

    final cards = <Widget>[
      const Text(
        '推しグループ対抗チャート',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 12),
    ];
    for (var index = 0; index < rankings.length; index++) {
      final item = rankings[index];
      final groupId =
          (item['group_id'] as num?)?.toInt() ?? (item['id'] as num?)?.toInt();
      if (groupId == null) continue;
      final key = _rankingItemKeys.putIfAbsent(groupId, GlobalKey.new);
      final ratio = ((item['ratio'] as num?)?.toDouble() ?? 0.0).clamp(
        0.06,
        1.0,
      );
      final owned = myGroupIds.contains(groupId);
      final active = groupId == _activeGroupId;
      final showCount = _showRankingCount && item['fan_count'] != null;
      cards.add(
        Container(
          key: key,
          margin: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: owned
                ? () {
                    setState(() {
                      _oshipediaGroupId = groupId;
                      _tabIndex = 2;
                    });
                  }
                : null,
            child: Card(
              color: owned
                  ? widget.themeColor.withValues(
                      alpha: _isDarkMode ? 0.22 : 0.12,
                    )
                  : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: owned
                    ? BorderSide(
                        color: widget.themeColor,
                        width: active ? 2.5 : 1.5,
                      )
                    : BorderSide.none,
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: _isDarkMode
                                ? const Color(0xFF1E293B)
                                : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            '${item['rank'] ?? (index + 1)}位',
                            style: TextStyle(
                              color: _isDarkMode
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        CircleAvatar(backgroundColor: widget.themeColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  item['group_name'] as String,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (owned) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: widget.themeColor,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    active ? '現在の推し' : '推し',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (showCount) Text('${item['fan_count']}人'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 16,
                        color: Colors.grey.shade300,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: ratio,
                          child: Container(
                            decoration: BoxDecoration(
                              color: owned
                                  ? widget.themeColor
                                  : Colors.grey.shade500,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_pendingRankingScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pendingRankingScroll = false;
        int? targetId = _activeGroupId;
        if (targetId == null || !_rankingItemKeys.containsKey(targetId)) {
          targetId = myGroupIds.cast<int?>().firstWhere(
            (id) => id != null && _rankingItemKeys.containsKey(id),
            orElse: () => null,
          );
        }
        final context = targetId == null
            ? null
            : _rankingItemKeys[targetId]?.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.35,
            duration: const Duration(milliseconds: 300),
          );
        }
      });
    }

    return SingleChildScrollView(
      controller: _rankingScrollController,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: cards,
      ),
    );
  }

  Future<void> _showCreatePostDialog() async {
    final textController = TextEditingController();
    final placeController = TextEditingController();
    final selectedImages = <({String name, Uint8List bytes})>[];
    final prefs = await SharedPreferences.getInstance();
    String visibility = prefs.getString('last_post_visibility') ?? 'PUBLIC';
    bool isSaving = false;
    double? lat;
    double? lng;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '投稿を追加',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: textController,
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      labelText: '本文',
                      hintText: '推し活の思い出を入力',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: isSaving || selectedImages.length >= 4
                        ? null
                        : () async {
                            final files = await ImagePicker().pickMultiImage(
                              limit: 4 - selectedImages.length,
                              maxWidth: 1600,
                              imageQuality: 85,
                            );
                            for (final file in files) {
                              if (selectedImages.length >= 4) break;
                              selectedImages.add((
                                name: file.name,
                                bytes: await file.readAsBytes(),
                              ));
                            }
                            setSheetState(() {});
                          },
                    icon: const Icon(Icons.add_photo_alternate),
                    label: Text('写真を追加 (${selectedImages.length}/4)'),
                  ),
                  if (selectedImages.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in selectedImages.asMap().entries)
                          Stack(
                            children: [
                              GestureDetector(
                                onTap: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => Dialog(
                                    child: InteractiveViewer(
                                      child: Image.memory(entry.value.bytes),
                                    ),
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.memory(
                                    entry.value.bytes,
                                    width: 76,
                                    height: 76,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 2,
                                top: 2,
                                child: IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  onPressed: isSaving
                                      ? null
                                      : () => setSheetState(() {
                                          selectedImages.removeAt(entry.key);
                                        }),
                                  icon: const CircleAvatar(
                                    radius: 10,
                                    backgroundColor: Colors.black54,
                                    child: Icon(
                                      Icons.close,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'PUBLIC', label: Text('全体へ共有')),
                      ButtonSegment(value: 'PRIVATE', label: Text('自身のみ')),
                    ],
                    selected: {visibility},
                    onSelectionChanged: isSaving
                        ? null
                        : (values) =>
                              setSheetState(() => visibility = values.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: placeController,
                    decoration: const InputDecoration(
                      labelText: '場所（任意）',
                      hintText: '例: 横浜アリーナ',
                      prefixIcon: Icon(Icons.location_on_outlined),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('キャンセル'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed:
                              isSaving ||
                                  (textController.text.trim().isEmpty &&
                                      selectedImages.isEmpty)
                              ? null
                              : () async {
                                  final groupId = _activeGroupId;
                                  if (groupId == null) {
                                    Navigator.pop(ctx);
                                    _showError('推しグループを選択してください');
                                    return;
                                  }
                                  setSheetState(() => isSaving = true);
                                  try {
                                    final photoUrls = <String>[];
                                    for (final image in selectedImages) {
                                      photoUrls.add(
                                        await widget.api.uploadImage(
                                          image.bytes,
                                          image.name,
                                        ),
                                      );
                                    }
                                    await widget.api.createPin(
                                      groupId: groupId,
                                      placeName: placeController.text.trim(),
                                      lat: lat,
                                      lng: lng,
                                      status: 'VISITED',
                                      memo: textController.text.trim().isEmpty
                                          ? null
                                          : textController.text.trim(),
                                      visibility: visibility,
                                      photoUrls: photoUrls,
                                    );
                                    await prefs.setString(
                                      'last_post_visibility',
                                      visibility,
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    await _loadPinsAndRankings();
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text('投稿を追加しました'),
                                            ),
                                          );
                                    }
                                  } catch (e) {
                                    _showError(e);
                                  }
                                },
                          child: const Text('投稿する'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    textController.dispose();
    placeController.dispose();
  }

  Future<void> _showTimelineEditDialog(Map<String, dynamic> pin) async {
    final placeController = TextEditingController(
      text: pin['place_name']?.toString() ?? '',
    );
    final memoController = TextEditingController(
      text: pin['memo']?.toString() ?? '',
    );
    String visibility = pin['visibility']?.toString() ?? 'PUBLIC';
    bool saving = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('投稿を編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: placeController,
                  decoration: const InputDecoration(labelText: '場所名'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: memoController,
                  decoration: const InputDecoration(labelText: '本文'),
                  minLines: 2,
                  maxLines: 5,
                ),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'PUBLIC', label: Text('全体へ共有')),
                    ButtonSegment(value: 'PRIVATE', label: Text('自身のみ')),
                  ],
                  selected: {visibility},
                  onSelectionChanged: saving
                      ? null
                      : (values) =>
                            setDialogState(() => visibility = values.first),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await widget.api.updatePin(
                          pinId: (pin['id'] as num).toInt(),
                          title: placeController.text.trim(),
                          placeName: placeController.text.trim(),
                          memo: memoController.text.trim(),
                          status: pin['status']?.toString() ?? 'VISITED',
                          visibility: visibility,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadPinsAndRankings();
                      } finally {
                        if (ctx.mounted) setDialogState(() => saving = false);
                      }
                    },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineTab() {
    final timelinePins = _pins.where((pin) {
      if (_activeGroupId == null) return false;
      return pin['group_id'] == _activeGroupId || pin['group_id'] == null;
    }).toList();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      itemCount: timelinePins.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 82,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final oshi in _userOshis)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: InkWell(
                          onTap: () {
                            final id = (oshi['group_id'] as num?)?.toInt();
                            if (id != null) {
                              setState(() => _activeOshi = oshi);
                              _loadPinsAndRankings();
                            }
                          },
                          child: Column(
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: widget.themeColor,
                                    width: 2,
                                  ),
                                ),
                                child: CircleAvatar(
                                  backgroundColor: widget.themeColor.withValues(
                                    alpha: 0.14,
                                  ),
                                  child: Text(
                                    (oshi['group_name']
                                                ?.toString()
                                                .trim()
                                                .isNotEmpty ==
                                            true
                                        ? oshi['group_name']
                                              .toString()
                                              .trim()[0]
                                        : '推'),
                                    style: TextStyle(
                                      color: widget.themeColor,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  oshi['group_name']?.toString() ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: InkWell(
                        onTap: _showCreatePostDialog,
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 29,
                              backgroundColor: widget.themeColor,
                              child: const Icon(Icons.add, color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            const Text('+ 投稿', style: TextStyle(fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (timelinePins.isEmpty)
                SizedBox(
                  height: 260,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.place_outlined,
                          size: 52,
                          color: widget.themeColor.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'まだ投稿がありません',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '推しの聖地を最初に共有しよう！',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _showCreatePostDialog,
                          child: const Text('最初の聖地を投稿する'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        index -= 1;
        final pin = timelinePins[index] as Map<String, dynamic>;
        final photos =
            (pin['photos'] as List?)?.map((e) => e.toString()).toList() ??
            <String>[];
        final visited = pin['status'] == 'VISITED';
        final createdAt = DateTime.tryParse(pin['created_at']?.toString() ?? '')
            ?.toLocal();
        final createdAtLabel = createdAt == null
            ? ''
            : '${createdAt.year.toString().padLeft(4, '0')}/${createdAt.month.toString().padLeft(2, '0')}/${createdAt.day.toString().padLeft(2, '0')} ${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}';
        final isPrivate = pin['visibility'] == 'PRIVATE';
        final isOwnPost =
            _currentUserId != null && pin['user_id'] == _currentUserId;
        final myReaction = pin['my_reaction']?.toString() ?? '';
        final reactionCounts = pin['reaction_counts'] is Map
            ? Map<String, dynamic>.from(pin['reaction_counts'] as Map)
            : <String, dynamic>{};
        return Container(
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).dividerColor.withValues(alpha: 0.35),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: widget.themeColor.withValues(alpha: 0.16),
                    child: Text(
                      (pin['username']?.toString().isNotEmpty == true
                          ? pin['username'].toString()[0]
                          : 'U'),
                      style: TextStyle(
                        color: widget.themeColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pin['username']?.toString() ?? 'ユーザー',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (createdAtLabel.isNotEmpty)
                          Text(
                            createdAtLabel,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: widget.themeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      pin['latitude'] == null || pin['longitude'] == null
                          ? '推し活記録'
                          : '聖地ピン',
                      style: TextStyle(fontSize: 11, color: widget.themeColor),
                    ),
                  ),
                  if (pin['latitude'] != null && pin['longitude'] != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: (visited ? widget.themeColor : Colors.amber)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        visited ? '訪問済み' : '行きたい',
                        style: TextStyle(
                          fontSize: 11,
                          color: visited ? widget.themeColor : Colors.brown,
                        ),
                      ),
                    ),
                  if (pin['visibility'] == 'PRIVATE')
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline, size: 12),
                          SizedBox(width: 3),
                          Text('自身のみ', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  if (isOwnPost)
                    IconButton(
                      tooltip: '編集',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _showTimelineEditDialog(pin),
                    ),
                  if (isOwnPost)
                    IconButton(
                      tooltip: '削除',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _deletePinWithUndo(pin),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (photos.isNotEmpty)
                if (photos.length == 1)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: GestureDetector(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => Dialog(
                          child: InteractiveViewer(
                            child: Image.network(photos.first),
                          ),
                        ),
                      ),
                      child: Image.network(
                        photos.first,
                        height: 280,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  )
                else
                  _TimelinePhotoCarousel(
                    photos: photos,
                    themeColor: widget.themeColor,
                  ),
              const SizedBox(height: 10),
              if ((pin['place_name']?.toString() ??
                      pin['title']?.toString() ??
                      '')
                  .isNotEmpty)
                Row(
                  children: [
                    const Icon(Icons.place, size: 17),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        pin['place_name']?.toString() ??
                            pin['title']?.toString() ??
                            '',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              if ((pin['memo']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  pin['memo'].toString(),
                  style: const TextStyle(height: 1.45),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  if (!isPrivate) ...[
                    for (final entry in const {
                      'like': '❤️',
                      'clap': '👏',
                      'sparkle': '✨',
                      'cry': '😭',
                      'party': '🎉',
                    }.entries)
                      _ReactionPill(
                        emoji: entry.value,
                        count:
                            (reactionCounts[entry.key] as num?)?.toInt() ?? 0,
                        selected: myReaction == entry.key,
                        themeColor: widget.themeColor,
                        onTap: () async {
                          final pinId = (pin['id'] as num).toInt();
                          final old = Map<String, dynamic>.from(pin);
                          setState(() {
                            final counts = Map<String, dynamic>.from(
                              reactionCounts,
                            );
                            if (myReaction == entry.key) {
                              counts[entry.key] =
                                  (((counts[entry.key] as num?)?.toInt() ?? 0) -
                                          1)
                                      .clamp(0, 999999);
                              pin['my_reaction'] = '';
                            } else {
                              if (myReaction.isNotEmpty)
                                counts[myReaction] =
                                    (((counts[myReaction] as num?)?.toInt() ??
                                                0) -
                                            1)
                                        .clamp(0, 999999);
                              counts[entry.key] =
                                  ((counts[entry.key] as num?)?.toInt() ?? 0) +
                                  1;
                              pin['my_reaction'] = entry.key;
                            }
                            pin['reaction_counts'] = counts;
                          });
                          try {
                            final result = await widget.api.toggleReaction(
                              pinId,
                              entry.key,
                            );
                            if (!mounted) return;
                            setState(() {
                              pin['my_reaction'] = result['my_reaction'];
                              pin['is_liked'] = result['is_liked'];
                              pin['likes_count'] = result['likes_count'];
                              pin['reaction_counts'] =
                                  result['reaction_counts'];
                            });
                          } catch (e) {
                            if (!mounted) return;
                            setState(() {
                              pin.clear();
                              pin.addAll(old);
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('リアクションを更新できませんでした: $e')),
                            );
                          }
                        },
                      ),
                  ],
                  const Spacer(),
                  if (pin['latitude'] != null && pin['longitude'] != null)
                    TextButton(
                      onPressed: () {
                        setState(() => _tabIndex = 1);
                        _mapManuallyDragged = true;
                        _globeController.jumpTo(
                          (pin['latitude'] as num).toDouble(),
                          (pin['longitude'] as num).toDouble(),
                          zoom: 14.5,
                        );
                      },
                      child: const Text('地図で見る'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActivityTab() => Container(
    decoration: _wallpaperDecoration(),
    child: Column(
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final entry in <int, String>{
                        5: 'プロフィール',
                        0: 'タイムライン',
                        1: '推しごとリスト',
                        2: '出費',
                        3: '対抗チャート',
                        4: 'ライブカウンター',
                      }.entries)
                        if (entry.key == 5 ||
                            (_activityTabVisible[entry.key] ?? true))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => setState(() {
                                _oshiActivityTab = entry.key;
                                if (entry.key == 3)
                                  _pendingRankingScroll = true;
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: _oshiActivityTab == entry.key
                                      ? widget.themeColor
                                      : Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  entry.value,
                                  softWrap: false,
                                  overflow: TextOverflow.visible,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: _oshiActivityTab == entry.key
                                        ? Colors.white
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'タブ表示設定',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _showActivityTabSettingsSheet,
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _oshiActivityTab,
            children: [
              _buildTimelineTab(),
              _buildTodoTab(),
              _buildExpenseTab(),
              _buildRankingTab(),
              _buildLiveCounterTabMain(),
              ProfileTab(
                key: ValueKey<String>(
                  'profile-tab:${(_activeOshi?['group_id'] as num?)?.toInt() ?? 0}',
                ),
                api: widget.api,
                themeColor: widget.themeColor,
                isDarkMode: _isDarkMode,
                me: _me,
                userOshis: _userOshis,
                activeOshi: _activeOshi,
                pins: _pins,
                liveCounters: _liveCounters,
                groups: _groups,
                onOpenProfileEdit: _showProfileEditDialog,
                onOpenOshiSettings: () => setState(() => _tabIndex = 3),
                onOpenMapTab: () => setState(() => _tabIndex = 1),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _showLiveCounterDialogMain({JsonMap? counter}) async {
    var date =
        DateTime.tryParse(counter?['event_date']?.toString() ?? '') ??
        DateTime.now().add(const Duration(days: 7));
    var useTime = counter?['event_time'] != null;
    var time = TimeOfDay.now();
    if (counter?['event_time'] != null) {
      final p = counter!['event_time'].toString().split(':');
      if (p.length == 2)
        time = TimeOfDay(
          hour: int.tryParse(p[0]) ?? 0,
          minute: int.tryParse(p[1]) ?? 0,
        );
    }
    final title = TextEditingController(
      text: counter?['title']?.toString() ?? '',
    );
    final memo = TextEditingController(
      text: counter?['memo']?.toString() ?? '',
    );
    final venue = TextEditingController(
      text: counter?['location_name']?.toString() ?? '',
    );
    double? lat = (counter?['lat'] as num?)?.toDouble();
    double? lng = (counter?['lng'] as num?)?.toDouble();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(counter == null ? 'ライブカウンター追加' : 'ライブカウンター編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: '題名'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '日付: ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                  ),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 365),
                      ),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                    );
                    if (picked != null) setDialogState(() => date = picked);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('時間（任意）'),
                  value: useTime,
                  onChanged: (v) => setDialogState(() => useTime = v),
                ),
                if (useTime)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '時間: ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                    ),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: time,
                      );
                      if (picked != null) setDialogState(() => time = picked);
                    },
                  ),
                TextField(
                  controller: memo,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'メモ（詳細）'),
                ),
                TextField(
                  controller: venue,
                  decoration: const InputDecoration(labelText: '場所（推しマップ連動）'),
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
                if (title.text.trim().isEmpty) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('題名を入力してください')));
                  return;
                }
                final payload = <String, dynamic>{
                  'title': title.text.trim(),
                  'event_date':
                      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                  'event_time': useTime
                      ? '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}'
                      : null,
                  'memo': memo.text.trim(),
                  'location_name': venue.text.trim(),
                  'lat': lat,
                  'lng': lng,
                  'group_id': _activeGroupId,
                };
                try {
                  if (counter == null) {
                    await widget.api.createLiveCounter(payload);
                  } else {
                    await widget.api.updateLiveCounter(
                      (counter['id'] as num).toInt(),
                      payload,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadActivity();
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          counter == null
                              ? 'ライブカウンターを追加しました'
                              : 'ライブカウンターを更新しました',
                        ),
                      ),
                    );
                } catch (e) {
                  _showError(e);
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveCounterTabMain() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'ライブカウンター',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          FilledButton.icon(
            onPressed: () => _showLiveCounterDialogMain(),
            icon: const Icon(Icons.add),
            label: const Text('追加'),
          ),
        ],
      ),
      if (_liveCounters.isEmpty)
        const Card(child: ListTile(title: Text('カウンターはまだありません'))),
      ..._liveCounters.map((counter) {
        final venue = counter['location_name']?.toString() ?? '';
        final lat = (counter['lat'] as num?)?.toDouble();
        final lng = (counter['lng'] as num?)?.toDouble();
        return Card(
          child: ListTile(
            title: Text(counter['title']?.toString() ?? ''),
            subtitle: Text(
              '${counter['event_date']}${counter['event_time'] != null ? ' ${counter['event_time']}' : ''}${venue.isNotEmpty ? '\n$venue' : ''}',
            ),
            isThreeLine: venue.isNotEmpty,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '編集',
                  icon: const Icon(Icons.edit),
                  onPressed: () => _showLiveCounterDialogMain(counter: counter),
                ),
                IconButton(
                  tooltip: '削除',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    try {
                      await widget.api.deleteLiveCounter(
                        (counter['id'] as num).toInt(),
                      );
                      await _loadActivity();
                      if (mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('ライブカウンターを削除しました')),
                        );
                    } catch (e) {
                      _showError(e);
                    }
                  },
                ),
              ],
            ),
            onTap: lat == null || lng == null
                ? null
                : () {
                    setState(() => _tabIndex = 1);
                    _globeController.flyTo(lat, lng, zoom: 14);
                    _showLocationInfoSheet(lat, lng, featureName: venue);
                  },
          ),
        );
      }),
    ],
  );

  Widget _buildSettingsTab() => Container(
    decoration: _wallpaperDecoration(),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'プロフィール',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _showProfileEditDialog,
                      icon: const Icon(Icons.edit, size: 16),
                      label: const Text('編集'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('ユーザー名'),
                Text(
                  _me?['username'] as String? ?? '',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('メールアドレス'),
                Text(_me?['email'] as String? ?? ''),
                const Divider(height: 24),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.home),
                  title: const Text('自宅エリア設定'),
                  subtitle: Text(
                    _homeLat == null || _homeLng == null
                        ? '未設定'
                        : (_homeAddress?.isNotEmpty == true
                              ? _homeAddress!
                              : '住所を取得中...'),
                  ),
                  trailing: TextButton(
                    onPressed: _showHomeLocationDialog,
                    child: const Text('設定'),
                  ),
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '保有ポイント: $_points pt',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _points >= 100 && _maxOshiSlots < 5
                          ? () async {
                              try {
                                final result = await widget.api
                                    .redeemOshiSlot();
                                if (!mounted) return;
                                setState(() {
                                  _points = (result['points'] as num).toInt();
                                  _maxOshiSlots =
                                      (result['max_oshi_slots'] as num).toInt();
                                  if (_me != null) {
                                    _me!['points'] = _points;
                                    _me!['max_oshi_slots'] = _maxOshiSlots;
                                  }
                                });
                              } catch (e) {
                                _showError(e);
                              }
                            }
                          : null,
                      child: const Text('ポイント交換'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: const Icon(Icons.favorite),
                  title: const Text('マイ推し'),
                  subtitle: Text('${_userOshis.length} / $_maxOshiSlots 枠'),
                ),
                ..._userOshis.map((oshi) {
                  final locked = _oshiIsLocked(oshi);
                  return ListTile(
                    title: Text(
                      '${oshi['group_name'] ?? ''}${oshi['member_name'] != null ? ' (${oshi['member_name']})' : ''}',
                    ),
                    subtitle: locked
                        ? Row(
                            children: [
                              const Icon(Icons.lock_outline, size: 16),
                              const SizedBox(width: 4),
                              Text(_oshiRemainingLabel(oshi)),
                            ],
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: locked ? _oshiRemainingLabel(oshi) : '編集',
                          icon: Icon(locked ? Icons.lock_outline : Icons.edit),
                          onPressed: locked
                              ? null
                              : () => _showOshiDialog(oshi: oshi),
                        ),
                        IconButton(
                          tooltip: locked ? _oshiRemainingLabel(oshi) : '削除',
                          icon: Icon(
                            locked ? Icons.lock_outline : Icons.delete_outline,
                          ),
                          onPressed: locked ? null : () => _deleteOshi(oshi),
                        ),
                      ],
                    ),
                    onTap: () => _selectOshi(oshi),
                  );
                }),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed:
                        _userOshis.length < _maxOshiSlots && _groups.isNotEmpty
                        ? () => _showOshiDialog()
                        : null,
                    icon: const Icon(Icons.add),
                    label: const Text('推しを選択'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'テーマ設定',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children:
                      [
                            '#EC4899',
                            '#FF69B4',
                            '#3155D9',
                            '#00CBB3',
                            '#FF355E',
                            '#FFD84D',
                            '#F43F5E',
                            '#DC2626',
                            '#EA580C',
                            '#FF9F43',
                            '#F59E0B',
                            '#FACC15',
                            '#84CC16',
                            '#22C55E',
                            '#10B981',
                            '#14B8A6',
                            '#06B6D4',
                            '#38BDF8',
                            '#0284C7',
                            '#2563EB',
                            '#4F46E5',
                            '#6366F1',
                            '#7C3AED',
                            '#A855F7',
                            '#C026D3',
                            '#FFB6C1',
                            '#FB7185',
                            '#92400E',
                            '#64748B',
                            '#334155',
                          ]
                          .map(
                            (hex) => GestureDetector(
                              onTap: () async {
                                try {
                                  await widget.api.updateAppThemeColor(hex);
                                  widget.onThemeColorChanged(hexToColor(hex));
                                  if (mounted) setState(() {});
                                } catch (e) {
                                  _showError(e);
                                }
                              },
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: hexToColor(hex),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color:
                                        widget.themeColor.toARGB32() ==
                                            hexToColor(hex).toARGB32()
                                        ? (_isDarkMode
                                              ? Colors.white
                                              : const Color(0xFF0F172A))
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child:
                                    widget.themeColor.toARGB32() ==
                                        hexToColor(hex).toARGB32()
                                    ? Icon(
                                        Icons.check,
                                        size: 18,
                                        color:
                                            hexToColor(hex).computeLuminance() >
                                                0.55
                                            ? const Color(0xFF0F172A)
                                            : Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          )
                          .toList(),
                ),
                const Divider(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.dark_mode),
                  title: const Text('ダークモード'),
                  value: _isDarkMode,
                  onChanged: (value) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('is_dark_mode', value);
                    widget.onDarkModeChanged(value);
                    if (mounted) setState(() => _isDarkMode = value);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        OshipediaTransferButton(api: widget.api, userOshis: _userOshis),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _showPasswordDialog,
            icon: const Icon(Icons.lock),
            label: const Text('パスワード変更'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  scrollable: true,
                  backgroundColor: _isDarkMode
                      ? const Color(0xFF131B31)
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: widget.themeColor.withValues(alpha: 0.6),
                      width: 2,
                    ),
                  ),
                  icon: CircleAvatar(
                    backgroundColor: widget.themeColor.withValues(alpha: 0.16),
                    foregroundColor: widget.themeColor,
                    child: const Icon(Icons.logout),
                  ),
                  titleTextStyle: const TextStyle(
                    color: Color(0xFFF8FAFC),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  contentTextStyle: const TextStyle(color: Color(0xFFCBD5E1)),
                  title: const Text('ログアウトしますか？'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('キャンセル'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: widget.themeColor,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('ログアウト'),
                    ),
                  ],
                ),
              );
              if (confirmed == true) widget.onLogout();
            },
            icon: const Icon(Icons.logout),
            label: const Text('ログアウト'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () async {
              final username = _me?['username']?.toString() ?? '';
              final textCtrl = TextEditingController();
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => StatefulBuilder(
                  builder: (ctx, setDialogState) {
                    return AlertDialog(
                      scrollable: true,
                      backgroundColor: _isDarkMode
                          ? const Color(0xFF131B31)
                          : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: widget.themeColor.withValues(alpha: 0.6),
                          width: 2,
                        ),
                      ),
                      icon: CircleAvatar(
                        backgroundColor: widget.themeColor.withValues(
                          alpha: 0.16,
                        ),
                        foregroundColor: widget.themeColor,
                        child: const Icon(Icons.delete_forever),
                      ),
                      titleTextStyle: TextStyle(
                        color: _isDarkMode
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      contentTextStyle: TextStyle(
                        color: _isDarkMode
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                      ),
                      title: const Text('アカウント削除'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '現在のユーザーネーム: $username',
                            style: TextStyle(
                              color: _isDarkMode
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '確認のため、ユーザーネームを正確に入力してください。',
                            style: TextStyle(
                              color: _isDarkMode
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: textCtrl,
                            style: TextStyle(
                              color: _isDarkMode
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFF0F172A),
                            ),
                            onChanged: (_) => setDialogState(() {}),
                            decoration: InputDecoration(
                              hintText: 'ユーザーネーム',
                              hintStyle: TextStyle(
                                color: _isDarkMode
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('キャンセル'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.themeColor,
                          ),
                          onPressed: textCtrl.text == username
                              ? () => Navigator.pop(ctx, true)
                              : null,
                          child: const Text('アカウントを削除する'),
                        ),
                      ],
                    );
                  },
                ),
              );
              if (confirmed != true) return;
              try {
                await widget.api.deleteAccount();
                await widget.api.clearToken();
                if (!mounted) return;
                widget.onLogout();
              } catch (e) {
                _showError(e);
              }
            },
            icon: const Icon(Icons.delete_forever),
            label: const Text('アカウント削除'),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    int? daysCount;
    final startedAt = _activeOshi?['started_at']?.toString();
    if (startedAt != null && startedAt.isNotEmpty) {
      try {
        daysCount =
            DateTime.now().difference(DateTime.parse(startedAt)).inDays + 1;
      } catch (_) {
        daysCount = null;
      }
    }
    final groupName =
        _activeOshi?['group_name']?.toString() ??
        _selectedGroup?['name']?.toString() ??
        '推しマップ';
    final memberName = _activeOshi?['member_name']?.toString();
    final title = memberName == null || memberName.isEmpty
        ? groupName
        : '$groupName ($memberName)';

    Widget liveCountdownBadge() {
      JsonMap? nearest;
      DateTime? nearestDate;
      for (final raw in _liveCounters) {
        final counter = Map<String, dynamic>.from(raw as Map);
        if (counter['dismissed'] == true) continue;
        final date = DateTime.tryParse(
          '${counter['event_date']} ${counter['event_time']?.toString() ?? '00:00'}',
        );
        if (date == null || !date.isAfter(DateTime.now())) continue;
        if (nearestDate == null || date.isBefore(nearestDate)) {
          nearest = counter;
          nearestDate = date;
        }
      }
      if (nearest == null || nearestDate == null)
        return const SizedBox.shrink();
      final remaining = nearestDate.difference(DateTime.now());
      final label = remaining.inDays > 0
          ? 'あと${remaining.inDays}日${remaining.inHours % 24}時間'
          : 'あと${remaining.inHours}時間${remaining.inMinutes % 60}分';
      return Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: widget.themeColor.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: widget.themeColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () => _showLiveCounterDialogMain(counter: nearest),
              child: Text(
                '🎫 ${nearest['title'] ?? ''} $label',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () async {
                await widget.api.dismissLiveCounter(
                  (nearest!['id'] as num).toInt(),
                );
                await _loadActivity();
              },
              child: const Text(
                '×',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: widget.themeColor.withValues(alpha: 0.15),
        actions: null,
        title: Row(
          children: [
            Flexible(
              child: _userOshis.isEmpty
                  ? InkWell(
                      onTap: () => setState(() => _tabIndex = 3),
                      child: const Text(
                        '推しを選ぼう',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    )
                  : _userOshis.length > 1
                  ? PopupMenuButton<JsonMap>(
                      tooltip: '表示する推しグループを切り替え',
                      onSelected: (oshi) async {
                        setState(() => _oshipediaGroupId = null);
                        _selectOshi(oshi);
                        await _loadActivity();
                        await _loadPinsAndRankings();
                      },
                      itemBuilder: (context) => _userOshis.map((oshi) {
                        final name = oshi['group_name']?.toString() ?? 'グループ';
                        final member = oshi['member_name']?.toString();
                        final label = member == null || member.isEmpty
                            ? name
                            : '$name ($member)';
                        return PopupMenuItem<JsonMap>(
                          value: oshi,
                          child: Row(
                            children: [
                              Expanded(child: Text(label)),
                              if (_activeOshi?['id'] == oshi['id'])
                                const Icon(Icons.check, size: 18),
                            ],
                          ),
                        );
                      }).toList(),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down),
                        ],
                      ),
                    )
                  : InkWell(
                      onTap: () {
                        if (_tabIndex == 2) {
                          setState(() => _oshipediaGroupId = null);
                        }
                      },
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
            ),
            if (daysCount != null) ...[
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: widget.themeColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  '推してから $daysCount 日目',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
            liveCountdownBadge(),
          ],
        ),
      ),
      body: SafeArea(
        top: true,
        bottom: false,
        child: Stack(
          children: [
            if (_wallpaper == 'dark_stage')
              const Positioned.fill(
                child: ColoredBox(color: Color(0x660F172A)),
              ),
            IndexedStack(
              index: _tabIndex,
              children: [
                RefreshIndicator(
                  onRefresh: _refreshAllData,
                  child: _buildActivityTab(),
                ),
                Stack(
                  children: [
                    Column(
                      children: [
                        if (!_isMapInteracting)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                            child: TextField(
                              focusNode: _searchFocusNode,
                              controller: _placeSearchController,
                              onTap: () => setState(() {
                                _showMapSearchHistory =
                                    _placeSearchController.text
                                        .trim()
                                        .isEmpty &&
                                    _mapSearchHistory.isNotEmpty;
                                if (_placeSearchController.text
                                    .trim()
                                    .isNotEmpty) {
                                  _placeSearchResults = [];
                                }
                              }),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: '会場・駅・スポット名を検索',
                                border: const OutlineInputBorder(),
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_placeSearchController.text.isNotEmpty)
                                      IconButton(
                                        icon: const Icon(Icons.clear),
                                        onPressed: () {
                                          _placeSearchController.clear();
                                          ++_searchRequestSeq;
                                          _placeSearchDebounce?.cancel();
                                          setState(() {
                                            _placeSearchResults = [];
                                            _showMapSearchHistory =
                                                _searchFocusNode.hasFocus &&
                                                _mapSearchHistory.isNotEmpty;
                                          });
                                        },
                                      ),
                                    IconButton(
                                      icon: const Icon(Icons.search),
                                      onPressed: () => _performPlaceSearch(
                                        _placeSearchController.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              onChanged: (value) {
                                _placeSearchDebounce?.cancel();
                                ++_searchRequestSeq;
                                final query = value.trim();
                                if (query.isEmpty) {
                                  setState(() {
                                    _placeSearchResults = [];
                                    _showMapSearchHistory =
                                        _searchFocusNode.hasFocus &&
                                        _mapSearchHistory.isNotEmpty;
                                  });
                                  return;
                                }
                                setState(() {
                                  _showMapSearchHistory = false;
                                });
                                final seq = _searchRequestSeq;
                                _placeSearchDebounce = Timer(
                                  const Duration(milliseconds: 220),
                                  () {
                                    if (seq == _searchRequestSeq) {
                                      _predictPlaceSearch(query);
                                    }
                                  },
                                );
                              },
                              onSubmitted: (value) {
                                setState(() => _showMapSearchHistory = false);
                                _performPlaceSearch(value);
                              },
                            ),
                          ),
                        if (_showMapSearchHistory &&
                            _mapSearchHistory.isNotEmpty)
                          Container(
                            constraints: const BoxConstraints(maxHeight: 220),
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                            child: Material(
                              elevation: 3,
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    dense: true,
                                    title: const Text(
                                      '検索履歴',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    trailing: TextButton(
                                      onPressed: () async {
                                        final prefs =
                                            await SharedPreferences.getInstance();
                                        await prefs.remove(
                                          'map_search_history',
                                        );
                                        setState(() {
                                          _mapSearchHistory = [];
                                          _showMapSearchHistory = false;
                                        });
                                      },
                                      child: const Text('すべて削除'),
                                    ),
                                  ),
                                  ..._mapSearchHistory.map(
                                    (item) => ListTile(
                                      dense: true,
                                      leading: const Icon(Icons.history),
                                      title: Text(item),
                                      trailing: IconButton(
                                        tooltip: '履歴から削除',
                                        icon: const Text('×'),
                                        onPressed: () async {
                                          final prefs =
                                              await SharedPreferences.getInstance();
                                          setState(() {
                                            _mapSearchHistory =
                                                _mapSearchHistory
                                                    .where((e) => e != item)
                                                    .toList();
                                          });
                                          await prefs.setStringList(
                                            'map_search_history',
                                            _mapSearchHistory,
                                          );
                                        },
                                      ),
                                      onTap: () {
                                        _placeSearchController.text = item;
                                        ++_searchRequestSeq;
                                        _placeSearchDebounce?.cancel();
                                        setState(() {
                                          _showMapSearchHistory = false;
                                          _placeSearchResults = [];
                                        });
                                        _performPlaceSearch(item);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_placeSearchResults.isNotEmpty)
                          Container(
                            constraints: const BoxConstraints(maxHeight: 180),
                            child: Material(
                              elevation: 2,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const ListTile(
                                    dense: true,
                                    title: Text(
                                      '検索予想',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: ListView(
                                      shrinkWrap: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      children: _placeSearchResults
                                          .map(
                                            (result) => ListTile(
                                              dense: true,
                                              title: Text(
                                                result['name'].toString(),
                                              ),
                                              subtitle: Text(
                                                result['subtitle'].toString(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              onTap: () {
                                                FocusScope.of(context)
                                                    .unfocus();
                                                ++_searchRequestSeq;
                                                _placeSearchDebounce?.cancel();
                                                GlobeMapController.recordAffinity(
                                                  'place',
                                                  result['name'].toString(),
                                                );
                                                _saveMapSearchHistory(
                                                  result['name'].toString(),
                                                );
                                                _placeSearchController.text =
                                                    result['name'].toString();
                                                setState(() {
                                                  _placeSearchResults = [];
                                                  _showMapSearchHistory = false;
                                                });
                                                _mapManuallyDragged = true;
                                                _globeController.jumpTo(
                                                  (result['lat'] as num)
                                                      .toDouble(),
                                                  (result['lng'] as num)
                                                      .toDouble(),
                                                  zoom: 14.5,
                                                );
                                                _showLocationInfoSheet(
                                                  (result['lat'] as num)
                                                      .toDouble(),
                                                  (result['lng'] as num)
                                                      .toDouble(),
                                                  featureName: result['name']
                                                      .toString(),
                                                );
                                              },
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (!_isMapInteracting)
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      tooltip: '地図の操作方法',
                                      icon: const Icon(Icons.info_outline),
                                      onPressed: () => setState(
                                        () => _showMapTapInstruction =
                                            !_showMapTapInstruction,
                                      ),
                                    ),
                                    for (final filter in const {
                                      'ALL': 'すべて',
                                      'OFFICIAL': '公式スポット',
                                      'VISITED': '訪問済み',
                                      'WANT_TO_GO': '行きたい',
                                      'MINE': '自分の投稿',
                                    }.entries)
                                      Builder(
                                        builder: (context) {
                                          final selected =
                                              _mapFilter == filter.key;
                                          final color = Theme.of(context)
                                              .colorScheme
                                              .primary;
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              right: 8,
                                            ),
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              onTap: () => setState(
                                                () => _mapFilter = filter.key,
                                              ),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 8,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: selected
                                                      ? color.withValues(
                                                          alpha: 0.14,
                                                        )
                                                      : null,
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                  border: Border.all(
                                                    color: selected
                                                        ? color
                                                        : Colors.grey.shade400,
                                                  ),
                                                ),
                                                child: Text(
                                                  filter.value,
                                                  softWrap: false,
                                                  overflow:
                                                      TextOverflow.visible,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),
                              if (_showMapTapInstruction)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  color: Colors.white,
                                  child: const Text(
                                    '地図をタップして場所や近くのスポットを表示します',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                ),
                            ],
                          ),
                        Expanded(
                          child: GlobeMapWidget(
                            key: const ValueKey<String>(
                              'single-map-page-globe',
                            ),
                            controller: _globeController,
                            initialLat: _currentLat ?? _homeLat ?? 35.6812,
                            initialLng: _currentLng ?? _homeLng ?? 139.7671,
                            initialZoom:
                                (_currentLat != null || _homeLat != null)
                                ? 13.5
                                : 13.0,
                            pins: _combinedMarkers,
                            currentLat: _currentLat,
                            currentLng: _currentLng,
                            homeLat: _homeLat,
                            homeLng: _homeLng,
                            themeColorHex:
                                '#${widget.themeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
                            interactive: !_isModalOpen,
                            onMapTap: (lat, lng) {
                              if (_isMapTapSuppressed) return;
                              _showLocationInfoSheet(lat, lng);
                            },
                            onFeatureTap:
                                (lat, lng, featureName, featureCategory) {
                                  if (_isMapTapSuppressed) return;
                                  GlobeMapController.recordAffinity(
                                    featureCategory,
                                    featureName,
                                  );
                                  _showLocationInfoSheet(
                                    lat,
                                    lng,
                                    featureName: featureName,
                                    featureCategory: featureCategory,
                                  );
                                },
                            onMapInteract: () {
                              ++_searchRequestSeq;
                              _placeSearchDebounce?.cancel();
                              _searchFocusNode.unfocus();
                              if (_showMapSearchHistory ||
                                  _placeSearchResults.isNotEmpty) {
                                setState(() {
                                  _showMapSearchHistory = false;
                                  _placeSearchResults = [];
                                });
                              }
                            },
                            onPinTap: (pin) => _showPinDetail(pin),
                            onInteractionStart: () {
                              _mapManuallyDragged = true;
                              if (!_isMapInteracting) {
                                setState(() => _isMapInteracting = true);
                              }
                            },
                            onInteractionEnd: () {
                              if (_isMapInteracting) {
                                setState(() => _isMapInteracting = false);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    if (!_isMapInteracting)
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 180),
                          opacity: 1,
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (_) => _suppressMapTaps(1500),
                            onPointerUp: (_) => _suppressMapTaps(900),
                            child: FloatingActionButton.extended(
                              onPressed: _moveToCurrentLocation,
                              icon: const Icon(Icons.my_location),
                              label: const Text('現在地'),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                OshipediaScreen(
                  api: widget.api,
                  themeColor: widget.themeColor,
                  isDarkMode: _isDarkMode,
                  groupId: _oshipediaGroupId ?? _activeGroupId,
                  groups: _groups,
                  userOshis: _userOshis,
                  onSelectGroup: (groupId) {
                    setState(() => _oshipediaGroupId = groupId);
                  },
                  onOpenSettings: () => setState(() => _tabIndex = 3),
                  onJumpToMapSpot: (lat, lng) {
                    setState(() => _tabIndex = 1);
                    _mapManuallyDragged = true;
                    _globeController.jumpTo(lat, lng, zoom: 14);
                  },
                  onSpotsUpdated: _loadPinsAndRankings,
                ),
                _buildSettingsTab(),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: _isMapInteracting && _tabIndex == 1
          ? null
          : SafeArea(
              top: false,
              child: NavigationBar(
                height: 64,
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) {
                  if (idx == 2) {
                    _oshipediaGroupId = null;
                  }
                  if (idx == 0) {
                    _oshiActivityTab = 5;
                  }
                  if (idx != 1) {
                    _placeSearchController.clear();
                    _placeSearchResults = [];
                    _isSearchingPlace = false;
                  }
                  setState(() => _tabIndex = idx);
                  _loadPinsAndRankings();
                  _suppressMapTaps(800);
                  if (idx == 1) _moveToCurrentLocation();
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.favorite),
                    label: '推し活',
                  ),
                  NavigationDestination(icon: Icon(Icons.map), label: '推しマップ'),
                  NavigationDestination(
                    icon: Icon(Icons.menu_book),
                    label: 'Oshipedia',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings),
                    label: '設定',
                  ),
                ],
              ),
            ),
    );
  }
}
