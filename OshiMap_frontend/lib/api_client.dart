import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef HeaderMap = Map<String, String>;
typedef JsonMap = Map<String, dynamic>;

class ApiClient {
  static final List<int> _requestLatencies = <int>[];
  static DateTime? _lastRequestAt;
  static final Map<String, String?> _reverseGeocodeCache = {};
  static final Map<String, Map<String, dynamic>> _placeRichInfoCache = {};
  static const Set<String> _genericPlaceWords = {
    'lake',
    'water',
    'reservoir',
    'pond',
    'river',
    'school',
    'university',
    'college',
    'kindergarten',
    'park',
    'garden',
    'building',
    'yes',
    'residential',
    'commercial',
    'industrial',
    'retail',
    'forest',
    'wood',
    'grass',
    'meadow',
    'station',
    'halt',
  };

  static bool isGenericPlaceName(String? value) {
    final name = value?.trim().toLowerCase() ?? '';
    return name.isEmpty || _genericPlaceWords.contains(name);
  }

  static int get rollingAverageLatency {
    if (_requestLatencies.isEmpty) return 0;
    return _requestLatencies.fold<int>(0, (sum, value) => sum + value) ~/
        _requestLatencies.length;
  }

  static bool get shouldPredictLongAction {
    final idleForLong =
        _lastRequestAt == null ||
        DateTime.now().difference(_lastRequestAt!).inMinutes >= 10;
    return idleForLong || rollingAverageLatency > 600;
  }

