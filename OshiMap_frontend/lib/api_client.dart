import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef HeaderMap = Map<String,String>;
typedef JsonMap = Map<String,dynamic>;

class ApiClient {
  static const String baseUrl = 'http://localhost:8080/api/v1';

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

  Future<HeaderMap> _headers({bool auth = false}) async {
    final headers = <String,String>{'Content-Type': 'application/json'};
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
      body: jsonEncode({'username': username, 'email': email, 'password': password}),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 201) {
      await saveToken(data['token'] as String);
      return data;
    }
    throw Exception(data['error'] ?? 'Signup failed');
  }

  Future<JsonMap> login(String email, String password) async {
    final res = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: await _headers(),
      body: jsonEncode({'email': email, 'password': password}),
    );
    final data = jsonDecode(res.body) as JsonMap;
    if (res.statusCode == 200) {
      await saveToken(data['token'] as String);
      return data;
    }
    throw Exception(data['error'] ?? 'Login failed');
  }

  Future<List<dynamic>> getGroups() async {
    final res = await http.get(Uri.parse('$baseUrl/groups'), headers: await _headers());
    if (res.statusCode == 200) {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>?) ?? [];
    }
    throw Exception('Failed to load groups');
  }

  Future<JsonMap> getMe() async {
    final res = await http.get(
      Uri.parse('$baseUrl/users/me'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200) {
      return jsonDecode(utf8.decode(res.bodyBytes)) as JsonMap;
    }
    throw Exception('Failed to load user');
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
    final res = await http.get(
      Uri.parse('$baseUrl/users/me/oshis'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200) {
      return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    }
    throw Exception('Failed to load oshis');
  }

  Future<void> addUserOshi(int groupId, {int? memberId, required String startedAt, bool isPrimary = true}) async {
    final res = await http.post(
      Uri.parse('$baseUrl/users/me/oshis'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'member_id': memberId,
        'started_at': startedAt,
        'is_primary': isPrimary,
      }),
    );
    if (res.statusCode != 201) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to register oshi');
    }
  }

  Future<void> updateUserOshi(int oshiId, {int? memberId, required String startedAt, bool isPrimary = true}) async {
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
    final res = await http.get(
      Uri.parse('$baseUrl/pins?group_id=$groupId'),
      headers: await _headers(auth: true),
    );
    if (res.statusCode == 200) {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>?) ?? [];
    }
    throw Exception('Failed to load pins');
  }

  Future<void> createPin({
    required int groupId,
    required String placeName,
    required double lat,
    required double lng,
    required String status,
    String? memo,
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
        'is_public': true,
        'photo_urls': [],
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
  }

  Future<void> toggleLike(int pinId) async {
    await http.post(
      Uri.parse('$baseUrl/pins/$pinId/like'),
      headers: await _headers(auth: true),
    );
  }

  Future<List<dynamic>> getGroupRankings() async {
    final res = await http.get(Uri.parse('$baseUrl/rankings/groups'), headers: await _headers());
    if (res.statusCode == 200) {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>?) ?? [];
    }
    throw Exception('Failed to load rankings');
  }
}