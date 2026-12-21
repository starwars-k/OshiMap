// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:js_interop';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import 'api_client.dart';

class OshipediaTransferScreen extends StatefulWidget {
  final ApiClient api;
  final List<dynamic> userOshis;

  const OshipediaTransferScreen({
    super.key,
    required this.api,
    required this.userOshis,
  });

  @override
  State<OshipediaTransferScreen> createState() =>
      _OshipediaTransferScreenState();
}

class _OshipediaTransferScreenState extends State<OshipediaTransferScreen> {
  String? _userId;

  List<int> get _selectedGroupIds => widget.userOshis
      .whereType<Map>()
      .map((entry) => (entry['group_id'] as num?)?.toInt())
      .whereType<int>()
      .where((id) => id > 0)
      .toSet()
      .toList()
    ..sort();

  Future<void> _loadUserId() async {
    if (_userId != null) return;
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
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))),
      );
      if (payload is Map) {
        _userId =
            (payload['user_id'] ??
                    payload['sub'] ??
                    payload['id'] ??
                    'anonymous')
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

  Future<void> _exportBundle() async {
    final ids = _selectedGroupIds;
    if (ids.isEmpty) return;
    await _loadUserId();
    try {
      final groups = <Map<String, dynamic>>[];
      for (final id in ids) {
        groups.add({
          'group_id': id,
          'data': await _readPersonal(id) ?? await widget.api.fetchOshipedia(id),
        });
      }
      final json = jsonEncode({
        'schema_version': 2,
        'exported_at': DateTime.now().toUtc().toIso8601String(),
        'selected_group_ids': ids,
        'groups': groups,
      });
      final blob = web.Blob(
        [json.toJS].toJS,
        web.BlobPropertyBag(type: 'application/json;charset=utf-8'),
      );
      final url = web.URL.createObjectURL(blob);
      web.HTMLAnchorElement()
        ..href = url
        ..download = 'oshipedia_personal_bundle.json'
        ..click();
      web.URL.revokeObjectURL(url);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('エクスポートに失敗しました: $error')),
        );
      }
    }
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
      _showError('インポートできるJSONは2MB以下です');
      return;
    }
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const FormatException('root must be an object');
      }
      final version = (decoded['schema_version'] as num?)?.toInt();
      final restored = <int, Map<String, dynamic>>{};
      if (version == 2) {
        final bundleIds = (decoded['selected_group_ids'] as List? ?? const [])
            .map((value) => (value as num?)?.toInt())
            .whereType<int>()
            .toSet();
        for (final raw in decoded['groups'] as List? ?? const []) {
          if (raw is! Map) continue;
          final id = (raw['group_id'] as num?)?.toInt();
          final data = raw['data'];
          if (id != null &&
              bundleIds.contains(id) &&
              _selectedGroupIds.contains(id) &&
              data is Map) {
            restored[id] = Map<String, dynamic>.from(data);
          }
        }
      } else if (version == 1) {
        final id = (decoded['group_id'] as num?)?.toInt();
        final data = decoded['data'] ?? decoded;
        if (id != null && _selectedGroupIds.contains(id) && data is Map) {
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
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${restored.length}件をインポートしました')));
      }
    } on FormatException catch (error) {
      _showError('インポートできないJSONです: ${error.message}');
    } on TypeError {
      _showError('インポートできないJSON形式です');
    }
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Oshipedia引き継ぎ')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('選択中の推しに保存したOshipediaの個人データを引き継げます。'),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _selectedGroupIds.isEmpty ? null : _exportBundle,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Oshipediaをエクスポート'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _selectedGroupIds.isEmpty ? null : _importBundle,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text('Oshipediaをインポート'),
          ),
        ],
      ),
    ),
  );
}

class OshipediaTransferButton extends StatelessWidget {
  final ApiClient api;
  final List<dynamic> userOshis;

  const OshipediaTransferButton({
    super.key,
    required this.api,
    required this.userOshis,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      key: const ValueKey('oshipedia_transfer_button'),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) =>
              OshipediaTransferScreen(api: api, userOshis: userOshis),
        ),
      ),
      icon: const Icon(Icons.import_export),
      label: const Text('Oshipedia引き継ぎ'),
    ),
  );
}
