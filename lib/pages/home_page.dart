import 'dart:async';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cover_glass.dart';
import '../external_api.dart';
import '../player_controller.dart';
import '../settings.dart';
import '../subsonic.dart';
import '../widgets.dart';
import 'mini_player.dart';
import 'home_shell.dart';
import 'player_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final PlayerController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<Map<String, dynamic>>> _toplists;
  late Future<List<Map<String, dynamic>>> _qqPlaylists;
  late Future<List<Map<String, dynamic>>> _qqRadios;
  int _qqCategoryId = 3152; // QQ歌单分类：3152流行/41摇滚/48民谣/45电子/42说唱/61古风/49纯音乐/46爵士/43R&B/47古典
  int _qqRadioGroupIdx = 0; // QQ电台分组下拉当前选中组索引
  bool _userChangedRadio = false;
  bool _radioGroupsExpanded = false; // TV 电台分组折叠下拉展开态
  bool _playlistCatsExpanded = false; // QQ歌单分类"更多"展开态
  bool _userChangedCategory = false;
  static const List<Map<String, dynamic>> _qqCategories = [
    {'id': 3152, 'name': '流行'},
    {'id': 41, 'name': '摇滚'},
    {'id': 48, 'name': '民谣'},
    {'id': 45, 'name': '电子'},
    {'id': 61, 'name': '古风'},
    {'id': 49, 'name': '轻音乐'},
    {'id': 46, 'name': '爵士'},
    {'id': 43, 'name': 'R&B'},
    {'id': 47, 'name': '古典'},
    {'id': 68, 'name': '中国风'},
    {'id': 59, 'name': '经典'},
    {'id': 44, 'name': '乡村'},
    {'id': 51, 'name': '蓝调'},
    {'id': 53, 'name': '新世纪'},
    {'id': 64, 'name': 'KTV热歌'},
  ];
  late Future<List<Song>> _localRec;
  /// 小类选择行焦点节点（OK 大类后交焦点 = 进小类）
  final FocusNode _playlistCatFocus = FocusNode();
  final FocusNode _radioCatFocus = FocusNode();

  SubsonicClient? get _client => widget.controller.client;

  @override
  late int _lastBlRev;

  void initState() {
    super.initState();
    _lastBlRev = widget.settings.blacklistRev;
    widget.settings.addListener(_onSettingsChanged);
    _load();
    _loadPrefs();
    // 旧版导入无封面的 ID 歌单：进页后异步补封面
    WidgetsBinding.instance.addPostFrameCallback((_) => _backfillIdCovers());
  }

  /// 恢复歌单广场分类 / QQ电台分组的下拉选择（用户要求下次启动记住）
  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      final cid = p.getInt('qq_category_id');
      final ridx = p.getInt('qq_radio_group_idx');
      if (!mounted) return;
      setState(() {
        if (!_userChangedCategory) _qqCategoryId = cid ?? 3152;
        if (!_userChangedRadio) _qqRadioGroupIdx = ridx ?? 0;
      });
      if (cid != null && cid != 3152) {
        _qqPlaylists = widget.controller.external.qqPlaylists(categoryId: cid);
      }
    } catch (_) {}
  }

  void _saveCategory(int v) {
    _userChangedCategory = true;
    SharedPreferences.getInstance()
        .then((p) => p.setInt('qq_category_id', v))
        .catchError((_) {});
  }

  void _saveRadioGroup(int v) {
    _userChangedRadio = true;
    SharedPreferences.getInstance()
        .then((p) => p.setInt('qq_radio_group_idx', v))
        .catchError((_) {});
  }

  void _load() {
    final ext = widget.controller.external;
    // 真实排行榜：网易云 + （有QQ cookie时）QQ 榜单
    _toplists = _loadToplists();
    // QQ 歌单广场（按当前分类加载，默认流行）
    _qqPlaylists = ext.qqPlaylists(categoryId: _qqCategoryId);
    // QQ 电台列表（匿名接口）
    _qqRadios = ext.qqRadios();
    // 本地推荐
    _localRec = _dailyLocalRec();
  }

  /// 排行榜：网易云榜单 + QQ 热榜/新歌榜/飙升榜/流行指数榜混排（网易云前8 + QQ前4）。
  /// [xmusic] 2026-09-24 修复：QQ 榜单数据接口匿名可用（fcg_v8_toplist_cp），
  /// 不再依赖 QQ cookie 才显示——车机/未填 cookie 也能看到 QQ 四大榜；
  /// 有 cookie 时点进榜单走 QQ 音源播放，无 cookie 时由播放链网易云/酷我兜底。
  Future<List<Map<String, dynamic>>> _loadToplists() async {
    final ext = widget.controller.external;
    var lists = await ext
        .getToplists()
        .timeout(const Duration(seconds: 15))
        .catchError((_) => <Map<String, dynamic>>[]);
    final qq = await ext
        .qqToplists()
        .timeout(const Duration(seconds: 15))
        .catchError((_) => <Map<String, dynamic>>[]);
    if (qq.isNotEmpty) {
      lists = [...lists, ...qq.map((m) => {...m, 'source': 'qq'})];
    }
    return lists;
  }

  /// 每日30首：设置了 QQ cookie 用 QQ 热歌榜（播放走 QQ）；否则酷狗TOP500 → 网易云匹配播放。
  /// 过滤老歌（开关开 + 年份可确认且早于阈值时剔除）。
  List<Song> _filterOld(List<Song> songs) =>
      songs.where((s) => !widget.settings.isOld(s)).toList();
  /// 风格为 DJ 的曲目（歌名/歌手/专辑任一带 dj，大小写不敏感）全部过滤，用于榜单/歌单。
  bool _isDj(Song s) {
    bool hit(String? v) {
      if (v == null || v.isEmpty) return false;
      final l = v.toLowerCase();
      return l.contains('dj');
    }
    return hit(s.title) || hit(s.artist) || hit(s.album);
  }
  List<Song> _filterBlacklist(List<Song> songs) =>
      songs
          .where((s) => !widget.settings.isBlacklisted(s) && !_isDj(s))
          .toList();

  /// 本地推荐：按日期播种 + 当天缓存，每天变化（同日内稳定）。
  DateTime _localRecDay = DateTime(2000);
  List<Song> _localRecCached = const [];
  Future<List<Song>> _dailyLocalRec() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_localRecDay == today && _localRecCached.isNotEmpty) return _localRecCached;
    final pool = await (_client?.randomSongs(size: 60) ??
            Future.value(<Song>[]))
        .catchError((_) => <Song>[]);
    pool.shuffle(Random(today.year * 10000 + today.month * 100 + today.day));
    final picked = _filterBlacklist(_filterOld(pool.take(30).toList()));
    _localRecDay = today;
    _localRecCached = picked;
    return picked;
  }

  void _onSettingsChanged() {
    if (widget.settings.blacklistRev != _lastBlRev) {
      _lastBlRev = widget.settings.blacklistRev;
      _reload(); // 黑名单变化 → 重载每日30首/榜单/歌单
    }
  }

  @override
  void dispose() {
    _playlistCatFocus.dispose();
    _radioCatFocus.dispose();
    widget.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  Future<void> _reload() async {
    _load();
    await Future.wait([_toplists, _qqPlaylists, _qqRadios]);
  }

  Future<void> _playSongs(List<Song> songs, int index, {String? source}) async {
    // 先触发跳播放界面（不阻塞），再并行设置队列并播放。
    // 避免 playQueue 偶发解析卡住时 await 阻塞导致"点了歌不跳转"。
    if (context.mounted) {
      unawaited(openPlayerPage(
          context, settings: widget.settings, controller: widget.controller));
    }
    try {
      await widget.controller.playQueue(songs, index, source: source ?? 'QQ音乐');
    } catch (_) {
      // 播放失败也继续进播放界面，避免卡在列表页
    }
    if (mounted) setState(() {});
  }

  Future<void> _openPlaylist(String name, String playlistId,
      {String? coverUrl, List<Song>? songs}) async {
    // 已有数据（如热歌榜大卡片首页已加载）：直接进详情页，秒开不转圈、不再二次请求
    if (songs != null) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _PlaylistDetail(
          title: name,
          songs: songs,
          client: _client,
          settings: widget.settings,
          controller: widget.controller,
          coverUrl: coverUrl,
          onPlay: (i) => _playSongs(songs, i, source: name),
        ),
      ));
      return;
    }
    final ext = widget.controller.external;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<Song> fetched;
    String? error;
    try {
      fetched = _filterBlacklist(_filterOld(await ext.getPlaylistSongs(playlistId).timeout(const Duration(seconds: 20))));
    } catch (e) {
      fetched = const [];
      error = '加载失败（$e）';
    }
    if (fetched.isEmpty && error == null) error = '没有歌曲数据';
    if (!mounted) return;
    Navigator.pop(context); // dismiss loading
    // 无论成败都进入详情页：失败显示原因+重试，绝不空白页或无声返回
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: name,
        songs: fetched,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        coverUrl: coverUrl,
        error: error,
        onRetry: () => _openPlaylist(name, playlistId, coverUrl: coverUrl),
        onPlay: (i) => _playSongs(fetched, i, source: name),
      ),
    ));
  }

  /// QQ 榜单详情：拉 QQ 榜单歌曲（songmid），进列表页，播放走 QQ（带 cookie）。
  Future<void> _openQqToplist(String name, String id, String? coverUrl) async {
    final ext = widget.controller.external;
    final cookie = widget.settings.qqCookie;
    final songs = _filterBlacklist(_filterOld(await ext.qqToplistSongs(id, cookie: cookie, limit: 50)));
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: name,
        songs: songs,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        coverUrl: coverUrl,
        onPlay: (i) => _playSongs(songs, i, source: name),
      ),
    ));
  }

  /// QQ 精选歌单详情：qzone 老接口拉歌曲（songmid），进列表页，播放走 QQ→网易云/酷我兜底。
  Future<void> _openQqPlaylist(String name, String dissid, [String? coverUrl]) async {
    final ext = widget.controller.external;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<Song> songs;
    String? error;
    try {
      songs = _filterBlacklist(_filterOld(await ext.qqPlaylistSongs(dissid, limit: 100).timeout(const Duration(seconds: 20))));
    } catch (e) {
      songs = const [];
      error = '加载失败（$e）';
    }
    if (songs.isEmpty && error == null) error = '没有歌曲数据';
    if (!mounted) return;
    Navigator.pop(context);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: name,
        songs: songs,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        coverUrl: coverUrl,
        error: error,
        onRetry: () => _openQqPlaylist(name, dissid, coverUrl),
        onPlay: (i) => _playSongs(songs, i, source: name),
      ),
    ));
  }

  /// QQ 电台：拉电台推荐歌曲（匿名接口，每电台固定5首），进列表页播放。
  Future<void> _openQqRadio(String name, int radioId, {bool replace = false, String? coverUrl}) async {
    final ext = widget.controller.external;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<Song> songs;
    String? error;
    try {
      songs = _filterBlacklist(await ext.qqRadioSongs(radioId).timeout(const Duration(seconds: 20)));
    } catch (e) {
      songs = const [];
      error = '电台歌曲加载失败：$e';
    }
    if (songs.isEmpty && error == null) error = '没有歌曲数据';
    if (!mounted) return;
    Navigator.pop(context);
    final route = MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: name,
        songs: songs,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        coverUrl: coverUrl,
        error: error,
        onRetry: () => _openQqRadio(name, radioId, replace: true, coverUrl: coverUrl),
        onPlay: (i) => _playSongs(songs, i, source: 'QQ电台 · $name'),
      ),
    );
    // 重试时替换当前失败页，避免叠加页面导致返回两次
    if (replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  /// 每日30首·本地：每天随机30首本地歌，点卡先进歌单列表页。
  Future<void> _openDailyLocal() async {
    final songs = await _dailyLocalRec();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: '每日30首·本地',
        songs: songs,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        onPlay: (i) => _playSongs(songs, i, source: '每日30首·本地'),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Builder(builder: (context) {
      final mq = MediaQuery.of(context);
      final car = isCarScreen(context);
      final carP = car && mq.size.width < mq.size.height;
      final carLand = car && mq.size.width > mq.size.height;
      final scale = carP ? 1.6 : mq.textScaler.scale(14) / 14;
      return MediaQuery(
        data: mq.copyWith(textScaler: TextScaler.linear(scale)),
        child: BigScreenText(
      child: Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      // [xmusic] AppBar 恒 0 高（与音乐库/搜索/设置一致）：透明 AppBar 在竖屏会吞掉
      // body 顶部 TabBar 的触摸事件（extendBodyBehindAppBar 让内容延伸到其下方）。
      // 顶部间距由 body Padding（viewPadding.top + 顶部避让滑块）负责。
      appBar: AppBar(
        toolbarHeight: 0.0,
        primary: false,
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
      ),
      body: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: Stack(
          children: [
      DefaultTabController(
        length: 6,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.only(
                top: mq.viewPadding.top + (carLand ? 8 : widget.settings.carTopInset),
                left: 8,
                right: 8,
              ),
              child: TabBar(
                isScrollable: true,
                labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
                tabs: const [
                  Tab(text: 'QQ电台'),
                  Tab(text: 'QQ歌单'),
                  Tab(text: 'QQ音乐榜'),
                  Tab(text: '网易云榜'),
                  Tab(text: 'LX精选'),
                  Tab(text: 'ID歌单'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // ===== Tab 1: QQ电台 =====
                  RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
            // QQ 电台（匿名接口：电台列表 → 点进拉 5 首推荐歌曲）
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _qqRadios,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 18, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('电台加载失败：${snap.error}',
                              maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.orange, fontSize: 13)),
                        ),
                      ],
                    ),
                  );
                }
                // 电台按组渲染：下拉菜单选择分组（选择持久化），下方网格卡片（与歌单广场同尺寸同排列）
                final groups = snap.data ?? const <Map<String, dynamic>>[];
                if (groups.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text('电台暂无数据',
                        style: TextStyle(color: Colors.grey, fontSize: 13)),
                  );
                }
                final gi = _qqRadioGroupIdx >= groups.length ? 0 : _qqRadioGroupIdx;
                final radios = ((groups[gi]['radios'] as List?) ?? const [])
                    .cast<Map<String, dynamic>>()
                    .where((r) => (r['name'] as String? ?? '') != '个性电台')
                    .toList();
                final car = isCarScreen(context);
                final carP = car &&
                    MediaQuery.sizeOf(context).width <
                        MediaQuery.sizeOf(context).height;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(builder: (_) {
                            final chips = <Widget>[
                              for (var i = 0; i < (groups.length > 5 ? 5 : groups.length); i++)
                                TvFocus(
                                  onSelect: () {
                                    if (i != gi) {
                                      setState(() => _qqRadioGroupIdx = i);
                                      _saveRadioGroup(i);
                                    }
                                  },
                                  child: ChoiceChip(
                                    label: Text(
                                      (groups[i]['groupName'] as String?) ?? '电台',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    selected: i == gi,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    onSelected: (_) {
                                      if (i == gi) return;
                                      setState(() => _qqRadioGroupIdx = i);
                                      _saveRadioGroup(i);
                                    },
                                  ),
                                ),
                              if (groups.length > 5)
                                TvFocus(
                                  focusNode: _radioCatFocus,
                                  onSelect: () => setState(() =>
                                      _radioGroupsExpanded = !_radioGroupsExpanded),
                                  child: InkWell(
                                    onTap: () => setState(() =>
                                        _radioGroupsExpanded = !_radioGroupsExpanded),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                            color: Colors.grey.shade600, width: 1),
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Text('更多',
                                              style: TextStyle(fontSize: 13)),
                                          Icon(
                                            _radioGroupsExpanded
                                                ? Icons.arrow_drop_up_rounded
                                                : Icons.arrow_drop_down_rounded,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ];
                            return mq.size.width > mq.size.height
                                ? Row(
                                    children: [
                                      for (final c in chips)
                                        Expanded(child: Center(child: c)),
                                    ],
                                  )
                                : Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: chips,
                                  );
                          }),
                          if (_radioGroupsExpanded && groups.length > 5)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              decoration: BoxDecoration(
                                border: Border.all(
                                    color: Colors.grey.shade600, width: 1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var i = 0; i < groups.length; i++)
                                    TvFocus(
                                      autofocus: i == 5,
                                      onSelect: () {
                                        setState(() {
                                          _qqRadioGroupIdx = i;
                                          _radioGroupsExpanded = false;
                                        });
                                        _saveRadioGroup(i);
                                        _radioCatFocus.requestFocus();
                                      },
                                      child: InkWell(
                                        onTap: () {
                                          setState(() {
                                            _qqRadioGroupIdx = i;
                                            _radioGroupsExpanded = false;
                                          });
                                          _saveRadioGroup(i);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 10),
                                          color: i == gi
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: 0.28)
                                              : null,
                                          child: Text(
                                            (groups[i]['groupName'] as String?)
                                                ?? '电台',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: i == gi
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: i == gi
                                                  ? Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                  : null,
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
                    const SizedBox(height: 8),
                    GridView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      gridDelegate: carP
                          ? const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.86)
                          : SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: (car ? 176 : 118) * widget.settings.homeCardScale,
                              mainAxisSpacing: car ? 12 : 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: car ? 0.7 : 0.72),
                      children: [
                        for (final r in radios)
                          _radioCardV2(
                            (r['name'] as String?) ?? '',
                            int.tryParse(r['id'].toString()) ?? 0,
                            r['coverUrl'] as String?,
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
                    ],
                  ),
                ),
                // ===== Tab 2: QQ歌单 =====
                RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
            // QQ 精选歌单（用户强烈要求；硬编码 dissid，点进才拉歌曲）
            // QQ歌单分类切换（歌单广场）：横排 N(横5竖4)+更多下拉, 与电台一致
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Builder(builder: (_) {
                    final chips = <Widget>[
                      for (var i = 0;
                          i < (mq.size.width > mq.size.height
                              ? (_qqCategories.length > 5 ? 5 : _qqCategories.length)
                              : (_qqCategories.length > 4 ? 4 : _qqCategories.length));
                          i++)
                        TvFocus(
                          enabled: true,
                          onSelect: () {
                            final v = _qqCategories[i]['id'] as int;
                            if (v == _qqCategoryId) return;
                            setState(() => _qqCategoryId = v);
                            _qqPlaylists = widget.controller.external.qqPlaylists(categoryId: v);
                            _saveCategory(v);
                          },
                          child: ChoiceChip(
                            label: Text('${_qqCategories[i]['name']}'),
                            selected: _qqCategories[i]['id'] == _qqCategoryId,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            onSelected: (_) {
                              final v = _qqCategories[i]['id'] as int;
                              if (v == _qqCategoryId) return;
                              setState(() => _qqCategoryId = v);
                              _qqPlaylists = widget.controller.external.qqPlaylists(categoryId: v);
                              _saveCategory(v);
                            },
                          ),
                        ),
                      if (_qqCategories.length >
                          (mq.size.width > mq.size.height ? 5 : 4))
                        TvFocus(
                          focusNode: _playlistCatFocus,
                          onSelect: () => setState(() =>
                              _playlistCatsExpanded = !_playlistCatsExpanded),
                          child: InkWell(
                            onTap: () => setState(() =>
                                _playlistCatsExpanded = !_playlistCatsExpanded),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                border: Border.all(
                                    color: Colors.grey.shade600, width: 1),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('更多', style: TextStyle(fontSize: 13)),
                                  Icon(
                                    _playlistCatsExpanded
                                        ? Icons.arrow_drop_up_rounded
                                        : Icons.arrow_drop_down_rounded,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ];
                    return mq.size.width > mq.size.height
                        ? Row(
                            children: [
                              for (final c in chips)
                                Expanded(child: Center(child: c)),
                            ],
                          )
                        : Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: chips,
                          );
                  }),
                  if (_playlistCatsExpanded &&
                      _qqCategories.length >
                          (mq.size.width > mq.size.height ? 5 : 4))
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade600, width: 1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final c in _qqCategories)
                            TvFocus(
                              onSelect: () {
                                final v = c['id'] as int;
                                setState(() {
                                  _qqCategoryId = v;
                                  _playlistCatsExpanded = false;
                                });
                                _qqPlaylists = widget.controller.external
                                    .qqPlaylists(categoryId: v);
                                _saveCategory(v);
                                _playlistCatFocus.requestFocus();
                              },
                              child: InkWell(
                                onTap: () {
                                  final v = c['id'] as int;
                                  setState(() {
                                    _qqCategoryId = v;
                                    _playlistCatsExpanded = false;
                                  });
                                  _qqPlaylists = widget.controller.external
                                      .qqPlaylists(categoryId: v);
                                  _saveCategory(v);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  color: c['id'] == _qqCategoryId
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                      : null,
                                  child: Text('${c['name']}',
                                      style: const TextStyle(fontSize: 14)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _qqPlaylists,
              builder: (context, snap) {
                // [xmusic] 2026-09-30 接口失败时显示原因（便于定位网络/风控/解析问题），
                // 无数据时显示占位提示，绝不回退到用户个人歌单。
                if (snap.hasError) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 18, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('歌单广场加载失败：${snap.error}',
                              maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.orange, fontSize: 13)),
                        ),
                      ],
                    ),
                  );
                }
                final list = snap.data ?? const [];
                if (list.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        Icon(Icons.cloud_off_outlined, size: 18, color: Colors.grey),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text('歌单广场暂无数据，点右上角刷新重试',
                              style: TextStyle(color: Colors.grey, fontSize: 13)),
                        ),
                      ],
                    ),
                  );
                }
                final cards = list;
                final _carP = isCarScreen(context) && MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
                return GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  gridDelegate: _carP
                      ? const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 10, childAspectRatio: 0.86)
                      : SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: (isCarScreen(context) ? 176 : 118) * widget.settings.homeCardScale, mainAxisSpacing: isCarScreen(context) ? 12 : 10, crossAxisSpacing: 10, childAspectRatio: isCarScreen(context) ? 0.7 : 0.72),
                  children: cards.map((p) => _qqPlaylistCardV2(
                    p['name'] as String,
                    p['dissid'] as String,
                    p['coverImgUrl'] as String?,
                  )).toList(),
                );
              },
            ),

                    ],
                  ),
                ),
                // ===== Tab 3: QQ音乐榜 =====
                RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [_toplistTab('qq')],
                  ),
                ),
                // ===== Tab 4: 网易云榜 =====
                RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [_toplistTab('ne')],
                  ),
                ),
                // ===== Tab 5: LX精选 =====
                RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [_lxTab()],
                  ),
                ),
                // ===== Tab 6: ID歌单 =====
                RefreshIndicator(
                  onRefresh: _reload,
                  child: _idTab(),
                ),
                ],
              ),
            ),
          ],
        ),
      ),
          ],
        ),
      ),
    )),
      );
    });
  }

  /// Tab「QQ音乐榜」/「网易云榜」：_toplists 按 source 过滤。
  Widget _toplistTab(String source) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _toplists,
      builder: (context, snap) {
        final items = (snap.data ?? const <Map<String, dynamic>>[])
            .where((t) => source == 'qq'
                ? t['source'] == 'qq'
                : t['source'] != 'qq')
            .toList();
        if (items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 24, 16, 24),
            child: Text('榜单加载中或暂无数据',
                style: TextStyle(color: Colors.grey, fontSize: 13)),
          );
        }
        final car = isCarScreen(context);
        final carP = car &&
            MediaQuery.sizeOf(context).width <
                MediaQuery.sizeOf(context).height;
        return GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          gridDelegate: carP
              ? const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.98)
              : SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent:
                      (car ? 176 : 118) * widget.settings.homeCardScale,
                  mainAxisSpacing: car ? 12 : 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: car ? 0.8 : 1.1),
          children: items
              .map((t) => _toplistCardV2(
                    t['name'] as String,
                    t['id'] as String,
                    t['coverImgUrl'] as String?,
                    source: source,
                  ))
              .toList(),
        );
      },
    );
  }

  /// Tab「LX精选」：静态预设网格（与原榜单区 LX 网格一致）。
  Widget _lxTab() {
    final car = isCarScreen(context);
    final carP = car &&
        MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      gridDelegate: carP
          ? const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 10,
              childAspectRatio: 0.86)
          : SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  (car ? 176 : 118) * widget.settings.homeCardScale,
              mainAxisSpacing: car ? 12 : 10,
              crossAxisSpacing: 10,
              childAspectRatio: car ? 0.7 : 0.72),
      children: ExternalApi.lxPresets
          .map((p) => _lxCardV2(p['name']!, p['id']!, p['coverUrl'] as String?))
          .toList(),
    );
  }

  /// Tab「ID歌单」：导入的 QQ 歌单，卡片与首页歌单一致、行距收紧(8)。
  Widget _idTab() {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final list = widget.settings.importedQqPlaylists;
        final car = isCarScreen(context);
        final carP = car &&
            MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      list.isEmpty
                          ? '输入 QQ 歌单 ID 或链接导入，或从 QQ 账号找回'
                          : '已导入 ${list.length} 个歌单，点右侧「+」继续导入',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                  if (list.isNotEmpty)
                    IconButton.filledTonal(
                      tooltip: '从 QQ 账号找回',
                      onPressed: _recoverFromQq,
                      icon: const Icon(Icons.cloud_download_outlined),
                    ),
                  IconButton.filledTonal(
                    tooltip: '导入歌单',
                    onPressed: _showIdImportDialog,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('还没有 ID 歌单\n点上方「+」，粘贴歌单链接或填歌单 ID\n例：y.qq.com/.../9683093831 → 9683093831',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey, fontSize: 13)),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _recoverFromQq,
                              icon: const Icon(Icons.cloud_download_outlined),
                              label: const Text('从 QQ 账号找回歌单'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _recoverFromNas,
                              icon: const Icon(Icons.storage_outlined),
                              label: const Text('从 NAS 恢复'),
                            ),
                            const SizedBox(height: 16),
                            Builder(builder: (_) {
                              final raw = widget.settings.debugImportedQqRaw();
                              final rawStr = raw.isEmpty ? '(空)' : raw.join(', ');
                              final msg = '[诊断] prefs原始 ' + raw.length.toString() + ' 条: ' + rawStr;
                              return Text(
                                msg,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.orange.shade700,
                                    fontSize: 11,
                                    fontFamily: 'monospace'),
                              );
                            }),
                          ],
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      gridDelegate: carP
                          ? const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.86)
                          : SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: (car ? 176 : 118) *
                                  widget.settings.homeCardScale,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 10,
                              childAspectRatio: car ? 0.7 : 0.72),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final e = list[i];
                        final cover = (e['cover'] ?? '').toString();
                        return GestureDetector(
                          onLongPress: () => _showIdPlaylistMenu(e),
                          child: _qqPlaylistCardV2(e['name'] ?? '歌单',
                              e['id']!, cover.isEmpty ? null : cover),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }


  /// ID 歌单长按菜单：重命名 / 删除（与音乐库一致）。
  /// ID 歌单导入：弹窗收 ID/链接 → 拉取校验 → 存入 → 自动打开。
  Future<void> _showIdImportDialog() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入 QQ 歌单'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '歌单 ID 或歌单链接',
            isDense: true,
          ),
          onSubmitted: (_) => Navigator.of(ctx).pop(ctrl.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('导入')),
        ],
      ),
    );
    ctrl.dispose();
    final dissid = _extractQqId(raw ?? '');
    if (dissid.isEmpty || !mounted) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    String name = '';
    List<Song> songs = const [];
    String cover = '';
    try {
      (name, songs, cover) =
          await widget.controller.external.qqPlaylistDetail(dissid);
    } catch (_) {/* 拉取失败按空处理 */}
    if (!mounted) return;
    Navigator.pop(context);
    if (songs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('导入失败：未找到该歌单，请检查 ID')));
      return;
    }
    await widget.settings.addImportedQqPlaylist(
        dissid, name.isEmpty ? '歌单 $dissid' : name,
        cover: cover);
    if (!mounted) return;
    await _openQqPlaylist(name.isEmpty ? '歌单 $dissid' : name, dissid, cover);
  }

  static String _extractQqId(String raw) {
    final m = RegExp(r'(\d{5,})').firstMatch(raw);
    return m?.group(1) ?? raw.trim();
  }

  /// 从 QQ 账号找回歌单：提取 cookie 中 uin（或让用户输入 QQ 号），拉取全部自建歌单导入。
  Future<void> _recoverFromQq() async {
    final s = widget.settings;
    String uin = '';
    final m = RegExp(r'uin=o?(\d+)').firstMatch(s.qqCookie);
    if (m != null) uin = m.group(1)!;
    if (uin.isEmpty) {
      final ctrl = TextEditingController();
      uin = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('从 QQ 账号找回'),
              content: TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: '输入你的 QQ 号',
                  isDense: true,
                ),
                onSubmitted: (_) => Navigator.of(ctx).pop(ctrl.text),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('取消')),
                FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                    child: const Text('找回')),
              ],
            ),
          ) ??
          '';
      ctrl.dispose();
    }
    uin = uin.trim();
    if (uin.isEmpty || !mounted) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    int ok = 0, fail = 0;
    try {
      final playlists = await widget.controller.external
          .qqUserCreatedDiss(uin, cookie: s.qqCookie);
      for (final p in playlists) {
        try {
          await s.addImportedQqPlaylist(p['id']!, p['name']!,
              cover: p['cover'] ?? '');
          ok++;
        } catch (_) {
          fail++;
        }
      }
    } catch (e) {
      fail = -1;
    }
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(fail == -1
            ? '找回失败：请检查 QQ 号或网络'
            : '找回完成：成功 $ok 个${fail > 0 ? '，失败 $fail 个' : ''}')));
  }

  /// 从 NAS 恢复歌单：强制拉取 xmusic_blacklist.json 合并。
  Future<void> _recoverFromNas() async {
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    String? err;
    try {
      err = await widget.settings.syncBlacklistPull(force: true);
    } catch (e) {
      err = '$e';
    }
    if (!mounted) return;
    Navigator.pop(context);
    final n = widget.settings.importedQqPlaylists.length;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err != null
            ? 'NAS 恢复失败：$err'
            : (n > 0 ? 'NAS 恢复完成：当前 $n 个歌单' : 'NAS 恢复：未找到歌单（检查 NAS 备份）'))));
  }

  Future<void> _showIdPlaylistMenu(Map<String, String> e) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(e['name'] ?? '歌单',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('ID: ${e['id']}', maxLines: 1),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('重命名'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'rename') {
      final ctrl = TextEditingController(text: e['name'] ?? '');
      final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('重命名歌单'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLength: 30,
            decoration: const InputDecoration(labelText: '歌单名称'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text),
                child: const Text('确定')),
          ],
        ),
      );
      if (name != null && name.trim().isNotEmpty) {
        await widget.settings.renameImportedQqPlaylist(e['id']!, name.trim());
        if (mounted) setState(() {});
      }
    } else if (action == 'delete') {
      await widget.settings.removeImportedQqPlaylist(e['id']!);
      if (mounted) setState(() {});
    }
  }

  /// 旧版导入的 ID 歌单无封面：异步补封面（失败静默）。
  Future<void> _backfillIdCovers() async {
    final need = widget.settings.importedQqPlaylists
        .where((e) => (e['cover'] ?? '').toString().isEmpty)
        .toList();
    for (final e in need) {
      if (!mounted) return;
      final cover =
          await widget.controller.external.qqPlaylistCover(e['id']!);
      if (!mounted) return;
      if (cover.isNotEmpty) {
        await widget.settings.updateImportedQqCover(e['id']!, cover: cover);
        if (mounted) setState(() {});
      }
    }
  }

  /// 每日30首小卡（在线/本地两栏）：渐变底 + 图标 + 标题副标题，点击进对应歌单。
  Widget _daily30Card({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> colors,
    String? coverUrl,
    VoidCallback? onTap,
  }) {
    return Material(
      borderRadius: BorderRadius.circular(14),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(8)),
                    clipBehavior: Clip.antiAlias,
                    child: (coverUrl != null && coverUrl!.isNotEmpty)
                        ? Image.network(coverUrl!, width: 36, height: 36, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(icon, color: Colors.white, size: 22))
                        : Icon(icon, color: Colors.white, size: 22),
                  ),
                  const Spacer(),
                  const Icon(Icons.play_arrow_rounded, color: Colors.white70),
                ],
              ),
              const SizedBox(height: 10),
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  /// 半宽歌单卡（本地推荐）：渐变底 + 图标 + 标题 + 副标题，点击进歌单页。
  Widget _miniCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> colors,
    VoidCallback? onTap,
  }) {
    return Material(
      borderRadius: BorderRadius.circular(14),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 110,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: Colors.white, size: 30),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 大图卡片统一装饰：图片铺满 + 底部渐变 + 半透明标题覆盖（首页卡片新样式）。
  /// 自适应字号标题：长名称从 base 每次 -0.5 缩到 minSize，直到 maxLines 行内放下（ellipsis 兜底）。
  Widget _fitTitle(String text,
      {required double base,
      required int maxLines,
      required TextStyle style,
      double minSize = 8.5}) {
    return LayoutBuilder(builder: (context, box) {
      double fs = base;
      while (fs > minSize) {
        final tp = TextPainter(
          text: TextSpan(text: text, style: style.copyWith(fontSize: fs)),
          textDirection: TextDirection.ltr,
          maxLines: maxLines,
        )..layout(maxWidth: box.maxWidth);
        final ok = !tp.didExceedMaxLines;
        tp.dispose();
        if (ok) break;
        fs -= 0.5;
      }
      return Text(text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(fontSize: fs));
    });
  }

  Widget _cardOverlay(Widget img, String name, {String? badge}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        img,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black.withOpacity(0.6)],
              ),
            ),
          ),
        ),
        if (badge != null)
          Positioned(
            left: 4,
            top: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(badge,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        Positioned(
          left: 6,
          right: 6,
          bottom: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: _fitTitle(
                name,
                base: 13 * widget.settings.homeTitleFont,
                maxLines: 3,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    height: 1.2)),
          ),
        ),
      ],
    );
  }

  /// 榜单卡 v2：大图 + 半透明标题覆盖 + TV 焦点。
  Widget _toplistCardV2(String name, String id, String? coverUrl,
      {String source = ''}) {
    final theme = Theme.of(context);
    final srcLabel = source == 'qq' ? 'QQ音乐' : '网易云';
    void open() {
      if (source == 'qq') {
        _openQqToplist(name, id, coverUrl);
      } else {
        _openPlaylist(name, id, coverUrl: coverUrl);
      }
    }

    return TvFocus(
      enabled: widget.settings.tvMode,
      onSelect: open,
      child: Material(
        borderRadius: BorderRadius.circular(12),
        elevation: 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: open,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: _cardOverlay(
              (coverUrl != null && coverUrl.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: coverUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 256,
                      memCacheHeight: 256,
                      httpHeaders: _imgHeaders(coverUrl!),
                      placeholder: (_, __) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                      errorWidget: (_, __, ___) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                    )
                  : Container(
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const Icon(Icons.queue_music_rounded,
                          color: Colors.white54, size: 34),
                    ),
              name,
              badge: srcLabel,
            ),
          ),
        ),
      ),
    );
  }

  /// QQ 电台卡 v2：大图 + 半透明标题覆盖 + TV 焦点。
  Widget _radioCardV2(String name, int id, String? coverUrl) {
    final theme = Theme.of(context);
    return TvFocus(
      enabled: widget.settings.tvMode,
      onSelect: () => id > 0 ? _openQqRadio(name, id, coverUrl: coverUrl) : null,
      child: Material(
        borderRadius: BorderRadius.circular(12),
        elevation: 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => id > 0 ? _openQqRadio(name, id, coverUrl: coverUrl) : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: _cardOverlay(
              (coverUrl != null && coverUrl.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: coverUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 256,
                      memCacheHeight: 256,
                      httpHeaders: const {
                        'User-Agent': 'Mozilla/5.0',
                        'Referer': 'https://y.qq.com/'
                      },
                      placeholder: (_, __) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                      errorWidget: (_, __, ___) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                    )
                  : Container(
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: Icon(Icons.radio_rounded,
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
              name,
            ),
          ),
        ),
      ),
    );
  }

  /// QQ 歌单卡 v2：大图 + 半透明标题覆盖 + TV 焦点。
  Widget _qqPlaylistCardV2(String name, String dissid, String? coverUrl) {
    final theme = Theme.of(context);
    return TvFocus(
      enabled: widget.settings.tvMode,
      onSelect: () => _openQqPlaylist(name, dissid, coverUrl),
      child: Material(
        borderRadius: BorderRadius.circular(12),
        elevation: 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openQqPlaylist(name, dissid, coverUrl),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: _cardOverlay(
              (coverUrl != null && coverUrl.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: coverUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 256,
                      memCacheHeight: 256,
                      httpHeaders: const {
                        'User-Agent': 'Mozilla/5.0',
                        'Referer': 'https://y.qq.com/'
                      },
                      placeholder: (_, __) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                      errorWidget: (_, __, ___) =>
                          Container(color: theme.colorScheme.surfaceContainerHighest),
                    )
                  : Container(
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: Icon(Icons.queue_music_rounded,
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
              name,
            ),
          ),
        ),
      ),
    );
  }

  /// LX 精选卡 v2：大图 + 半透明标题覆盖 + TV 焦点。
  Widget _lxCardV2(String name, String id, String? coverUrl) {
    final theme = Theme.of(context);
    Widget fallback() => Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1F2733), Color(0xFF3A4A5F)],
            ),
          ),
          child: const Icon(Icons.album_rounded, color: Colors.white70, size: 34),
        );
    return TvFocus(
      enabled: widget.settings.tvMode,
      onSelect: () => _openLxPlaylist(name, id),
      child: Material(
        borderRadius: BorderRadius.circular(12),
        elevation: 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openLxPlaylist(name, id),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: _cardOverlay(
              (coverUrl != null && coverUrl.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: coverUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 256,
                      memCacheHeight: 256,
                      httpHeaders: const {
                        'User-Agent': 'Mozilla/5.0',
                        'Referer': 'https://music.163.com/'
                      },
                      placeholder: (_, __) => fallback(),
                      errorWidget: (_, __, ___) => fallback(),
                    )
                  : fallback(),
              name,
            ),
          ),
        ),
      ),
    );
  }

  Widget _toplistCard(String name, String id, String? coverUrl,
      {String source = ''}) {
    // 来源角标文案（网易云/QQ音乐）
    final srcLabel = source == 'qq' ? 'QQ音乐' : '网易云';
    Widget srcBadge() => Positioned(
      left: 4, top: 4,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black45,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(srcLabel,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
      ),
    );
    // [xmusic] 车机横屏参考网易云车机版：方封面 + 下方标题；手机保持原铺满卡。
    if (isCarScreen(context)) {
      final carP = isCarScreen(context) &&
          MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => source == 'qq'
            ? _openQqToplist(name, id, coverUrl)
            : _openPlaylist(name, id, coverUrl: coverUrl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (carP)
              SizedBox(
                height: 116,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: (coverUrl != null && coverUrl.isNotEmpty)
                          ? CachedNetworkImage(
                              imageUrl: coverUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 256,
                              memCacheHeight: 256,
                              httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://music.163.com/'},
                              placeholder: (_, __) => Container(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                              errorWidget: (_, __, ___) => Container(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                            )
                          : Container(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(8),
                              child: Text(name,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 12, fontWeight: FontWeight.w700)),
                            ),
                    ),
                    srcBadge(),
                  ],
                ),
              )
            else
              SizedBox(
                height: 132,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: (coverUrl != null && coverUrl.isNotEmpty)
                          ? CachedNetworkImage(
                              imageUrl: coverUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 256,
                              memCacheHeight: 256,
                              httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://music.163.com/'},
                              placeholder: (_, __) => Container(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                              errorWidget: (_, __, ___) => Container(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                            )
                          : Container(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(8),
                              child: Text(name,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 12, fontWeight: FontWeight.w700)),
                            ),
                    ),
                    srcBadge(),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13, fontWeight: FontWeight.w500)),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    return Material(
      borderRadius: BorderRadius.circular(12),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => source == 'qq'
            ? _openQqToplist(name, id, coverUrl)
            : _openPlaylist(name, id, coverUrl: coverUrl),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (coverUrl != null && coverUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  memCacheWidth: 256,
                  memCacheHeight: 256,
                  httpHeaders: _imgHeaders(coverUrl!),
                  placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                  errorWidget: (_, __, ___) => Container(color: theme.colorScheme.surfaceContainerHighest),
                )
              else
                // QQ 榜单等无封面：渐变底 + 榜单名文字，不再只显示灰块
                Container(
                  color: theme.colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              if (coverUrl != null && coverUrl.isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black.withOpacity(0.6)],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
  /// QQ 精选歌单卡：方形圆角封面 + 下方标题（文字放图下完整显示，不叠在图上截断；横竖屏同排布）。
  /// QQ 电台卡（与歌单广场同尺寸同排列）：圆角方块封面 + 下方电台名，点击进电台歌曲。
  Widget _radioCard(String name, int id, String? coverUrl) {
    final theme = Theme.of(context);
    final carP = isCarScreen(context) &&
        MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => id > 0 ? _openQqRadio(name, id, coverUrl: coverUrl) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCarScreen(context))
            SizedBox(
              height: carP ? 116 : 132,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://y.qq.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(color: theme.colorScheme.surfaceContainerHighest),
                      )
                    : Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(Icons.radio_rounded, color: theme.colorScheme.onSurfaceVariant),
                      ),
              ),
            )
          else
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://y.qq.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(color: theme.colorScheme.surfaceContainerHighest),
                      )
                    : Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(Icons.radio_rounded, color: theme.colorScheme.onSurfaceVariant),
                      ),
              ),
            ),
          const SizedBox(height: 6),
          Text(name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 13, fontWeight: FontWeight.w500, height: 1.25)),
        ],
      ),
    );
  }

  Widget _qqPlaylistCard(String name, String dissid, String? coverUrl) {
    final theme = Theme.of(context);
    final carP = isCarScreen(context) &&
        MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openQqPlaylist(name, dissid, coverUrl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCarScreen(context))
            SizedBox(
              height: carP ? 116 : 132,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://y.qq.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(color: theme.colorScheme.surfaceContainerHighest),
                      )
                    : Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(Icons.queue_music_rounded, color: theme.colorScheme.onSurfaceVariant),
                      ),
              ),
            )
          else
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://y.qq.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(color: theme.colorScheme.surfaceContainerHighest),
                      )
                    : Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(Icons.queue_music_rounded, color: theme.colorScheme.onSurfaceVariant),
                      ),
              ),
            ),
          const SizedBox(height: 6),
          Text(name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 13, fontWeight: FontWeight.w500, height: 1.25)),
        ],
      ),
    );
  }

  /// LX 精选卡（网易云榜单/精选歌单，meting 先行版）：真实封面(可回退渐变) + 下方标题。
  Widget _lxCard(String name, String id, String? coverUrl) {
    final theme = Theme.of(context);
    final carP = isCarScreen(context) &&
        MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openLxPlaylist(name, id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCarScreen(context))
            SizedBox(
              height: carP ? 116 : 132,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://music.163.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft, end: Alignment.bottomRight,
                              colors: [Color(0xFF1F2733), Color(0xFF3A4A5F)],
                            ),
                          ),
                          child: const Icon(Icons.album_rounded, color: Colors.white70, size: 34),
                        ),
                      )
                    : Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                            colors: [Color(0xFF1F2733), Color(0xFF3A4A5F)],
                          ),
                        ),
                        child: const Icon(Icons.album_rounded, color: Colors.white70, size: 34),
                      ),
              ),
            )
          else
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        memCacheHeight: 256,
                        httpHeaders: const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://music.163.com/'},
                        placeholder: (_, __) => Container(color: theme.colorScheme.surfaceContainerHighest),
                        errorWidget: (_, __, ___) => Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft, end: Alignment.bottomRight,
                              colors: [Color(0xFF1F2733), Color(0xFF3A4A5F)],
                            ),
                          ),
                          child: const Icon(Icons.album_rounded, color: Colors.white70, size: 34),
                        ),
                      )
                    : Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                            colors: [Color(0xFF1F2733), Color(0xFF3A4A5F)],
                          ),
                        ),
                        child: const Icon(Icons.album_rounded, color: Colors.white70, size: 34),
                      ),
              ),
            ),
          const SizedBox(height: 6),
          Text(name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 13, fontWeight: FontWeight.w500, height: 1.25)),
        ],
      ),
    );
  }

  /// LX 精选歌单/榜单详情：meting 拉歌曲（已带直链），进列表页直接播放。
  Future<void> _openLxPlaylist(String name, String id) async {
    final ext = widget.controller.external;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<Song> songs;
    String? error;
    try {
      songs = await ext.lxMetingPlaylistSongs(id).timeout(const Duration(seconds: 20));
    } catch (e) {
      songs = const [];
      error = '加载失败（$e）';
    }
    if (songs.isEmpty && error == null) error = '没有歌曲数据';
    if (!mounted) return;
    Navigator.pop(context);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PlaylistDetail(
        title: name,
        songs: songs,
        client: _client,
        settings: widget.settings,
        controller: widget.controller,
        coverUrl: songs.isNotEmpty ? songs.first.coverUrl : null,
        error: error,
        onRetry: () => _openLxPlaylist(name, id),
        onPlay: (i) => _playSongs(songs, i, source: name),
      ),
    ));
  }

}

