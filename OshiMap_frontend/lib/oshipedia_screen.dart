import 'package:flutter/material.dart';
import 'dart:async';

import 'api_client.dart';

class OshipediaScreen extends StatefulWidget {
  final ApiClient api;
  final Color themeColor;
  final int? groupId;
  const OshipediaScreen({
    super.key,
    required this.api,
    required this.themeColor,
    this.groupId,
  });

  @override
  State<OshipediaScreen> createState() => _OshipediaScreenState();
}

class _OshipediaScreenState extends State<OshipediaScreen> {
  final _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = {};
  String _category = '';
  List<dynamic> _pages = [];
  bool _loading = true;
  String? _error;

  Future<T?> _runDurationAwareAction<T>(Future<T> Function() action) async {
    final stopwatch = Stopwatch()..start();
    Timer? timer;
    bool shown = false;
    timer = Timer(
      Duration(
        milliseconds:
            ApiClient.shouldPredictLongAction ? 0 : 400,
      ),
      () async {
        if (!mounted) return;
        shown = true;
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
                    Text('読み込み中...'),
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
      timer.cancel();
      if (shown && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant OshipediaScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId) _load();
  }

  Future<void> _load() async {
    await _runDurationAwareAction(() async {
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        if (widget.groupId == null) {
          if (!mounted) return;
          setState(() {
            _pages = [];
            _loading = false;
          });
          return;
        }
        final pages = await widget.api.fetchWikiPages(
          category: _category.isEmpty ? null : _category,
          groupId: widget.groupId,
          query: _searchController.text,
        );
      final restrictedPages = pages.where((raw) {
        final page = raw as Map<String, dynamic>;
        final pageGroupId = (page['group_id'] as num?)?.toInt();
        return pageGroupId != null && pageGroupId == widget.groupId;
      }).toList();
      if (!mounted) return;
      setState(() {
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
    });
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
    if (!_loading && widget.groupId == null) {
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
    final groupName = _pages.isNotEmpty
        ? (_pages.first['group_name']?.toString() ?? '選択中の推しグループ')
        : '選択中の推しグループ';
    final lead = _pages.isNotEmpty
        ? (_pages.first['summary']?.toString() ??
            '$groupNameに関する聖地、メンバー、推し活情報をまとめた百科事典ページ。')
        : '$groupNameに関する聖地、メンバー、推し活情報をまとめた百科事典ページ。';
    final sections = _pages.isEmpty
        ? <Map<String, dynamic>>[
            {
              'title': '概要',
              'summary': '$groupNameに関する基本情報を編集して共有できます。',
              'content_md': '',
            },
          ]
        : _pages.map((raw) => raw as Map<String, dynamic>).toList();
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8FB),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      Text(groupName,
                          style: const TextStyle(
                              fontSize: 30, fontWeight: FontWeight.bold)),
                      const Divider(height: 18, thickness: 1),
                      Text(lead),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => _openEditor(),
                          icon: const Icon(Icons.add),
                          label: const Text('セクションを追加'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Table(
                            columnWidths: const {
                              0: FixedColumnWidth(112),
                              1: FlexColumnWidth(),
                            },
                            children: [
                              _infoRow('名称', groupName),
                              _themeInfoRow(),
                              _infoRow('記事・トピック', '${sections.length}件'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('目次',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              for (var i = 0; i < sections.length; i++)
                                _tocItem(i + 1,
                                    sections[i]['title']?.toString() ??
                                        'セクション ${i + 1}'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < sections.length; i++)
                        _buildEncSection(sections[i], i),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.center,
                        child: OutlinedButton.icon(
                          onPressed: () => _openEditor(),
                          icon: const Icon(Icons.add),
                          label: const Text('セクションを追加'),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  TableRow _infoRow(String label, String value) {
    return TableRow(children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Text(label,
            style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Text(value),
      ),
    ]);
  }

  TableRow _themeInfoRow() {
    return TableRow(children: [
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 7),
        child: Text('テーマカラー',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: widget.themeColor,
                border: Border.all(color: Colors.black26),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 8),
            Text('#${widget.themeColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}'),
          ],
        ),
      ),
    ]);
  }

  Widget _tocItem(int number, String title) {
    final key = _sectionKeys.putIfAbsent(title, () => GlobalKey());
    return InkWell(
      onTap: () => Scrollable.ensureVisible(
        key.currentContext!,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text('$number. $title',
            style: TextStyle(
                color: widget.themeColor, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _buildEncSection(Map<String, dynamic> page, int index) {
    final title = page['title']?.toString() ??
        (index == 0 ? '概要' : 'セクション ${index + 1}');
    final key = _sectionKeys.putIfAbsent(title, () => GlobalKey());
    final summary = page['summary']?.toString() ?? '';
    final content = page['content_md']?.toString() ?? '';
    final id = (page['id'] as num?)?.toInt();
    return Container(
      key: key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 24, thickness: 1),
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 21, fontWeight: FontWeight.bold)),
              ),
              TextButton.icon(
                onPressed: id == null ? () => _openEditor() : () => _openEditor(page: page),
                icon: const Icon(Icons.edit, size: 18),
                label: const Text('編集'),
              ),
            ],
          ),
          if (summary.isNotEmpty)
            Text(summary, style: const TextStyle(height: 1.5)),
          if (content.isNotEmpty) ...[
            const SizedBox(height: 8),
            ..._renderMarkdown(content),
          ],
        ],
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
                        'スポット情報',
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
    final allowedGroupIds = widget.groupId == null
        ? <int>{}
        : <int>{widget.groupId!};
    final existingGroupId = page?['group_id'] == null
        ? null
        : (page!['group_id'] as num).toInt();
    int? groupId =
        existingGroupId != null && allowedGroupIds.contains(existingGroupId)
            ? existingGroupId
            : widget.groupId;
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