  static Future<T> trackRequest<T>(Future<T> Function() action) async {
    final stopwatch = Stopwatch()..start();
    try {
      return await action();
    } finally {
      stopwatch.stop();
      _requestLatencies.add(stopwatch.elapsedMilliseconds);
      if (_requestLatencies.length > 20) {
        _requestLatencies.removeAt(0);
      }
      _lastRequestAt = DateTime.now();
    }
  }

  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8080/api/v1',
  );

  final String baseUrl;

  ApiClient({String? baseUrl})
    : baseUrl = (baseUrl ?? defaultBaseUrl).replaceAll(RegExp(r'/+$'), '');

  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('jwt_token');
  }

  Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jwt_token', token);
  }

  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('jwt_token');
  }

  static bool isValidUserData(JsonMap? data) {
    if (data == null) return false;
    final id = data['id'];
    final username = data['username']?.toString().trim() ?? '';
    final email = data['email']?.toString().trim() ?? '';
    if (id is! num || id.toInt() <= 0) return false;
    return username.isNotEmpty && email.isNotEmpty;
  }

  Future<void> clearAuthSessionCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('jwt_token');
    await prefs.remove('cached_me');
    await prefs.remove('cached_user_oshis');
    await prefs.remove('active_oshi_group_id');
  }

  String resolveImageUrl(String? rawUrl) {
    var url = rawUrl?.trim() ?? '';
    if (url.isEmpty) return '';
    if (url.startsWith('//')) url = 'https:$url';
    if (url.startsWith('http://')) url = 'https://${url.substring(7)}';
    if (url.startsWith('https://')) return url;
    final uri = Uri.parse(baseUrl);
    final origin =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    if (url.startsWith('/')) return '$origin$url';
    return '$origin/$url';
  }

  Future<void> warmupHealth() async {
    final origin = baseUrl.replaceFirst(RegExp(r'/api/v1$'), '');
    final uri = Uri.parse('$origin/health');
    try {
      await _getWithRetry(uri, headers: await _headers(), label: 'health');
    } catch (_) {}
  }

  Future<http.Response> _getWithRetry(
    Uri uri, {
    required HeaderMap headers,
    String label = 'GET',
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= 2; attempt++) {
      try {
        final response = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 15));
        final isAuthEndpoint =
            uri.path.contains('/api/v1/auth/login') ||
            uri.path.contains('/api/v1/auth/register') ||
            uri.path.contains('/api/v1/auth/signup');
        if (response.statusCode == 401 && !isAuthEndpoint) {
          await clearToken();
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('cached_me');
          await prefs.remove('cached_user_oshis');
          await prefs.remove('active_oshi_group_id');
          debugPrint('API 401 URL=$uri detail=authenticated session expired');
          throw Exception('セッションの有効期限が切れました。再ログインしてください');
        }
        if (response.statusCode < 400) return response;
        if (response.statusCode >= 400 && response.statusCode < 500) {
          return response;
        }
        if (![502, 503, 504].contains(response.statusCode)) return response;
        lastError = Exception('サーバーエラー（HTTP ${response.statusCode}）');
        debugPrint(
          'API 5xx URL=$uri status=${response.statusCode} detail=${response.body}',
        );
      } on TimeoutException catch (error) {
        lastError = error;
        debugPrint('API timeout URL=$uri label=$label detail=$error');
      } catch (error) {
        lastError = error;
        debugPrint('API network URL=$uri label=$label detail=$error');
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(seconds: attempt == 0 ? 1 : 2));
      }
    }
    if (lastError is TimeoutException) {
      throw Exception('サーバーへの接続がタイムアウトしました。しばらくして再読み込みしてください');
    }
    if (lastError is Exception) throw lastError;
    throw Exception('ネットワークまたはCORSの接触に失敗しました。接続を確認してください');
  }

  JsonMap _decodeJsonMap(http.Response response, String label) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (error) {
      debugPrint(
        'API JSON URL=${response.request?.url} label=$label detail=$error',
      );
    }
    throw Exception('$label の応答形式が正しくありません');
  }

  List<dynamic> _decodeJsonList(http.Response response, String label) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is List) {
        return decoded.whereType<Map>().map((item) {
          final group = Map<String, dynamic>.from(item);
          final id = _positiveResponseId(group);
          if (id > 0) group['id'] = id;
          return group;
        }).toList();
      }
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        for (final key in <String>['groups', 'data', 'items']) {
          if (map[key] is List) {
            return (map[key] as List).whereType<Map>().map((item) {
              final group = Map<String, dynamic>.from(item);
              final id = _positiveResponseId(group);
              if (id > 0) group['id'] = id;
              return group;
            }).toList();
          }
        }
      }
    } catch (error) {
      debugPrint(
        'API JSON URL=${response.request?.url} label=$label detail=$error',
      );
    }
    throw Exception('$label の応答形式が正しくありません');
  }

  int _positiveResponseId(Map<String, dynamic> data) {
    final candidates = <Object?>[
      data['id'],
      data['group_id'],
      if (data['group'] is Map)
        Map<String, dynamic>.from(data['group'] as Map)['id'],
      if (data['data'] is Map) ...[
        Map<String, dynamic>.from(data['data'] as Map)['id'],
        Map<String, dynamic>.from(data['data'] as Map)['group_id'],
        if (Map<String, dynamic>.from(data['data'] as Map)['group'] is Map)
          Map<String, dynamic>.from(
            Map<String, dynamic>.from(data['data'] as Map)['group'] as Map,
          )['id'],
      ],
    ];
    for (final value in candidates) {
      final parsed = value is num
          ? value.toInt()
          : int.tryParse(value?.toString().trim() ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return 0;
  }

  JsonMap _withExtractedGroupId(JsonMap data) {
    final id = _positiveResponseId(data);
    if (id > 0) data['id'] = id;
    return data;
  }

  Future<List<JsonMap>> searchRealOshiGroups(String query) async {
    final res = await http.get(
      Uri.parse(
        '$baseUrl/oshi-groups/search-real?q=${Uri.encodeQueryComponent(query)}',
      ),
      headers: await _headers(),
    );
    if (res.statusCode != 200) return [];
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return [];
      final data = Map<String, dynamic>.from(decoded);
      final candidates = data['candidates'];
      if (candidates is! List) return [];
      return candidates
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<JsonMap> createRealOshiGroup({
    required String name,
    String? summary,
    String? iconUrl,
  }) async {
    final cleanName = name.trim();
    final cleanSummary = summary?.trim() ?? '';
    final cleanIconUrl = iconUrl?.trim();
    final res = await http.post(
      Uri.parse('$baseUrl/oshi-groups'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'name': cleanName,
        'summary': cleanSummary,
        if (cleanIconUrl != null && cleanIconUrl.isNotEmpty)
          'icon_url': cleanIconUrl,
      }),
    );
    JsonMap data = <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode == 200 || res.statusCode == 201) {
      return _withExtractedGroupId(data);
    }
    if (res.statusCode == 409) {
      final extracted = _withExtractedGroupId(data);
      var existingId = 0;
      for (final value in <Object?>[
        extracted['id'],
        extracted['group_id'],
        extracted['group'] is Map
            ? Map<String, dynamic>.from(extracted['group'] as Map)['id']
            : null,
        extracted['data'] is Map
            ? Map<String, dynamic>.from(extracted['data'] as Map)['id']
            : null,
      ]) {
        final parsed = value is num
            ? value.toInt()
            : int.tryParse(value?.toString().trim() ?? '');
        if (parsed != null && parsed > 0) {
          existingId = parsed;
          break;
        }
      }
      if (existingId > 0) return extracted;
    }
    final message = data['error']?.toString().trim();
    final bodyText = utf8.decode(res.bodyBytes).trim();
    final detail = message?.isNotEmpty == true
        ? message!
        : (bodyText.isNotEmpty ? bodyText : '不明なエラー');
    if (res.statusCode == 409) {
      throw Exception('グループは既に存在します（409 Conflict）: $detail');
    }
    throw Exception('グループの作成に失敗しました（HTTP ${res.statusCode}）: $detail');
  }

  Future<HeaderMap> _headers({bool auth = false}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth) {
      final token = await getToken();
      if (token != null) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<JsonMap> signup(String username, String email, String password) async {
    final res = await http.post(
      Uri.parse('$baseUrl/auth/signup'),
      headers: await _headers(),
      body: jsonEncode({
        'username': username,
        'email': email,
        'password': password,
      }),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 201) {
      await saveToken(data['token'] as String);
      return data;
    }
    throw Exception(data['error'] ?? 'Signup failed');
  }

  Future<JsonMap> login(String identifier, String password) async {
    final trimmedIdentifier = identifier.trim();
    final res = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: await _headers(),
      body: jsonEncode({
        'identifier': trimmedIdentifier,
        'email': trimmedIdentifier,
        'password': password,
      }),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 200) {
      await saveToken(data['token'] as String);
      return data;
    }
    throw Exception(data['error'] ?? 'Login failed');
  }

  Future<List<dynamic>> searchMusic(String query) async {
    final res = await http.get(
      Uri.parse('$baseUrl/music/search?q=${Uri.encodeQueryComponent(query)}'),
      headers: await _headers(),
    );
    if (res.statusCode != 200) return [];
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    return decoded is List ? decoded : <dynamic>[];
  }

  Future<JsonMap> getMyProfile() async {
    final res = await http.get(
      Uri.parse('$baseUrl/users/me/profile'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('プロフィールを取得できませんでした');
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map,
    );
  }

  Future<JsonMap> updateMyProfile(JsonMap payload) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/profile'),
      headers: await _headers(auth: true),
      body: jsonEncode(payload),
    );
    if (res.statusCode != 200) throw Exception('プロフィールの保存に失敗しました');
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map,
    );
  }

  Future<JsonMap> getPublicProfile(int userId) async {
    final res = await http.get(
      Uri.parse('$baseUrl/public/profiles/$userId'),
      headers: await _headers(),
    );
    if (res.statusCode != 200) throw Exception('公開プロフィールを取得できませんでした');
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map,
    );
  }

  Future<JsonMap> requestPasswordReset(String email) async {
    final trimmedEmail = email.trim();
    final res = await http.post(
      Uri.parse('$baseUrl/auth/forgot-password'),
      headers: await _headers(),
      body: jsonEncode({'email': trimmedEmail}),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 200) return data;
    throw Exception(data['error']?.toString() ?? '確認コードの送信に失敗しました');
  }

  Future<JsonMap> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/auth/reset-password'),
      headers: await _headers(),
      body: jsonEncode({
        'email': email,
        'code': code,
        'new_password': newPassword,
      }),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 200) return data;
    throw Exception(data['error'] ?? 'パスワード再設定に失敗しました');
  }

  Future<List<dynamic>> getGroups() async {
    final uri = Uri.parse(
      '$baseUrl/groups?_=${DateTime.now().millisecondsSinceEpoch}',
    );
    final res = await _getWithRetry(
      uri,
      headers: await _headers(),
      label: 'groups',
    );
    if (res.statusCode == 200) {
      return _decodeJsonList(res, '推しグループ');
    }
    throw Exception('推しグループを読み込めませんでした（HTTP ${res.statusCode}）');
  }

  Future<JsonMap> getMe() async {
    final uri = Uri.parse('$baseUrl/users/me');
    try {
      final res = await _getWithRetry(
        uri,
        headers: await _headers(auth: true),
        label: 'user',
      );
      if (res.statusCode == 200) {
        final data = _decodeJsonMap(res, 'ユーザー情報');
        if (!isValidUserData(data)) {
          await clearAuthSessionCache();
          throw Exception('ユーザー情報を読み込めませんでした');
        }
        return data;
      }
      if (res.statusCode == 401 ||
          res.statusCode == 403 ||
          res.statusCode == 404 ||
          res.statusCode >= 500) {
        await clearAuthSessionCache();
      }
      throw Exception('ユーザー情報を読み込めませんでした（HTTP ${res.statusCode}）');
    } on TimeoutException {
      throw Exception('ユーザー情報を読み込めませんでした（通信がタイムアウトしました）');
    } catch (error) {
      if (error.toString().contains('ユーザー情報を読み込めませんでした')) {
        rethrow;
      }
      throw Exception('ユーザー情報を読み込めませんでした（ネットワークまたは応答形式エラー）');
    }
  }

  Future<List<dynamic>> getGroupMembers(int groupId) async {
    final res = await http.get(
      Uri.parse('$baseUrl/groups/$groupId/members'),
      headers: await _headers(),
    );
    if (res.statusCode == 200) {
      return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    }
    throw Exception('Failed to load members');
  }

  Future<List<dynamic>> getUserOshis() async {
    final uri = Uri.parse('$baseUrl/users/me/oshis');
    try {
      final res = await _getWithRetry(
        uri,
        headers: await _headers(auth: true),
        label: 'oshi_groups',
      );
      if (res.statusCode == 200) {
        return _decodeJsonList(res, '推しグループ');
      }
      if (res.statusCode == 409) {
        throw Exception('推しグループは既に登録されています（409 Conflict）');
      }
      throw Exception('推しグループの一覧を取得できませんでした（HTTP ${res.statusCode}）');
    } on TimeoutException {
      throw Exception('推しグループの一覧を取得できませんでした（通信がタイムアウトしました）');
    } catch (error) {
      if (error.toString().contains('推しグループ')) rethrow;
      throw Exception('推しグループの一覧を取得できませんでした（ネットワークまたは応答形式エラー）');
    }
  }

  Future<void> addUserOshi(
    int groupId, {
    int? memberId,
    required String startedAt,
    bool isPrimary = true,
  }) async {
    final payload = <String, dynamic>{
      'group_id': groupId,
      'started_at': startedAt,
      'is_primary': isPrimary,
    };
    if (memberId != null && memberId > 0) {
      payload['member_id'] = memberId;
    }
    final res = await http.post(
      Uri.parse('$baseUrl/users/me/oshis'),
      headers: await _headers(auth: true),
      body: jsonEncode(payload),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      JsonMap data = <String, dynamic>{};
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {}
      final message = data['error']?.toString().trim();
      final bodyText = utf8.decode(res.bodyBytes).trim();
      final detail = message?.isNotEmpty == true
          ? message!
          : (bodyText.isNotEmpty ? bodyText : '不明なエラー');
      if (res.statusCode == 409 ||
          message?.toLowerCase().contains('already') == true ||
          message?.contains('登録済') == true ||
          message?.contains('既に') == true) {
        throw Exception('この推しグループは既に登録されています（409 Conflict）: $detail');
      }
      throw Exception('推しグループの登録に失敗しました（HTTP ${res.statusCode}）: $detail');
    }
  }

  Future<void> updateUserOshi(
    int oshiId, {
    int? memberId,
    required String startedAt,
    bool isPrimary = true,
  }) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/oshis/$oshiId'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'member_id': memberId,
        'started_at': startedAt,
        'is_primary': isPrimary,
      }),
    );
    if (res.statusCode != 200) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to update oshi');
    }
  }

  Future<void> deleteUserOshi(int oshiId) async {
    final res = await http.delete(
      Uri.parse('$baseUrl/users/me/oshis/$oshiId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to delete oshi');
    }
  }

  Future<List<dynamic>> getPins(int groupId) async {
    final uri = Uri.parse('$baseUrl/pins?group_id=$groupId');
    final res = await _getWithRetry(
      uri,
      headers: await _headers(auth: true),
      label: 'pins',
    );
    if (res.statusCode == 200) {
      return _decodeJsonList(res, 'ピン');
    }
    throw Exception('ピンを読み込めませんでした（HTTP ${res.statusCode}）');
  }

  Future<void> deletePin(int pinId) async {
    final res = await http.delete(
      Uri.parse('$baseUrl/pins/$pinId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to delete pin');
    }
  }

  Future<void> updatePin({
    required int pinId,
    required String title,
    String? placeName,
    required String memo,
    required String status,
    String visibility = 'PUBLIC',
  }) async {
    final res = await http.put(
      Uri.parse('$baseUrl/pins/$pinId'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'title': title,
        if (placeName != null) 'place_name': placeName,
        'memo': memo,
        'status': status,
        'visibility': visibility,
      }),
    );
    if (res.statusCode != 200) throw Exception('Failed to update pin');
  }

  Future<List<JsonMap>> searchPlaces(String query) async {
    return trackRequest(() async {
      try {
        final res = await http.get(
          Uri.parse(
            'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=6&accept-language=ja&namedetails=1',
          ),
          headers: {'User-Agent': 'OshiMapApp/1.0'},
        );
        if (res.statusCode != 200) return [];
        final items = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
        return items.map((item) {
          final namedetails = item['namedetails'] is Map
              ? Map<String, dynamic>.from(item['namedetails'] as Map)
              : <String, dynamic>{};
          final nameValue =
              namedetails['name:ja']?.toString() ?? item['name']?.toString();
          final displayName = item['display_name']?.toString() ?? '';
          return <String, dynamic>{
            'name': (nameValue?.isNotEmpty == true
                ? nameValue
                : displayName.split(',').first),
            'subtitle': displayName,
            'lat': double.parse(item['lat'].toString()),
            'lng': double.parse(item['lon'].toString()),
          };
        }).toList();
      } catch (_) {
        return <JsonMap>[];
      }
    });
  }

  Future<JsonMap> fetchPlaceRichInfo(
    double lat,
    double lng, {
    String? hintName,
  }) async {
    final cacheKey = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
    final cached = _placeRichInfoCache[cacheKey];
    if (cached != null) return Map<String, dynamic>.from(cached);

    final photos = <String>[];
    final categories = <String>{};
    JsonMap details = <String, dynamic>{};
    final query =
        '[out:json];is_in($lat,$lng);area._["name"];out tags;'
        'nwr["name"](around:250,$lat,$lng);out center tags 20;';
    final reverseFuture = http
        .get(
          Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&namedetails=1&accept-language=ja',
          ),
          headers: {'User-Agent': 'OshiMapApp/1.0'},
        )
        .timeout(const Duration(milliseconds: 3500));
    final overpassFuture = http
        .post(
          Uri.parse('https://overpass-api.de/api/interpreter'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'data': query},
        )
        .timeout(const Duration(milliseconds: 3500));
    final commonsFuture = http
        .get(
          Uri.parse(
            'https://commons.wikimedia.org/w/api.php?action=query&generator=geosearch&ggscoord=$lat|$lng&ggsradius=300&ggsnamespace=6&ggslimit=6&prop=imageinfo&iiprop=url&iiurlwidth=640&format=json&origin=*',
          ),
        )
        .timeout(const Duration(milliseconds: 3500));

    final responses = await Future.wait([
      reverseFuture,
      overpassFuture,
      commonsFuture,
    ]).timeout(const Duration(milliseconds: 3500));
    try {
      final res = responses[1];
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
        final elements = (data['elements'] as List<dynamic>? ?? const []);
        if (elements.isNotEmpty) {
          JsonMap? selectedTags;
          for (final element in elements) {
            final tags = Map<String, dynamic>.from(
              (element['tags'] as Map?) ?? const {},
            );
            final name =
                tags['name:ja']?.toString() ??
                tags['name_ja']?.toString() ??
                tags['name']?.toString() ??
                tags['name:en']?.toString();
            if (name != null && !isGenericPlaceName(name)) {
              selectedTags = tags;
              break;
            }
          }
          selectedTags ??= Map<String, dynamic>.from(
            ((elements.first['tags'] as Map?) ?? const {}),
          );
          final tags = selectedTags;
          details = tags;
          for (final key in [
            'amenity',
            'shop',
            'school',
            'building',
            'tourism',
            'station',
            'railway',
          ]) {
            final value = tags[key]?.toString();
            if (value != null && value.isNotEmpty) categories.add(value);
          }
          final name =
              tags['name:ja']?.toString() ??
              tags['name_ja']?.toString() ??
              tags['name']?.toString() ??
              tags['name:en']?.toString();
          if (name != null && !isGenericPlaceName(name)) hintName = name;
          if (tags['addr:full'] != null) details['address'] = tags['addr:full'];
        }
      }
    } catch (_) {}

    try {
      final res = responses[2];
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
        final pages =
            (data['query']?['pages'] as Map<String, dynamic>? ?? const {});
        for (final page in pages.values) {
          final map = page as Map<String, dynamic>;
          final url =
              map['imageinfo']?[0]?['thumburl']?.toString() ??
              map['imageinfo']?[0]?['url']?.toString();
          if (url != null && url.isNotEmpty) photos.add(url);
        }
      }
    } catch (_) {}

    final wikiName = details['name']?.toString() ?? hintName;
    final wikiTitle = details['wikipedia']?.toString().split(':').last;
    if ((wikiName != null && wikiName.isNotEmpty) ||
        (wikiTitle != null && wikiTitle.isNotEmpty)) {
      try {
        final title = wikiTitle ?? wikiName!;
        final url =
            'https://ja.wikipedia.org/w/api.php?action=query&format=json&prop=pageimages&piprop=thumbnail&pithumbsize=640&titles=${Uri.encodeComponent(title)}&origin=*';
        final res = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
          final pages =
              data['query']?['pages'] as Map<String, dynamic>? ?? const {};
          for (final page in pages.values) {
            final source =
                (page as Map<String, dynamic>)['thumbnail']?['source']
                    ?.toString();
            if (source != null && source.isNotEmpty && !photos.contains(source))
              photos.add(source);
          }
        }
      } catch (_) {}
    }
    final result = <String, dynamic>{
      'photos': photos,
      'categories': categories.toList(),
      'details': details,
      'address':
          details['addr:full']?.toString() ??
          [
            details['addr:province'],
            details['addr:city'],
            details['addr:street'],
            details['addr:housenumber'],
          ].where((e) => e != null && e.toString().isNotEmpty).join(' ').trim(),
      'opening_hours': details['opening_hours']?.toString() ?? '',
      'phone': details['phone']?.toString() ?? '',
      'website': details['website']?.toString() ?? '',
    };
    _placeRichInfoCache[cacheKey] = Map<String, dynamic>.from(result);
    return result;
  }

  Future<List<dynamic>> getOfficialSpots({int? groupId}) async {
    try {
      final query = groupId == null ? '' : '?group_id=$groupId';
      final res = await http.get(
        Uri.parse('$baseUrl/official-spots$query'),
        headers: await _headers(auth: true),
      );
      if (res.statusCode == 200) {
        return (jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>?) ?? [];
      }
    } catch (_) {}
    return <dynamic>[];
  }

  Future<String?> reverseGeocode(double lat, double lng) async {
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
    if (_reverseGeocodeCache.containsKey(key)) {
      return _reverseGeocodeCache[key];
    }

    return trackRequest(() async {
      try {
        final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&namedetails=1&accept-language=ja',
        );
        final res = await http
            .get(uri, headers: {'User-Agent': 'OshiMapApp/1.0'})
            .timeout(const Duration(milliseconds: 2500));
        if (res.statusCode != 200) return null;
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
        final namedetails = data['namedetails'] is Map
            ? Map<String, dynamic>.from(data['namedetails'] as Map)
            : <String, dynamic>{};
        final address = data['address'] is Map
            ? Map<String, dynamic>.from(data['address'] as Map)
            : <String, dynamic>{};
        var displayName =
            namedetails['name:ja']?.toString() ??
            namedetails['name']?.toString() ??
            namedetails['name:en']?.toString();
        if (displayName == null || isGenericPlaceName(displayName)) {
          displayName =
              address['lake']?.toString() ??
              address['school']?.toString() ??
              address['park']?.toString() ??
              address['tourism']?.toString() ??
              address['amenity']?.toString() ??
              address['building']?.toString();
        }
        if (displayName == null || isGenericPlaceName(displayName)) {
          displayName = data['display_name']?.toString();
        }
        final result = displayName == null || displayName.isEmpty
            ? null
            : displayName;
        _reverseGeocodeCache[key] = result;
        return result;
      } catch (_) {
        _reverseGeocodeCache[key] = null;
        return null;
      }
    });
  }

  Future<JsonMap?> reverseGeocodeMap(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&namedetails=1&accept-language=ja',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'OshiMapApp/1.0'})
          .timeout(const Duration(milliseconds: 2500));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
      final namedetails = data['namedetails'] is Map
          ? Map<String, dynamic>.from(data['namedetails'] as Map)
          : <String, dynamic>{};
      final display =
          namedetails['name:ja']?.toString() ??
          data['display_name']?.toString() ??
          '';
      final address = data['address'] is Map
          ? data['address'] as Map<String, dynamic>
          : <String, dynamic>{};
      final area =
          (address['city'] ??
                  address['town'] ??
                  address['village'] ??
                  address['suburb'] ??
                  address['county'] ??
                  '')
              .toString();
      return {
        'name': display.isEmpty ? '選択した場所' : display.split(',').first,
        'area': area,
        'address': display,
        'lat': lat,
        'lng': lng,
      };
    } catch (_) {
      return null;
    }
  }

  Future<List<JsonMap>> searchNearbyPlaces(double lat, double lng) async {
    return trackRequest(() async {
      try {
        final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/search'
          '?format=json&limit=12&accept-language=ja&namedetails=1'
          '&viewbox=${lng - 0.01},${lat + 0.01},${lng + 0.01},${lat - 0.01}&bounded=1',
        );
        final res = await http
            .get(uri, headers: {'User-Agent': 'OshiMapApp/1.0'})
            .timeout(const Duration(milliseconds: 3500));
        if (res.statusCode != 200) return [];
        final items = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
        return items.map((item) {
          final namedetails = item['namedetails'] is Map
              ? Map<String, dynamic>.from(item['namedetails'] as Map)
              : <String, dynamic>{};
          final name = namedetails['name:ja']?.toString().isNotEmpty == true
              ? namedetails['name:ja'].toString()
              : item['name']?.toString().isNotEmpty == true
              ? item['name'].toString()
              : item['display_name']?.toString().split(',').first ?? '場所';
          return <String, dynamic>{
            'name': name,
            'address': item['display_name']?.toString() ?? '',
            'type': item['type']?.toString() ?? '',
          };
        }).toList();
      } catch (_) {
        return <JsonMap>[];
      }
    });
  }

  Future<JsonMap> createOfficialSpot({
    required int groupId,
    required String spotType,
    required String title,
    String? description,
    required double latitude,
    required double longitude,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/official-spots'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'spot_type': spotType,
        'title': title,
        'description': description ?? '',
        'latitude': latitude,
        'longitude': longitude,
      }),
    );
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
    if (res.statusCode == 201) return data;
    throw Exception(data['error'] ?? 'Failed to create official spot');
  }

  Future<JsonMap> redeemOshiSlot() async {
    final res = await http.post(
      Uri.parse('$baseUrl/users/me/redeem-slot'),
      headers: await _headers(auth: true),
    );
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
    if (res.statusCode == 200) return data;
    throw Exception(data['error'] ?? 'Failed to redeem oshi slot');
  }

  Future<String> uploadImage(Uint8List bytes, String filename) async {
    final token = await getToken();
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/upload'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: filename),
    );
    final streamed = await request.send();
    final body = utf8.decode(await streamed.stream.toBytes());
    final data = jsonDecode(body) as JsonMap;
    if (streamed.statusCode == 200) {
      return data['url'] as String;
    }
    throw Exception(data['error'] ?? 'Failed to upload image');
  }

  Future<JsonMap> createPin({
    required int groupId,
    String placeName = '',
    double? lat,
    double? lng,
    required String status,
    String? memo,
    String visibility = 'PUBLIC',
    List<String> photoUrls = const [],
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/pins'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'place_name': placeName,
        'latitude': lat,
        'longitude': lng,
        'status': status,
        'memo': memo,
        'is_public': visibility == 'PUBLIC',
        'visibility': visibility,
        'photo_urls': photoUrls,
      }),
    );
    if (res.statusCode != 201) {
      JsonMap data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
      } catch (_) {
        throw Exception('Failed to create pin (HTTP ${res.statusCode})');
      }
      if (data.containsKey('error')) {
        throw Exception(data['error']);
      }
      throw Exception('Failed to create pin (HTTP ${res.statusCode})');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
  }

  Future<void> toggleLike(int pinId) async {
    await http.post(
      Uri.parse('$baseUrl/pins/$pinId/like'),
      headers: await _headers(auth: true),
    );
  }

  Future<JsonMap> toggleReaction(int pinId, String reactionType) async {
    final res = await http.post(
      Uri.parse('$baseUrl/pins/$pinId/reaction'),
      headers: await _headers(auth: true),
      body: jsonEncode({'reaction_type': reactionType}),
    );
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode == 200 && data is Map) {
      return Map<String, dynamic>.from(data);
    }
    final message = data is Map ? data['error']?.toString() : null;
    throw Exception(message?.isNotEmpty == true ? message : 'リアクションの更新に失敗しました');
  }

  Future<List<dynamic>> getGroupRankings() async {
    final res = await http.get(
      Uri.parse('$baseUrl/rankings/groups'),
      headers: await _headers(),
    );
    if (res.statusCode == 200) {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>?) ?? [];
    }
    throw Exception('Failed to load rankings');
  }

  Future<JsonMap> getAppConfig() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/config'),
        headers: await _headers(),
      );
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
      }
    } catch (_) {}
    return {
      'show_group_ranking_chart': true,
      'show_group_ranking_count': false,
    };
  }

  Future<void> updateUsername(String username) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/username'),
      headers: await _headers(auth: true),
      body: jsonEncode({'username': username}),
    );
    if (res.statusCode != 200) throw Exception('Failed to update username');
  }

  Future<JsonMap> updateProfile({
    required String username,
    required String email,
  }) async {
    final res = await http.put(
      Uri.parse('$baseUrl/auth/profile'),
      headers: await _headers(auth: true),
      body: jsonEncode({'username': username, 'email': email}),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode != 200) {
      throw Exception(data['error'] ?? 'プロフィールの更新に失敗しました');
    }
    return data;
  }

  Future<void> deleteAccount() async {
    final res = await http.delete(
      Uri.parse('$baseUrl/auth/account'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to delete account');
    }
  }

  Future<void> updatePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/password'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'current_password': currentPassword,
        'new_password': newPassword,
      }),
    );
    if (res.statusCode != 200) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to update password');
    }
  }

  Future<void> updateWallpaper(String? wallpaperUrl) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/wallpaper'),
      headers: await _headers(auth: true),
      body: jsonEncode({'wallpaper_url': wallpaperUrl}),
    );
    if (res.statusCode != 200) throw Exception('Failed to update wallpaper');
  }

  Future<void> updateHomeLocation(double? lat, double? lng) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/home'),
      headers: await _headers(auth: true),
      body: jsonEncode({'home_latitude': lat, 'home_longitude': lng}),
    );
    if (res.statusCode != 200)
      throw Exception('Failed to update home location');
  }

  Future<String?> getCachedHomeAddress() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('home_address');
  }

  Future<void> saveCachedHomeAddress(String? address) async {
    final prefs = await SharedPreferences.getInstance();
    if (address == null || address.isEmpty) {
      await prefs.remove('home_address');
    } else {
      await prefs.setString('home_address', address);
    }
  }

  Future<List<dynamic>> getTodos({int? groupId}) async {
    final query = groupId == null ? '' : '?group_id=$groupId';
    final uri = Uri.parse('$baseUrl/todos$query');
    final res = await _getWithRetry(
      uri,
      headers: await _headers(auth: true),
      label: 'todos',
    );
    if (res.statusCode == 200) return _decodeJsonList(res, 'やること');
    throw Exception('やることを読み込めませんでした（HTTP ${res.statusCode}）');
  }

  Future<void> createTodo({
    required int groupId,
    required String title,
    String? dueDate,
    String? dueTime,
    String? memo,
    String priority = 'MEDIUM',
    bool isFavorite = false,
    bool isCompleted = false,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/todos'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'title': title,
        'due_date': dueDate,
        'due_time': dueTime,
        'memo': memo,
        'priority': priority,
        'is_favorite': isFavorite,
        'is_completed': isCompleted,
      }),
    );
    if (res.statusCode != 201) throw Exception('Failed to create todo');
  }

  Future<void> toggleTodo(int todoId) async {
    final res = await http.patch(
      Uri.parse('$baseUrl/todos/$todoId/toggle'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('Failed to update todo');
  }

  Future<void> updateTodo({
    required int todoId,
    required int groupId,
    required String title,
    String? dueDate,
    String? dueTime,
    String? memo,
    String priority = 'MEDIUM',
    bool isFavorite = false,
    bool isCompleted = false,
  }) async {
    final res = await http.put(
      Uri.parse('$baseUrl/todos/$todoId'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'title': title,
        'due_date': dueDate,
        'due_time': dueTime,
        'memo': memo,
        'priority': priority,
        'is_favorite': isFavorite,
        'is_completed': isCompleted,
      }),
    );
    if (res.statusCode != 200) throw Exception('Failed to update todo');
  }

  Future<void> deleteTodo(int todoId) async {
    final res = await http.delete(
      Uri.parse('$baseUrl/todos/$todoId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('Failed to delete todo');
  }

  Future<List<dynamic>> getExpenses() async {
    final res = await http.get(
      Uri.parse('$baseUrl/expenses'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200)
      return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    throw Exception('Failed to load expenses');
  }

  Future<void> createExpense({
    required int groupId,
    required String category,
    required String title,
    required int amount,
    required String spentDate,
    String? memo,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/expenses'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'category': category,
        'title': title,
        'amount': amount,
        'spent_date': spentDate,
        'memo': memo,
      }),
    );
    if (res.statusCode != 201) throw Exception('Failed to create expense');
  }

  Future<void> deleteExpense(int expenseId) async {
    final res = await http.delete(
      Uri.parse('$baseUrl/expenses/$expenseId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('Failed to delete expense');
  }

  Future<List<JsonMap>> getLiveCounters() async {
    final uri = Uri.parse('$baseUrl/live-counters');
    final res = await _getWithRetry(
      uri,
      headers: await _headers(auth: true),
      label: 'live_counters',
    );
    if (res.statusCode != 200)
      throw Exception('ライブカウンターの取得に失敗しました（HTTP ${res.statusCode}）');
    return _decodeJsonList(
      res,
      'ライブカウンター',
    ).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> createLiveCounter(JsonMap payload) async {
    final res = await http.post(
      Uri.parse('$baseUrl/live-counters'),
      headers: await _headers(auth: true),
      body: jsonEncode(payload),
    );
    if (res.statusCode != 201) throw Exception('ライブカウンターの作成に失敗しました');
  }

  Future<void> updateLiveCounter(int id, JsonMap payload) async {
    final res = await http.put(
      Uri.parse('$baseUrl/live-counters/$id'),
      headers: await _headers(auth: true),
      body: jsonEncode(payload),
    );
    if (res.statusCode != 200) throw Exception('ライブカウンターの更新に失敗しました');
  }

  Future<void> dismissLiveCounter(int id) async {
    final res = await http.put(
      Uri.parse('$baseUrl/live-counters/$id/dismiss'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('ライブカウンターを閉じられませんでした');
  }

  Future<void> deleteLiveCounter(int id) async {
    final res = await http.delete(
      Uri.parse('$baseUrl/live-counters/$id'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode != 200) throw Exception('ライブカウンターの削除に失敗しました');
  }

  Future<void> updateAppThemeColor(String appThemeColor) async {
    final res = await http.put(
      Uri.parse('$baseUrl/auth/theme-color'),
      headers: await _headers(auth: true),
      body: jsonEncode({'app_theme_color': appThemeColor}),
    );
    if (res.statusCode != 200) throw Exception('テーマカラーの更新に失敗しました');
  }

  Future<JsonMap> fetchOshipedia(int groupId) async {
    final res = await http.get(
      Uri.parse('$baseUrl/oshipedia/$groupId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200)
      return jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
    throw Exception('Oshipediaの取得に失敗しました');
  }

  Future<JsonMap> fetchOshipediaTabSettings() async {
    final res = await http.get(
      Uri.parse('$baseUrl/users/me/oshipedia-tab-settings'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200) {
      return _decodeJsonMap(res, 'Oshipediaタブ設定');
    }
    if (res.statusCode == 404) return <String, dynamic>{};
    throw Exception('Oshipediaタブ設定の取得に失敗しました（HTTP ${res.statusCode}）');
  }

  Future<void> updateOshipediaTabSettings(JsonMap settings) async {
    final res = await http.put(
      Uri.parse('$baseUrl/users/me/oshipedia-tab-settings'),
      headers: await _headers(auth: true),
      body: jsonEncode(settings),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw Exception('Oshipediaタブ設定の保存に失敗しました（HTTP ${res.statusCode}）');
    }
  }

  Future<void> updateOshipediaProfile(
    int groupId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.put(
        Uri.parse('$baseUrl/oshipedia/$groupId/profile'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> createOshipediaMember(
    int groupId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.post(
        Uri.parse('$baseUrl/oshipedia/$groupId/members'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> updateOshipediaMember(
    int groupId,
    int memberId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.put(
        Uri.parse('$baseUrl/oshipedia/$groupId/members/$memberId'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> deleteOshipediaMember(int groupId, int memberId) async {
    await _oshipediaWrite(
      http.delete(
        Uri.parse('$baseUrl/oshipedia/$groupId/members/$memberId'),
        headers: await _headers(auth: true),
      ),
    );
  }

  Future<void> createOshipediaLive(
    int groupId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.post(
        Uri.parse('$baseUrl/oshipedia/$groupId/lives'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> updateOshipediaLive(
    int groupId,
    int liveId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.put(
        Uri.parse('$baseUrl/oshipedia/$groupId/lives/$liveId'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> deleteOshipediaLive(int groupId, int liveId) async {
    await _oshipediaWrite(
      http.delete(
        Uri.parse('$baseUrl/oshipedia/$groupId/lives/$liveId'),
        headers: await _headers(auth: true),
      ),
    );
  }

  Future<void> createOshipediaSpot(
    int groupId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.post(
        Uri.parse('$baseUrl/oshipedia/$groupId/spots'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> updateOshipediaSpot(
    int groupId,
    int spotId,
    Map<String, dynamic> payload,
  ) async {
    await _oshipediaWrite(
      http.put(
        Uri.parse('$baseUrl/oshipedia/$groupId/spots/$spotId'),
        headers: await _headers(auth: true),
        body: jsonEncode(payload),
      ),
    );
  }

  Future<void> deleteOshipediaSpot(int groupId, int spotId) async {
    await _oshipediaWrite(
      http.delete(
        Uri.parse('$baseUrl/oshipedia/$groupId/spots/$spotId'),
        headers: await _headers(auth: true),
      ),
    );
  }

  Future<void> _oshipediaWrite(Future<http.Response> request) async {
    final res = await request;
    if (res.statusCode != 200 && res.statusCode != 201) {
      JsonMap data = {};
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
      } catch (_) {}
      throw Exception(data['error'] ?? 'Oshipediaの更新に失敗しました');
    }
  }
}