/// 歌单详情页（支持左滑删除歌曲，移除记录按歌单名本地持久化）
class _PlaylistDetail extends StatefulWidget {
  const _PlaylistDetail({
    required this.title,
    required this.songs,
    required this.client,
    required this.settings,
    required this.controller,
    required this.onPlay,
    this.coverUrl,
    this.error,
    this.onRetry,
  });

  final String title;
  final List<Song> songs;
  final SubsonicClient? client;
  final AppSettings settings;
  final PlayerController controller;
  final void Function(int index) onPlay;
  final String? coverUrl;
  final String? error;
  final VoidCallback? onRetry;

  @override
  State<_PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<_PlaylistDetail> {
  Set<String> _removed = <String>{};

  @override
  void initState() {
    super.initState();
    _loadRemoved();
  }

  Future<void> _loadRemoved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'playlist_removed_${widget.title}';
      final list = prefs.getStringList(key) ?? const <String>[];
      if (!mounted) return;
      setState(() => _removed = list.toSet());
    } catch (_) {}
  }

  Future<void> _removeSong(Song song) async {
    setState(() => _removed = {..._removed, song.id});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          'playlist_removed_${widget.title}', _removed.toList());
    } catch (_) {}
  }

  /// 未被移除的歌曲在原始列表中的索引（onPlay 需要原始索引）
  List<int> get _visibleIndices {
    final out = <int>[];
    for (var i = 0; i < widget.songs.length; i++) {
      if (!_removed.contains(widget.songs[i].id)) out.add(i);
    }
    return out;
  }

  /// 下载整个歌单到 NAS（WebDAV）：逐首上传，对话框显示进度，结束汇总结果。
  Future<void> _downloadAllToNas() async {
    if (!widget.settings.webdavConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('未配置 NAS (WebDAV)，请到 设置-个性化 中配置')));
      return;
    }
    final songs = widget.songs
        .where((s) => !_removed.contains(s.id))
        .toList();
    if (songs.isEmpty) return;
    var done = 0;
    var ok = 0;
    String? firstErr;
    void Function(void Function())? setDlg;
    // 弹出进度对话框（StatefulBuilder 让进度能刷新）
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          setDlg = set;
          return AlertDialog(
            title: const Text('下载到 NAS'),
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22, height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 16),
                Text('正在上传 $done/${songs.length}…'),
              ],
            ),
          );
        },
      ),
    );
    for (final s in songs) {
      final r = await widget.controller.uploadSongToNas(s, folder: widget.title);
      done++;
      if (r.startsWith('已上传')) {
        ok++;
      } else {
        firstErr ??= r;
      }
      setDlg?.call(() {});
    }
    if (!mounted) return;
    Navigator.of(context).pop(); // 关闭进度框
    final summary = ok == songs.length
        ? '已上传全部 $ok 首到 NAS'
        : '完成：成功 $ok/${songs.length} 首' +
            (firstErr != null ? '，失败示例：$firstErr' : '');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(summary)));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final songs = widget.songs;
    final client = widget.client;
    final settings = widget.settings;
    final controller = widget.controller;
    final onPlay = widget.onPlay;
    final coverUrl = widget.coverUrl;
    final error = widget.error;
    final onRetry = widget.onRetry;
    final mq = MediaQuery.of(context);
    // 背景封面：列表第一首有封面歌曲优先，入口封面兜底。
    // QQ 封面 URL 带尺寸段（T002R80x80 等），小封面全屏模糊后颜色极淡、观感接近纯白，
    // 统一放大到 T002R500x500，保证模糊背景颜色明显（与音乐库当前歌曲大封面观感一致）。
    final fbUrl = songs.isNotEmpty
        ? (songs.first.coverUrl != null && songs.first.coverUrl!.isNotEmpty
            ? songs.first.coverUrl
            : (songs.first.coverArt != null && songs.first.coverArt!.isNotEmpty
                ? client?.coverUrl(songs.first.coverArt!, size: 600)?.toString()
                : null))
        : null;
    String bigCover(String? u) {
      if (u == null || u.isEmpty) return u ?? '';
      return u.replaceFirstMapped(
          RegExp(r'T002R\d+x\d+'), (_) => 'T002R500x500');
    }

    final bgUrl = bigCover(fbUrl ?? coverUrl);
    // [xmusic] 背景与全局统一：PageBackground（当前播放封面模糊玻璃），
    // 与音乐库/搜索/歌手等页面完全一致；fallback 用歌单封面兜底。
    return PageBackground(
      controller: controller,
      settings: settings,
      fallbackCoverUrl: bgUrl,
      child: BigScreenText(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: (Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
                .copyWith(
                    statusBarColor: settings.coverColorBg
                        ? Colors.transparent
                        : Theme.of(context).colorScheme.surfaceContainer),
            child: Scaffold(
        backgroundColor: Colors.transparent,
      appBar: AppBar(
        toolbarHeight: 0.0,
        primary: false,
        backgroundColor: Colors.transparent,
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: mq.viewPadding.top,
              left: 8,
              right: 8,
            ),
            child: SizedBox(
              height: 44,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                if (coverUrl != null && coverUrl!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedNetworkImage(
                      imageUrl: coverUrl!,
                      width: 56, height: 56, fit: BoxFit.cover,
                      memCacheWidth: 168, memCacheHeight: 168,
                      httpHeaders: _imgHeaders(coverUrl!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('共 ${_visibleIndices.length} 首', style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _visibleIndices.isEmpty || error != null ? null : () {
                    songs.shuffle();
                    onPlay(0);
                  },
                  icon: const Icon(Icons.shuffle_rounded, size: 20),
                  label: const Text('随机'),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: _visibleIndices.isEmpty || error != null ? null : () => onPlay(0),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('顺序'),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                ),
                const SizedBox(width: 4),
                if (!isCarScreen(context))
                  TextButton.icon(
                    onPressed: _visibleIndices.isEmpty || error != null
                        ? null
                        : _downloadAllToNas,
                    icon: const Icon(Icons.cloud_download_rounded, size: 20),
                    label: const Text('全部下载'),
                    style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10)),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_rounded, size: 40),
                      const SizedBox(height: 8),
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      if (onRetry != null)
                        FilledButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重试'),
                        ),
                    ],
                  ),
                )
              : _visibleIndices.isEmpty
                ? const Center(child: Text('已全部移除'))
                : ListView.builder(
                    itemCount: _visibleIndices.length,
                    itemBuilder: (context, k) {
                      final i = _visibleIndices[k];
                      final song = songs[i];
                      return SongTile(
                        compact: true,
                        textScale: widget.settings.listTextScale,
                        song: song,
                        client: client,
                        tvMode: widget.settings.tvMode,
                        onTap: () => onPlay(i),
                        onFavorite: () async {
                          final s = song;
                          if (!s.fromExternal) {
                            try {
                              s.starred
                                  ? await client?.unstarSong(s.id)
                                  : await client?.starSong(s.id);
                            } catch (_) {}
                          }
                        },
                        blacklisted: widget.settings.isBlacklisted(song),
                        onBlacklist: () async {
                          final s = song;
                          if (widget.settings.isBlacklisted(s)) {
                            await widget.settings.removeBlacklist(s);
                          } else {
                            await widget.settings.addBlacklist(s);
                          }
                        },
                        onDelete: () => _removeSong(song),
                      );
                    },
                  ),
              ),
            ],
          ),
        ),
        // 迷你播放条放 body 底部而不是 bottomNavigationBar：
        // 避免个别设备上 bottomNavigationBar 槽位把迷你条撑满全屏、挤没列表（0.2.x 修复回归）
        // [xmusic] push页面miniplayer字体和HomeShell统一（textScaler 0.85横屏）
        MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(
              MediaQuery.of(context).size.width > MediaQuery.of(context).size.height ? 1.0 : 1.0,
            ),
          ),
          child: MiniPlayer(
            settings: settings,
            controller: controller,
            // 下面还有 _GlobalBottomNav 负责迪友栏避让，这里不能再加一层，
            // 否则 miniplayer 与底栏之间会多出 48dp 纯留白。
            bottomInsetOverride: 0,
          ),
        ),
        // [xmusic] push页面统一底部导航栏：点击切tab
        _GlobalBottomNav(settings: settings, controller: controller),
      ],
        )),
        ),
        ),
      );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.song, required this.client, required this.onTap});
  final Song song;
  final SubsonicClient? client;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 130,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              CoverImage(client: client, coverId: song.coverArt, coverUrl: song.coverUrl, size: 130, radius: 12, requestSize: 360),
              Positioned(right: 4, bottom: 4, child: Icon(Icons.play_circle_fill_rounded, size: 28, color: Colors.white.withOpacity(0.9))),
            ]),
            const SizedBox(height: 6),
            Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

