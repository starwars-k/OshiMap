import 'package:flutter/material.dart';

import 'api_client.dart';

class OshipediaScreen extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  const OshipediaScreen({
    super.key,
    required this.api,
    required this.themeColor,
  });

  @override
  State<OshipediaScreen> createState() => _OshipediaScreenState();
}

class _OshipediaScreenState extends State<OshipediaScreen> {
  final _searchController = TextEditingController();
  String _category = '';
  int? _groupId;
  List<dynamic> _groups = [];
  List<dynamic> _pages = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final oshis = await widget.api.getUserOshis();
      final configured = <dynamic>[];
      final seen = <int>{};
      for (final raw in oshis) {
        final oshi = raw as Map<String, dynamic>;
        final groupId = (oshi['group_id'] as num?)?.toInt();
        final name = oshi['group_name']?.toString();
        if (groupId != null &&
            name != null &&
            name.isNotEmpty &&
            seen.add(groupId)) {
          configured.add({'id': groupId, 'name': name});
        }
      }
      if (configured.isEmpty) {
        if (!mounted) return;
        setState(() {
          _groups = [];
          _pages = [];
          _groupId = null;
          _loading = false;
        });
        return;
      }
      final allowedIds = configured
          .map((g) => (g['id'] as num).toInt())
          .toSet();
      if (_groupId == null || !allowedIds.contains(_groupId)) {
        _groupId = (configured.first['id'] as num).toInt();
      }
      final pages = await widget.api.fetchWikiPages(
        category: _category.isEmpty ? null : _category,
        groupId: _groupId,
        query: _searchController.text,
      );
      final restrictedPages = pages.where((raw) {
        final page = raw as Map<String, dynamic>;
        final pageGroupId = (page['group_id'] as num?)?.toInt();
        return pageGroupId != null &&
            allowedIds.contains(pageGroupId) &&
            pageGroupId == _groupId;
      }).toList();
      if (!mounted) return;
      setState(() {
        _groups = configured;
        _pages = restrictedPages;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'SPOT_VENUE':
        return '聖地・ライブ会場';
      case 'GROUP_MEMBER':
        return 'グループ・メンバー';
      case 'GLOSSARY_CALL':
        return '用語・コール・ペンラ';
      default:
        return category;
    }
  }

