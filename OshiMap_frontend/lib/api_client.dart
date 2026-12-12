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

  Future<void> addUserOshi(int groupId, String startedAt) async {
    final res = await http.post(
      Uri.parse('$baseUrl/users/me/oshis'),
      headers: await _headers(auth: true),
      body: jsonEncode({
        'group_id': groupId,
        'started_at': startedAt,
        'is_primary': true,
      }),
    );
    if (res.statusCode != 201 && res.statusCode != 409) {
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to register oshi');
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
      final data = jsonDecode(res.body) as JsonMap;
      throw Exception(data['error'] ?? 'Failed to create pin');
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