Map<String, String> _imgHeaders(String u) {
  final host = Uri.parse(u).host.toLowerCase();
  if (host.contains('qq.com') || host.contains('gtimg.cn')) {
    return const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://y.qq.com/'};
  }
  if (host.contains('163') || host.contains('126.net')) {
    return const {'User-Agent': 'Mozilla/5.0', 'Referer': 'https://music.163.com/'};
  }
  return const {'User-Agent': 'Mozilla/5.0'};
}

/// [xmusic] push页面统一底部导航栏：和HomeShell一致，点击切tab
class _GlobalBottomNav extends StatelessWidget {
  const _GlobalBottomNav({required this.settings, required this.controller});
  final AppSettings settings;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isCarScreen = mq.size.shortestSide >= 480;
    final isLandscape = mq.size.width > mq.size.height;
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withOpacity(0.12),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withOpacity(0.35),
            width: 0.5,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: carBottomInsetOf(context, settings)),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: settings.coverColorBg ? Colors.transparent : cs.surfaceContainer,
            height: isCarScreen ? (isLandscape ? 64 : 84) : (isLandscape ? 56 : 64),
            iconTheme: WidgetStateProperty.resolveWith((states) =>
                IconThemeData(size: isCarScreen ? 34 : 24)),
          ),
          child: NavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (i) {
              HomeShell.switchToTab(i);
              Navigator.of(context).pop();
            },
            labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: isCarScreen ? 17 : 12,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
            )),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music_rounded),
                label: '音乐库',
              ),
              NavigationDestination(
                icon: Icon(Icons.search_rounded),
                selectedIcon: Icon(Icons.search_rounded),
                label: '搜索',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: '设置',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