  Color _categoryColor(String category) {
    switch (category) {
      case 'SPOT_VENUE':
        return Colors.deepPurple;
      case 'GROUP_MEMBER':
        return Colors.pink;
      default:
        return Colors.teal;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && _groups.isEmpty) {
      return const Scaffold(
        backgroundColor: Color(0xFFFFF8FB),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              '推しグループが設定されていません。\n設定タブで推しグループを登録してください。',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8FB),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '推しWikiを検索',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _load(),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  children: [
                    ..._groups.map((group) {
                      final id = (group['id'] as num).toInt();
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(group['name'].toString()),
                          selected: _groupId == id,
                          onSelected: (_) => setState(() {
                            _groupId = id;
                            _load();
                          }),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 48,
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final tab in [
                      ('', 'すべて'),
                      ('SPOT_VENUE', '聖地・ライブ会場'),
                      ('GROUP_MEMBER', 'グループ・メンバー'),
                      ('GLOSSARY_CALL', '用語・コール・ペンラ'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tab.$2),
                          selected: _category == tab.$1,
                          onSelected: (_) => setState(() {
                            _category = tab.$1;
                            _load();
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(child: Center(child: Text(_error!)))
            else if (_pages.isEmpty)
              const SliverFillRemaining(
                child: Center(child: Text('記事がまだありません')),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _buildCard(_pages[index]),
                    childCount: _pages.length,
                  ),
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: widget.themeColor,
        foregroundColor: Colors.white,
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.edit),
        label: const Text('記事を書く'),
      ),
    );
  }

  Widget _buildCard(dynamic raw) {
    final page = raw as Map<String, dynamic>;
    final category = page['category']?.toString() ?? '';
    final tags = page['tags']?.toString() ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () => _openDetail((page['id'] as num).toInt()),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  Chip(
                    label: Text(
                      _categoryLabel(category),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                    backgroundColor: _categoryColor(category),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                  if (page['group_name'] != null)
                    Chip(
                      label: Text(page['group_name'].toString()),
                      visualDensity: VisualDensity.compact,
                      backgroundColor: widget.themeColor.withValues(
                        alpha: 0.15,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                page['title'].toString(),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                page['summary']?.toString() ?? '',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  tags.split(',').map((tag) => '#${tag.trim()}').join('  '),
                  style: TextStyle(color: widget.themeColor, fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '最終更新: ${page['updated_at'] ?? ''}  •  ${page['updated_by_name'] ?? '不明'}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDetail(int id) async {
    try {
      final page = await widget.api.fetchWikiPageDetail(id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => DraggableScrollableSheet(
          initialChildSize: 0.92,
          builder: (context, controller) => Scaffold(
            appBar: AppBar(
              title: Text(page['title'].toString()),
              actions: [
                TextButton.icon(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _openEditor(page: page);
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('編集する'),
                ),
              ],
            ),
            body: ListView(
              controller: controller,
              padding: const EdgeInsets.all(16),
              children: [
                Chip(
                  label: Text(_categoryLabel(page['category'].toString())),
                  backgroundColor: _categoryColor(page['category'].toString())
                      .withValues(alpha: 0.18),
                ),
                if (page['summary']?.toString().isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Text(
                    page['summary'].toString(),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (page['official_spot'] != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.location_on,
                        color: Colors.deepPurple,
                      ),
                      title: Text(
                        page['official_spot']['name']?.toString() ?? '',
                      ),
                      subtitle: Text(
                        '緯度 ${page['official_spot']['latitude']} / 経度 ${page['official_spot']['longitude']}',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ..._renderMarkdown(page['content_md']?.toString() ?? ''),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _showRevisions(id),
                  icon: const Icon(Icons.history),
                  label: const Text('編集履歴'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  List<Widget> _renderMarkdown(String markdown) {
    return markdown.split('\n').map((line) {
      if (line.startsWith('## ')) {
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6),
          child: Text(
            line.substring(3),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
        );
      }
      if (line.startsWith('# ')) {
        return Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text(
            line.substring(2),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        );
      }
      if (line.trim().isEmpty) return const SizedBox(height: 8);
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(line.replaceFirst(RegExp(r'^[-*] '), '• ')),
      );
    }).toList();
  }

  Future<void> _showRevisions(int id) async {
    try {
      final revisions = await widget.api.fetchWikiRevisions(id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (_) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                '編集履歴',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...revisions.map((raw) {
                final revision = raw as Map<String, dynamic>;
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.edit_note),
                    title: Text(revision['edit_summary']?.toString() ?? ''),
                    subtitle: Text(
                      '${revision['edited_by_name'] ?? '不明'}  •  ${revision['created_at'] ?? ''}',
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _openEditor({Map<String, dynamic>? page}) async {
    final token = await widget.api.getToken();
    if (token == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('記事を書くにはログインが必要です')));
      }
      return;
    }
    final titleController = TextEditingController(
      text: page?['title']?.toString(),
    );
    final summaryController = TextEditingController(
      text: page?['summary']?.toString(),
    );
    final contentController = TextEditingController(
      text: page?['content_md']?.toString(),
    );
    final tagsController = TextEditingController(
      text: page?['tags']?.toString(),
    );
    final editSummaryController = TextEditingController();
    String category = page?['category']?.toString() ?? 'SPOT_VENUE';
    final allowedGroupIds = _groups
        .map((g) => (g['id'] as num).toInt())
        .toSet();
    final existingGroupId = page?['group_id'] == null
        ? null
        : (page!['group_id'] as num).toInt();
    int? groupId =
        existingGroupId != null && allowedGroupIds.contains(existingGroupId)
        ? existingGroupId
        : (_groupId ??
              (_groups.isEmpty ? null : (_groups.first['id'] as num).toInt()));
    if (groupId == null) return;
    int? spotId = page?['official_spot_id'] == null
        ? null
        : (page!['official_spot_id'] as num).toInt();
    List<dynamic> spots = [];
    try {
      spots = await widget.api.getOfficialSpots(groupId: groupId);
    } catch (_) {}
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: DraggableScrollableSheet(
            initialChildSize: 0.94,
            builder: (_, controller) => Scaffold(
              appBar: AppBar(
                title: Text(page == null ? '新しい記事を書く' : '記事を編集'),
                actions: [
                  TextButton(
                    onPressed: () async {
                      if (groupId == null ||
                          !allowedGroupIds.contains(groupId)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('設定済みの推しグループのみ記事に関連付けできます'),
                          ),
                        );
                        return;
                      }
                      final payload = <String, dynamic>{
                        'title': titleController.text.trim(),
                        'category': category,
                        'group_id': groupId,
                        'official_spot_id': spotId,
                        'summary': summaryController.text.trim(),
                        'content_md': contentController.text.trim(),
                        'tags': tagsController.text.trim(),
                        'edit_summary': editSummaryController.text.trim(),
                      };
                      try {
                        if (page == null) {
                          await widget.api.createWikiPage(payload);
                        } else {
                          await widget.api.updateWikiPage(
                            (page['id'] as num).toInt(),
                            payload,
                          );
                        }
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        await _load();
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(e.toString())));
                        }
                      }
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
              body: ListView(
                controller: controller,
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'カテゴリー'),
                    items: const [
                      DropdownMenuItem(
                        value: 'SPOT_VENUE',
                        child: Text('聖地・ライブ会場'),
                      ),
                      DropdownMenuItem(
                        value: 'GROUP_MEMBER',
                        child: Text('グループ・メンバー＆ディスコグラフィ'),
                      ),
                      DropdownMenuItem(
                        value: 'GLOSSARY_CALL',
                        child: Text('推し活用語・コール・ペンライトカラー'),
                      ),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => category = value ?? category),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(labelText: 'タイトル'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: groupId,
                    decoration: const InputDecoration(labelText: '関連グループ'),
                    items: [
                      ..._groups.map(
                        (g) => DropdownMenuItem<int?>(
                          value: (g['id'] as num).toInt(),
                          child: Text(g['name'].toString()),
                        ),
                      ),
                    ],
                    onChanged: (value) => setSheetState(() => groupId = value),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: spotId,
                    decoration: const InputDecoration(labelText: '公式スポット（任意）'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('なし'),
                      ),
                      ...spots.map(
                        (spot) => DropdownMenuItem<int?>(
                          value: (spot['id'] as num).toInt(),
                          child: Text(spot['title'].toString()),
                        ),
                      ),
                    ],
                    onChanged: (value) => setSheetState(() => spotId = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: summaryController,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: '概要'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      String template;
                      if (category == 'SPOT_VENUE') {
                        template =
                            '# 基本情報\n\n# アクセス\n\n# 収容人数・特徴\n\n# 座席・持ち物メモ\n';
                      } else if (category == 'GROUP_MEMBER') {
                        template = '# プロフィール\n\n# ディスコグラフィ\n\n- シングル\n- アルバム\n\n# 推しメン情報\n';
                      } else {
                        template = '# 用語の意味\n\n# コール\n\n# ペンライトカラー\n';
                      }
                      setSheetState(() => contentController.text = template);
                    },
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('テンプレートを挿入'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: contentController,
                    minLines: 12,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: '本文（Markdown）',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: tagsController,
                    decoration: const InputDecoration(labelText: 'タグ（カンマ区切り）'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: editSummaryController,
                    decoration: const InputDecoration(labelText: '編集メモ'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
