import 'dart:async';



import 'dart:convert';



import 'dart:io';



import 'dart:math';



import 'dart:ui' as ui;







import 'package:audio_service/audio_service.dart';



import 'package:flutter/foundation.dart';



import 'package:http/http.dart' as http;



import 'package:just_audio/just_audio.dart';



import 'package:path_provider/path_provider.dart';







import 'audio_handler.dart';



import 'external_api.dart';



import 'lyrics.dart';



import 'lyric_overlay.dart';



import 'local_library.dart';



import 'main.dart';



import 'settings.dart';



import 'subsonic.dart';







/// Playback mode: sequential, shuffle or repeat-one.



enum PlayMode { sequential, shuffle, repeatOne }







/// Owns the audio player, the play queue and the current song's lyrics.



class PlayerController extends ChangeNotifier {



  PlayerController(this.client, this.settings) {



    // 先停止AudioService自动恢复的播放



    unawaited(player.stop());



    _completedSub = player.processingStateStream.listen((s) {



      if (s == ProcessingState.completed) _onCompleted();



    });



    _playingSub = player.playingStream.listen((_) => notifyListeners());



    _positionSub = player.positionStream.listen((pos) {



      _lastPos = pos;



      _lastPosTime = DateTime.now();



    });



    _stuckTimer = Timer.periodic(const Duration(seconds: 3), (_) => _checkStuck());



    // 播放中每 5 秒自动存档一次：车机直接掉电/被杀进程时最多丢 5 秒进度。



    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {



      if (queue.isNotEmpty && player.playing) unawaited(saveLastState());



    });



    // 睡前模式：监听设置变化，启停倒计时



    settings.addListener(_startSleep);



    _startSleep();



    // 通知栏/车机的 next/prev 按键回调。



    audioHandler.onSkipNext = next;



    audioHandler.onSkipPrevious = previous;



    // PlayerController 接管即放行系统主动播放（方向盘/通知栏 play）。



    // 仅 restoreLastState 防 AudioService 启动自动恢复时短暂置 false。



    audioHandler.allowPlay = true;



  }







  final SubsonicClient? client; // 未配置 Navidrome 时为 null（首页/榜单/搜索仍可用）



  final AppSettings settings;



  AudioPlayer get player => audioHandler.player;







  ExternalApi get external => ExternalApi(settings.externalApiUrl);







  List<Song> queue = const [];



  /// 当前队列来源（歌单/榜单/电台/专辑名），播放页展示路径用。



  String? queueSource;



  int index = -1;



  Lyrics? lyrics;



  bool lyricsLoading = false;



  ui.Color? coverTint; // 当前播放封面主色（全局封面玻璃背景，随切歌更新）



  // 默认随机播放（用户要求：播放界面控制栏默认随机）



  PlayMode _repeat = PlayMode.shuffle;



  final Random _rnd = Random();



  /// 最近播放过的歌曲 ID（避免随机重复，按歌曲身份排除，不受歌单切换影响）。



  static const int _recentLimit = 10;



  final List<String> _recentIds = [];



  /// 本轮已播歌曲 id（无放回洗牌：整单走完一轮才允许重复；点播/增删/换清单按 id 天然兼容）。



  final Set<String> _playedThisCycle = {};



  /// 上一首真正播过的歌（切歌压栈用；存 Song 使历史跨清单仍可回溯播放）。



  Song? _lastPlayedSong;



  /// 听歌历史 / 前进栈：previous 弹历史回到上一次真听的歌，next 优先沿前进栈原路返回。



  final List<Song> _history = [];



  final List<Song> _forward = [];



  static const int _historyLimit = 60;



  /// 导航模式：0=普通切歌(压历史并清前进栈) 1=back(压前进栈) 2=forward(压历史)；成功切歌后复位。



  int _navMode = 0;







  late final StreamSubscription<ProcessingState> _completedSub;



  late final StreamSubscription<bool> _playingSub;



  late final StreamSubscription<Duration> _positionSub;



  late final Timer _stuckTimer;



  // ---- 睡前模式 ----



  Timer? _sleepTimer;



  Timer? _fadeTimer;



  double _baseVolume = 1.0;



  DateTime? _sleepEndAt;



  void _cancelSleep() {



    _sleepTimer?.cancel();



    _sleepTimer = null;



    _fadeTimer?.cancel();



    _fadeTimer = null;



    _sleepEndAt = null;



    unawaited(player.setVolume(_baseVolume));



  }



  void _startSleep() {



    _cancelSleep();



    if (!settings.sleepEnabled) return;



    final total = Duration(minutes: settings.sleepMinutes);



    _baseVolume = player.volume;



    _sleepEndAt = DateTime.now().add(total);



    _sleepTimer = Timer(total, () async {



      await player.pause();



      unawaited(player.setVolume(_baseVolume));



      _sleepEndAt = null;



    });



    if (settings.sleepFade) {



      // 从总时长50%开始线性渐弱到0，到点正好静音



      final fadeStartMs = total.inMilliseconds ~/ 2;



      _fadeTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {



        final end = _sleepEndAt;



        if (end == null) return;



        final remain = end.difference(DateTime.now()).inMilliseconds;



        final totalMs = total.inMilliseconds;



        final elapsed = totalMs - remain;



        if (elapsed < fadeStartMs) return;



        final t = (elapsed - fadeStartMs) / (totalMs - fadeStartMs); // 0→1



        final v = (_baseVolume * (1 - t)).clamp(0.0, _baseVolume);



        unawaited(player.setVolume(v));



      });



    }



  }



  Duration _lastPos = Duration.zero;



  DateTime _lastPosTime = DateTime.now();



  int _loadToken = 0;



  /// 已推送到悬浮窗的歌词行号（避免重复推送）。



  /// 播放加载令牌：快速连点切歌/自动播放时，只允许最新一次加载真正生效，



  /// 旧加载在关键节点放弃，避免两次 setUrl 相互覆盖造成竞态。



  int _playToken = 0;
  /// 用户是否已点过播放/切歌：一旦接管，restoreLastState 必须让位。
  bool _userTookOver = false;
  /// 防止冷启动时连点播放重复触发整条加载链。
  bool _reloadPending = false;



  /// 自动封面令牌：切歌/连点只允许最新一次自动封面生效。



  int _coverToken = 0;



  /// 正在解析播放地址（外源歌兜底链较长，UI 据此显示"加载中"，避免用户以为没反应）。



  bool loadingUrl = false;



  String? lastError;



  Duration _prevStuckPos = Duration.zero;



  Timer? _saveTimer;



  Future<void> _saveChain = Future.value();







  Future<File> get _stateFile async {



    final dir = await getApplicationDocumentsDirectory();



    return File('${dir.path}/last_player.json');



  }







  Future<void> saveLastState() {



    // 恢复完成前/空队列时不要覆盖已有存档（避免冷启动时被清空）



    if (queue.isEmpty) return Future.value();



    _saveChain = _saveChain.then((_) => _writeLastState());



    return _saveChain;



  }



  Future<void> _writeLastState() async {



    if (queue.isEmpty) return;



    try {



      final f = await _stateFile;



      final data = jsonEncode({



        'queueSource': queueSource,



        'index': index,



        'position': player.position.inMilliseconds,



        'queue': queue.map((s) => {



          'id': s.id, 'title': s.title, 'artist': s.artist, 'album': s.album,



          'durationSec': s.durationSec,



          'coverArt': s.coverArt, 'coverUrl': s.coverUrl, 'streamUrl': s.streamUrl,



          'fromExternal': s.fromExternal, 'externalSource': s.externalSource,



        }).toList(),



      });



      // 原子写：先写临时文件并 flush，再 rename 覆盖，防止下电瞬间把 JSON 写坏



      final tmp = File('${f.path}.tmp');



      await tmp.writeAsString(data, flush: true);



      try {



        await tmp.rename(f.path);



      } catch (_) {



        await f.writeAsString(data, flush: true);



      }



    } catch (_) {}



  }







  Future<void> restoreLastState() async {
    try {
      final f = await _stateFile;
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map;
      queueSource = (m['queueSource'] as String?) ?? '';
      final list = (m['queue'] as List?) ?? [];
      if (list.isEmpty) return;
      queue = list.map((e) => Song(
        id: e['id'], title: e['title'], artist: e['artist'], album: e['album'],
        durationSec: (e['durationSec'] as num?)?.toInt(),
        coverArt: e['coverArt'], coverUrl: e['coverUrl'], streamUrl: e['streamUrl'],
        fromExternal: e['fromExternal'] ?? false, externalSource: e['externalSource'],
      )).toList();
      index = (m['index'] as int?) ?? 0;
      if (index < 0) index = 0;
      if (index >= queue.length) index = queue.length - 1;
      notifyListeners();

      // 用户在这期间已经点过播放/切歌：恢复流程完全让位，避免覆盖。
      if (_userTookOver) return;

      // 阻止 AudioService 自动恢复造成的双播，但用 finally 保证一定放行，
      // 否则异常时方向盘/通知栏的 play 会被永久吞掉。
      audioHandler.allowPlay = false;
      try {
        await player.stop();
        try {
          await player.processingStateStream.firstWhere(
            (st) => st == ProcessingState.idle,
          ).timeout(const Duration(milliseconds: 800));
        } catch (_) {}
        // 原实现硬等 1500ms：上电时叠加网络/服务初始化，界面已出却点不动播放。
        await Future.delayed(const Duration(milliseconds: 200));
        if (_userTookOver) return;
        final savedPos = (m['position'] as num?)?.toInt() ?? 0;
        // 播放进度通过 startPosition 在 setUrl 后、开播前 seek，避免刚播又从头放
        await _loadAndPlay(index,
            autoplay: settings.autoPlay,
            startPosition: savedPos > 3000 ? Duration(milliseconds: savedPos) : null);
        if (_userTookOver) return;
        unawaited(saveLastState());
      } catch (_) {
      } finally {
        audioHandler.allowPlay = true;
      }
    } catch (_) {}
  }






  Song? get current =>



      (index >= 0 && index < queue.length) ? queue[index] : null;



  bool get hasNext => _forward.isNotEmpty || queue.length > 1;



  bool get hasPrev => _history.isNotEmpty || queue.length > 1;



  bool get playing => player.playing;



  PlayMode get repeat => _repeat;







  void cycleRepeat() {



    _repeat = PlayMode.values[(_repeat.index + 1) % PlayMode.values.length];



    _applyLoopMode();



    notifyListeners();



  }







  void _applyLoopMode() {



    player.setLoopMode(_repeat == PlayMode.repeatOne



        ? LoopMode.one



        : LoopMode.off);



  }







  Future<String> _mediaUrlForSong(Song s) async {



    if (s.streamUrl != null) return s.streamUrl!;



    if (s.fromExternal) {



      final src = s.externalSource ?? 'netease';



      // B站/QQ/酷我走直连；网易云走GDStudio聚合（稳定）



      if (src == 'bilibili') {



        final url = await external.biliStreamUrl(s.id);



        return url ?? '';



      }



      if (src == 'qq') {



        // vkey 直连受 IP/会员风控（2026 实测匿名/cookie 均拿不到 purl）：失败后并行兜底。



        // 并行：网易云(GDStudio) 与 酷我 同时尝试，先返回非空者先用，避免串行 60-90s 卡死。



        try {



          final url = await external



              .qqStreamUrl(s.id, cookie: settings.qqCookie)



              .timeout(const Duration(seconds: 4));



          if (url != null && url.isNotEmpty) return url;



        } catch (_) {}



        final ne = () async {



          try {



            final m = await external



                .matchNetease(s.title, s.artist)



                .timeout(const Duration(seconds: 10));



            if (m == null) return '';



            final u = await external



                .streamUrlFor(m.id, source: 'netease')



                .timeout(const Duration(seconds: 10));



            return u ?? '';



          } catch (_) {



            return '';



          }



        };



        final kw = () async {



          try {



            final u = await external



                .matchKuwo(s.title, s.artist)



                .timeout(const Duration(seconds: 15));



            return u ?? '';



          } catch (_) {



            return '';



          }



        };



        final f1 = ne();



        final f2 = kw();



        var fromF1 = false;



        final c1 = f1.then((v) {



          fromF1 = true;



          return v;



        });



        final c2 = f2.then((v) {



          fromF1 = false;



          return v;



        });



        final first = await Future.any([c1, c2]);



        if (first.isNotEmpty) return first;



        final other = await (fromF1 ? f2 : f1);



        if (other.isNotEmpty) return other;



        return first;



      }



      if (src == 'kuwo') {



        final url = await external



            .kuwoStreamUrl(s.id)



            .timeout(const Duration(seconds: 12));



        return url ?? '';



      }



      // netease 等其余源：GDStudio 失败后加酷我兜底（每日30首等网易云匹配源）



      try {



        final u = await external



            .streamUrlFor(s.id, source: 'netease')



            .timeout(const Duration(seconds: 12));



        if (u != null && u.isNotEmpty) return u;



      } catch (_) {}



      try {



        final kw = await external



            .matchKuwo(s.title, s.artist)



            .timeout(const Duration(seconds: 15));



        if (kw != null && kw.isNotEmpty) return kw;



      } catch (_) {}



      return '';



    }



    return client?.streamUrl(s.id)?.toString() ?? '';



  }







  /// 更新通知栏/锁屏显示的歌曲元数据。



  void _updateMediaItem(Song s) {



    try {



      Uri? art;



      if (s.coverUrl != null && s.coverUrl!.isNotEmpty) {



        art = Uri.tryParse(s.coverUrl!);



      } else if (s.coverArt != null) {



        art = client?.coverUrl(s.coverArt!, size: 500);



      }



      audioHandler.setMediaItem(MediaItem(



        id: s.id,



        title: s.title,



        artist: s.artist,



        album: s.album,



        duration: s.durationSec != null ? Duration(seconds: s.durationSec!) : null,



        artUri: art,



      ));



    } catch (_) {}



  }







  /// 当前歌曲无封面时，自动按歌名+歌手搜索封面（网易云）。



  /// 搜索结果只取封面 URL，不改变歌曲音源/ID，避免串歌。



  Future<void> _autoFetchCover() async {



    final s = current;



    if (s == null) return;



    if ((s.coverUrl ?? '').isNotEmpty || (s.coverArt ?? '').isNotEmpty) return;



    final tk = ++_coverToken;



    try {



      final hit = await external.matchNetease(s.title, s.artist);



      var cover = hit?.coverUrl ?? '';



      // [xmusic v0.4.462] 网易云搜索已不返回封面：用酷狗按歌名+歌手补图兜底。



      if (cover.isEmpty) {



        cover = await external.kugouSearchCover('${s.title} ${s.artist}') ?? '';



      }



      if (cover.isEmpty) return;



      if (tk != _coverToken || index < 0 || index >= queue.length) return;



      final old = queue[index];



      if (old.id != s.id) return;



      final updated = Song(



        id: old.id,



        title: old.title,



        artist: old.artist,



        album: old.album,



        albumId: old.albumId,



        durationSec: old.durationSec,



        coverArt: old.coverArt,



        starred: old.starred,



        coverUrl: cover,



        streamUrl: old.streamUrl,



        fromExternal: old.fromExternal,



        externalSource: old.externalSource,



      );



      queue[index] = updated;



      _updateMediaItem(updated);



      notifyListeners();



    } catch (_) {}



  }







  Future<void> _loadAndPlay(int i, {bool autoplay = true, Duration? startPosition}) async {



    if (i < 0 || i >= queue.length) return;



    // 车机识别：确保系统级 AudioService 就绪（首次 init 失败时播放前重试）。



    // 否则没有 MediaSession，车机桌面（迪友）枚举不到音素。



    // 系统 MediaSession 就绪与否不能阻塞播放：后台重试独立进行，
    // 原来这里 await 最长 30s，是「上电首曲点播放没反应」的主要阻塞点。
    unawaited(ensureSystemAudioHandler());



    final token = ++_playToken;



    // [xmusic] 立即推进 index：连点下一首时第二次能算到真正的下一首，不再因 index 滞后落到同一首。历史记录用 _lastPlayedSong，不受影响。



    index = i;



    notifyListeners();



    final s = queue[i];



    // 外源歌兜底链较长，先置"加载中"，UI 显示加载反馈，避免用户以为点歌没反应



    loadingUrl = true;



    notifyListeners();



    // [xmusic] 先展示后缓冲：网络慢时先把下一首的媒体项/歌词/封面/染色切过去，



    // 用户立刻看到切歌反馈，播放地址在后台慢慢解析，解析完再停旧歌播新歌。



    _updateMediaItem(s);



    _applyLoopMode();



    unawaited(refreshCoverTint());



    _loadLyrics();



    unawaited(_autoFetchCover());



    String url;



    try {



      url = await _mediaUrlForSong(s);



    } finally {



      // 无论成功失败都复位加载态（成功由播放器缓冲态接管，失败由错误提示接管）



      if (token == _playToken) {



        loadingUrl = false;



        notifyListeners();



      }



    }



    if (token != _playToken) return; // 期间已切歌，放弃本次加载



    if (url.isEmpty) throw '无法获取播放地址';



    _updateMediaItem(s);



    await player.stop();



    // [xmusic] 删除原 idle 硬等(1500ms)+200ms 延迟：just_audio.stop() 同步完成，setUrl 自行管理状态，这两段是每首切歌约 1.7s 的固定浪费。



    if (token != _playToken) return;



    // B站音轨 CDN 需要 UA + Referer，否则 403/拒绝



    if (s.fromExternal && s.externalSource == 'bilibili') {



      await player.setUrl(url, headers: ExternalApi.biliPlayHeaders);



    } else {



      await player.setUrl(url);



    }



    if (token != _playToken) return;



    // 断点续播：开播前先 seek 到存档进度（加载完成前的 seek 由 just_audio 排队）



    if (startPosition != null && startPosition > Duration.zero) {



      try { await player.seek(startPosition); } catch (_) {}



    }



    // 播放历史：普通切歌把上一首压入历史并作废前进栈；back/forward 导航走对称双栈。



    final newSong = queue[i];



    final prevSong = _lastPlayedSong;



    if (prevSong != null && prevSong.id != newSong.id) {



      if (_navMode == 1) {



        _forward.add(prevSong);



        if (_forward.length > _historyLimit) _forward.removeAt(0);



      } else {



        _history.add(prevSong);



        if (_history.length > _historyLimit) _history.removeAt(0);



        if (_navMode == 0) _forward.clear();



      }



    }



    _navMode = 0;



    _lastPlayedSong = newSong;



    // 本轮已播（无放回洗牌用）



    _playedThisCycle.add(newSong.id);



    // 记录最近播放（顺序/随机/点列表都算），随机切歌按歌曲 ID 避开最近播过的



    final _rid = queue[i].id;



    _recentIds.remove(_rid);



    _recentIds.add(_rid);



    if (_recentIds.length > _recentLimit) _recentIds.removeAt(0);



    if (autoplay) {



      // [xmusic] 不能 await：just_audio 的 play() Future 要到暂停/播完才完成，



      // await 会卡住后面的试听检测和存档/续播逻辑；这里后台启动。



      unawaited(player.play());



    }



    // 曲目一开播立即存档（进度随后由 5 秒周期自动保存刷新）



    unawaited(saveLastState());



    // [xmusic] 2026-09-24 试听片段检测（用户反馈：排行榜/每日30首部分歌只有 11/30 秒）：



    // 酷我 /nf/ 试听已在 external_api.kuwoStreamUrl 拦截；这里兜底检测"声明时长>60s



    // 但实际可播时长<40s"的试听（如 QQ vkey 非会员 30s 试听），自动换 GDStudio 网易云完整版重播。



    if (s.fromExternal && token == _playToken) {



      try {



        await player.processingStateStream.firstWhere(



          (st) => st == ProcessingState.ready,



        ).timeout(const Duration(seconds: 3));



        final realDur = player.duration?.inSeconds ?? 0;



        if (realDur > 0 && realDur < 60 && token == _playToken) {



          // 试听确认：用歌名+歌手匹配网易云，GDStudio 对 VIP 歌实测也返回完整文件



          final m = await external



              .matchNetease(s.title, s.artist)



              .timeout(const Duration(seconds: 10));



          if (m != null && token == _playToken) {



            final u2 = await external



                .streamUrlFor(m.id, source: 'netease')



                .timeout(const Duration(seconds: 10));



            if (u2 != null && u2.isNotEmpty && token == _playToken) {



              // [xmusic] 2026-09-24 同步更新队列元数据为网易云匹配结果：



              // 换源重播后界面必须显示"实际在播的歌"（原实现只换 URL 不换标题/歌手/专辑，



              // 若匹配到同名不同版/翻唱，会出现播放与显示对不上号）。



              queue[i] = Song(



                id: m.id,



                title: m.title,



                artist: m.artist,



                album: m.album,



                coverArt: m.coverArt,



                coverUrl: m.coverUrl,



                durationSec: m.durationSec,



                fromExternal: true,



                externalSource: 'netease',



              );



              await player.stop();



              // [xmusic] 换源重播同样去掉 idle 硬等，避免二次切歌再慢 1.5s。



              await player.setUrl(u2);



              index = i;



              notifyListeners();



              // 试听换源后 id 已变：同步历史/已播标记，防 previous 插回试听版



              _lastPlayedSong = queue[i];



              _playedThisCycle.add(queue[i].id);



              unawaited(refreshCoverTint());



              _applyLoopMode();



              _loadLyrics();



              if (autoplay) unawaited(player.play());



              unawaited(saveLastState());



            }




          } else {
            // 短歌换不到完整版，直接跳下一首
            unawaited(next());
            return;
          }



        }



      } catch (_) {}



    }



    // 每次切歌/开始播放都保存最新状态（曲目+进度），



    // 退出或清后台后恢复的就是退出时正在播的歌，而不是停留在最初点开的那首。



    unawaited(saveLastState());



  }







  void _checkStuck() {



    if (!player.playing) return;



    if (player.processingState != ProcessingState.ready) return;



    final now = player.position;



    if (now == _prevStuckPos && now.inMilliseconds < 500) {



      unawaited(player.seek(Duration(milliseconds: 500)));



      unawaited(player.play());



    }



    _prevStuckPos = now;



  }







  /// 过滤掉 live/现场/演唱会/伴唱/伴奏 版本的歌曲



  static bool _isFilteredSong(Song s) {



    final text = '${s.title} ${s.album} ${s.artist}'.toLowerCase();



    const bad = [



      'live', '现场', '演唱会', 'concert', 'lives', 'live版', 'livehouse', '音乐节', '巡回', '现场版',



      '伴唱', '伴奏', 'instrumental', 'karaoke', 'ktv', '卡拉',



      '不插电', 'unplugged', 'acoustic', 'dj', 'remix', '混音', '直播', 'demo', '小样', '试唱', '清唱',



    ];



    if (bad.any(text.contains)) return true;

    // 时长过滤：60秒以下视为片段/试听

    if (s.durationSec != null && s.durationSec! > 0 && s.durationSec! < 60) return true;

    return false;



  }







  Future<void> playQueue(List<Song> songs, int startIndex,



      {String? source}) async {
    _userTookOver = true;



    // 过滤掉 live/现场/伴唱 等版本



    final filtered = <Song>[];



    var adjustedIndex = startIndex;



    for (var i = 0; i < songs.length; i++) {



      if (_isFilteredSong(songs[i])) {



        if (i < startIndex) adjustedIndex--;



      } else {



        filtered.add(songs[i]);



      }



    }



    if (filtered.isEmpty) {



      queue = const [];



      queueSource = source;



      index = 0;



      notifyListeners();



      return;



    }



    if (adjustedIndex < 0) adjustedIndex = 0;



    if (adjustedIndex >= filtered.length) adjustedIndex = filtered.length - 1;



    queue = filtered;



    queueSource = source;



    index = adjustedIndex;



    notifyListeners();



    unawaited(refreshCoverTint());



    try {



      await _loadAndPlay(adjustedIndex, autoplay: true);



    } catch (e) {



      debugPrint('playQueue failed: $e');



      lastError = e.toString();



      notifyListeners();



    }



  }







  Future<void> enqueue(Song s) async {



    queue = List.of(queue)..add(s);



    notifyListeners();



  }







  Future<void> playAt(int i) async {
    _userTookOver = true;



    if (i < 0 || i >= queue.length) return;



    try {



      await _loadAndPlay(i);



    } catch (e) { lastError = e.toString(); notifyListeners(); }



  }







  /// 提取当前播放封面主色到 coverTint（全局封面玻璃背景），失败静默（保持原值）。



  Future<void> refreshCoverTint() async {



    final s = current;



    if (s == null) return;



    String? url;



    try {



      url = s.coverUrl?.isNotEmpty == true



          ? s.coverUrl!



          : client?.coverUrl(s.coverArt, size: 600)?.toString();



    } catch (_) { url = null; }



    if (url == null || url.isEmpty) return;



    try {



      final resp = await http.get(Uri.parse(url), headers: const {



        'User-Agent': 'Mozilla/5.0',



        'Referer': 'https://music.163.com/',



      }).timeout(const Duration(seconds: 8));



      if (resp.statusCode != 200) return;



      final codec = await ui.instantiateImageCodec(resp.bodyBytes);



      final frame = await codec.getNextFrame();



      final img = frame.image;



      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);



      if (bd == null) return;



      final bytes = bd.buffer.asUint8List();



      int r = 0, g = 0, b = 0, n = 0;



      final w = img.width, h = img.height;



      final step = max(1, (w * h) ~/ 4000);



      for (int y = 0; y < h; y += step) {



        for (int x = 0; x < w; x += step) {



          final i = (y * w + x) * 4;



          if (i + 2 >= bytes.length) continue;



          r += bytes[i]; g += bytes[i + 1]; b += bytes[i + 2]; n++;



        }



      }



      if (n == 0) return;



      final tint = ui.Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);



      if (coverTint != tint) { coverTint = tint; notifyListeners(); }



    } catch (_) {}



  }







  void _onCompleted() {



    if (_repeat == PlayMode.repeatOne) return;



    next();



  }







  void _playRandom() {



    if (queue.length <= 1) return;



    final n = queue.length;



    final curId = current?.id;



    final curArtist = (current?.artist ?? '').trim().toLowerCase();



    final curAlbum = (current?.album ?? '').trim().toLowerCase();



    // 最近窗口：避开刚听过的歌；窗口按队列大小收窄，让候选池始终足够大，



    // 不再「越抽越少只剩最后一首可选」，避免听多了能猜出下一首。



    final win = n <= 3 ? 1 : min(_recentIds.length, max(1, n ~/ 2));



    final recent = _recentIds.length > win



        ? _recentIds.sublist(_recentIds.length - win)



        : _recentIds;



    final blocked = recent.toSet();



    final cand = <int>[];



    for (var k = 0; k < n; k++) {



      if (queue[k].id == curId || blocked.contains(queue[k].id)) continue;



      cand.add(k);



    }



    if (cand.isEmpty) {



      for (var k = 0; k < n; k++) {



        if (queue[k].id != curId) cand.add(k);



      }



    }



    if (cand.isEmpty) return;



    // 动态权重：本轮已播、同歌手、同专辑降权，再加每次随机扰动，



    // 既保持多样性又让下一首不可预测（不再整单无放回硬轮询）。



    final weights = <double>[];



    var total = 0.0;



    for (final k in cand) {



      final s = queue[k];



      var w = 1.0;



      if (_playedThisCycle.contains(s.id)) w *= 0.45;



      if (curArtist.isNotEmpty && s.artist.trim().toLowerCase() == curArtist) w *= 0.3;



      if (curAlbum.isNotEmpty && s.album.trim().toLowerCase() == curAlbum) w *= 0.55;



      w *= 0.5 + _rnd.nextDouble();



      weights.add(w);



      total += w;



    }



    var r = _rnd.nextDouble() * total;



    var pick = cand.last;



    for (var j = 0; j < cand.length; j++) {



      r -= weights[j];



      if (r <= 0) { pick = cand[j]; break; }



    }



    // 本轮已播集合只做软降权；覆盖大半后重置，避免整轮耗尽被推算出来。



    if (_playedThisCycle.length >= (n * 0.7).ceil()) _playedThisCycle.clear();



    _playedThisCycle.add(queue[pick].id);



    _navMode = 0;



    unawaited(_loadAndPlay(pick));



  }



  Future<void> _loadLyrics() async {



    final s = current;



    if (s == null) return;



    final token = ++_loadToken;



    lyrics = null;



    lyricsLoading = true;



    notifyListeners();



    try {



      var result;



      final src = s.externalSource;



      if (lyricSourceIndex > 0) {



        // 备用源：跨源按 歌名+歌手 搜索取词（1网易云 / 2QQ / 3LX）



        try {



          final kw = '${s.title} ${s.artist}';



          if (lyricSourceIndex == 1) {



            final hits = await external.searchNeteaseDirect(kw, limit: 3);



            for (final cand in hits) {



              final lr = await external.lyricFor(cand.id, source: 'netease');



              if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



            }



          } else if (lyricSourceIndex == 2) {



            // QQ 源：当前歌曲本身是 QQ 源直接取词；否则搜索；均无词则网易云兜底



            if (s.externalSource == 'qq') {



              final lr = await external.qqLyric(s.id);



              if (lr != null && lr.lines.isNotEmpty) { result = lr; }



            }



            if (result == null) {



              final hits = await external.searchQq(kw, limit: 3);



              for (final cand in hits) {



                final lr = await external.qqLyric(cand.id);



                if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



              }



            }



            if (result == null) {



              final nh = await external.searchNeteaseDirect(kw, limit: 3);



              for (final cand in nh) {



                final lr = await external.lyricFor(cand.id, source: 'netease');



                if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



              }



            }



          } else if (lyricSourceIndex == 3) {



            final hits = await external.lxSearch(kw, limit: 3);



            for (final cand in hits) {



              if (cand.lrcUrl != null && cand.lrcUrl!.isNotEmpty) {



                final lr = await external.lxLrc(cand.lrcUrl!);



                if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



              }



            }



          }



        } catch (_) {}



      } else if (src == 'qq') {



        result = await external.qqLyric(s.id);



        // QQ 没词时按歌名+歌手搜网易云兜底（车机用户反馈"播放没歌词"）



        if (result == null || result.lines.isEmpty) {



          try {



            final hits = await external



                .searchNeteaseDirect('${s.title} ${s.artist}', limit: 3);



            for (final cand in hits) {



              final lr = await external.lyricFor(cand.id, source: 'netease');



              if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



            }



          } catch (_) {}



        }



      } else if (s.lrcUrl != null && s.lrcUrl!.isNotEmpty) {



        // 外源歌曲自带歌词直链（LX/meting 的 lrc）：直接用直链拉词，不走通用歌词查询。



        result = await external.lxLrc(s.lrcUrl!);



      } else if (s.fromExternal) {



        // [xmusic v0.4.462] 聚合 API 常 503：按本源取词后，失败则按歌名+歌手搜网易云直连歌词。



        result = await external.lyricFor(s.id, source: src ?? 'netease');



        if (result == null || result.lines.isEmpty) {



          try {



            final kw = '${s.title} ${s.artist}';



            final hits = await external.searchNeteaseDirect(kw, limit: 3);



            for (final cand in hits) {



              final lr = await external.neteaseLyricDirect(cand.id);



              if (lr != null && lr.lines.isNotEmpty) { result = lr; break; }



            }



          } catch (_) {}



        }



      } else {



        // 本地文件歌：优先同目录 .lrc；其次 Navidrome 歌词；最后按歌名+歌手搜网易云兜底



        result = null;



        if ((s.streamUrl ?? '').startsWith('file://')) {



          try {



            final lrc = await LocalLibrary.lrcFor(s);



            if (lrc != null && lrc.trim().isNotEmpty) {



              result = Lyrics.fromLrc(lrc);



            }



          } catch (_) {}



        }



        result ??= await client?.lyricsFor(s);



        if (result == null || result.lines.isEmpty) {



          try {



            final hits = await external



                .searchNeteaseDirect('${s.title} ${s.artist}', limit: 3);



            for (final cand in hits) {



              final lr = await external.lyricFor(cand.id, source: 'netease');



              if (lr != null && lr.lines.isNotEmpty) {



                result = lr;



                break;



              }



            }



          } catch (_) {}



        }



      }



      if (token != _loadToken) return;



      lyrics = (result == null || result.lines.isEmpty) ? null : result;



    } catch (e) {



      debugPrint('lyrics failed: $e');



    }



    lyricsLoading = false;



    notifyListeners();



  }







  /// 歌词源索引：0默认 / 1网易云 / 2QQ / 3LX。双击刷新时 +1 循环切换。



  int lyricSourceIndex = 0;



  String get lyricSourceName => switch (lyricSourceIndex) {



        0 => '默认',



        1 => '网易云',



        2 => 'QQ音乐',



        _ => 'LX',



      };



  void reloadLyrics({bool switchSource = false}) {



    if (switchSource) lyricSourceIndex = (lyricSourceIndex + 1) % 4;



    _loadLyrics();



  }







  // ---- 下载 ----







  Future<String> downloadSongToLocal(Song s) async {



    final url = await _mediaUrlForSong(s);



    if (url.isEmpty) return '无法获取下载地址';



    final bytes = await http.get(



      Uri.parse(url),



      headers: (s.fromExternal && s.externalSource == 'bilibili')



          ? ExternalApi.biliPlayHeaders



          : const {},



    );



    if (bytes.statusCode != 200) return '下载失败 HTTP ${bytes.statusCode}';



    // 优先使用用户配置的下载路径；未配置时回退到应用专属外部存储目录



    String base;



    if (settings.downloadPath.trim().isNotEmpty) {



      base = settings.downloadPath.trim();



    } else {



      base = (await getExternalStorageDirectory())?.path ??



          (await getApplicationDocumentsDirectory()).path;



    }



    final dir = Directory(base);



    try {



      if (!await dir.exists()) await dir.create(recursive: true);



    } catch (_) {



      return '无法创建目录 $base，请在系统设置中授予存储权限';



    }



    final safe = _safeName('${s.title} - ${s.artist}');



    final file = File('${dir.path}/$safe.mp3');



    try {



      await file.writeAsBytes(bytes.bodyBytes);



    } catch (_) {



      return '保存失败：无写入权限，请授予存储权限后重试';



    }



    return '已保存到 ${file.path}';



  }







  Future<String> uploadSongToNas(Song s, {String? folder}) async {



    if (!settings.webdavConfigured) return '未配置 NAS (WebDAV) 地址';



    final url = await _mediaUrlForSong(s);



    if (url.isEmpty) return '无法获取下载地址';



    final media = await http.get(Uri.parse(url));



    if (media.statusCode != 200) return '获取歌曲失败 HTTP ${media.statusCode}';



    final base = settings.webdavUrl.replaceAll(RegExp(r'/+$'), '');



    final sub = (settings.webdavPath.trim().isEmpty ? 'Music/xmusic' : settings.webdavPath.trim()).replaceAll(RegExp(r'^/|/$'), '');



    // 文件命名：歌曲-歌手；下载整个歌单时外层加歌单名文件夹



    final dir = (folder == null || folder.trim().isEmpty)



        ? ''



        : '${_safeName(folder.trim())}/';



    final path = '$base/$sub/$dir${_safeName('${s.title} - ${s.artist}')}.mp3';



    final auth = '${settings.webdavUser}:${settings.webdavPass}';



    final encoded = base64Encode(utf8.encode(auth));



    final resp = await http.put(



      Uri.parse(path),



      headers: {



        'Authorization': 'Basic $encoded',



        'Content-Type': 'audio/mpeg',



      },



      body: media.bodyBytes,



    );



    if (resp.statusCode >= 200 && resp.statusCode < 300) {



      return '已上传到 NAS: $path';



    }



    return 'NAS 上传失败 HTTP ${resp.statusCode}';



  }







  Future<String> downloadCurrentToLocal() async {



    final s = current;



    if (s == null) return '没有正在播放的歌曲';



    return downloadSongToLocal(s);



  }







  Future<String> uploadCurrentToNas() async {



    final s = current;



    if (s == null) return '没有正在播放的歌曲';



    return uploadSongToNas(s);



  }







  static String _safeName(String s) =>



      s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();







  Future<void> next() async {



    _userTookOver = true;



    // 前进栈优先：previous 回退后按原路逐首返回



    if (_forward.isNotEmpty) {



      final nxt = _forward.removeLast();



      _navMode = 2;



      var j = queue.indexWhere((s) => s.id == nxt.id);



      if (j < 0) {



        queue = List.of(queue)..insert(index < 0 ? 0 : index, nxt);



        j = queue.indexWhere((s) => s.id == nxt.id);



        notifyListeners();



      }



      try {



        await _loadAndPlay(j);



        return;



      } catch (_) {



        _navMode = 0;



      }



    }



    if (_repeat == PlayMode.shuffle) { _playRandom(); return; }



    if (queue.isEmpty) return;



    // [xmusic] 切歌治本：外源歌（QQ/B站）地址解析失败时自动跳过，不再卡在旧歌



    final n = queue.length;



    var i = (index + 1) % n;



    for (var tried = 0; tried < n; tried++) {



      try {



        await _loadAndPlay(i);



        return;



      } catch (_) {



        i = (i + 1) % n;



      }



    }



    lastError = '队列内歌曲均无法播放';



    notifyListeners();



  }



  Future<void> previous() async {



    _userTookOver = true;



    if (queue.isEmpty) return;



    // 历史优先：回到上一次真正在听的歌（而非列表相邻歌）；历史走完才退回列表上一首



    while (_history.isNotEmpty) {



      final prv = _history.removeLast();



      if (current != null && prv.id == current!.id) continue;



      _navMode = 1;



      var j = queue.indexWhere((s) => s.id == prv.id);



      if (j < 0) {



        // 换过清单后旧歌已不在队列：插回当前播放位置再播，保证回得去



        queue = List.of(queue)..insert(index < 0 ? 0 : index, prv);



        j = queue.indexWhere((s) => s.id == prv.id);



        notifyListeners();



      }



      try {



        await _loadAndPlay(j);



        return;



      } catch (_) {



        _navMode = 0;



      }



    }



    // [xmusic] 历史为空：退回列表上一首（也算 back，压前进栈，next 可原路返回）



    _navMode = 1;



    final n = queue.length;



    var i = index <= 0 ? n - 1 : index - 1;



    for (var tried = 0; tried < n; tried++) {



      try {



        await _loadAndPlay(i);



        return;



      } catch (_) {



        i = i <= 0 ? n - 1 : i - 1;



      }



    }



    _navMode = 0;



    lastError = '队列内歌曲均无法播放';



    notifyListeners();



  }



  void togglePlay() {
    _userTookOver = true;
    if (player.playing) {
      unawaited(player.pause());
      unawaited(saveLastState());
      return;
    }
    if (queue.isEmpty) return;
    // 冷启动恢复流程还没加载音源（或 AudioService 重建把音源清掉）时，
    // player 处于 idle，play() 对无音源的播放器无效且异常被 unawaited 吞掉，
    // 表现就是「刚进去那首歌点播放播不出来」。这里改为重新加载并播放当前曲目。
    if (player.processingState == ProcessingState.idle) {
      if (_reloadPending) return;
      _reloadPending = true;
      unawaited(_loadAndPlay(index, autoplay: true)
          .whenComplete(() => _reloadPending = false));
      return;
    }
    audioHandler.allowPlay = true;
    unawaited(player.play());
  }






  bool get currentStarred => current?.starred ?? false;







  Future<void> toggleStar() async {



    final s = current;



    if (s == null) return;



    final nowStarred = !s.starred;



    queue[index] = Song(



      id: s.id,



      title: s.title,



      artist: s.artist,



      album: s.album,



      albumId: s.albumId,



      durationSec: s.durationSec,



      coverArt: s.coverArt,



      starred: nowStarred,



      coverUrl: s.coverUrl,



      streamUrl: s.streamUrl,



      fromExternal: s.fromExternal,



      externalSource: s.externalSource,



    );



    notifyListeners();



    if (s.fromExternal) return;



    try {



      if (nowStarred) {



        await client?.starSong(s.id);



      } else {



        await client?.unstarSong(s.id);



      }



    } catch (e) {



      debugPrint('star toggle failed: $e');



    }



  }







  /// 收藏/取消收藏队列里第 i 首（播放列表面板左滑/右侧图标）



  Future<void> toggleStarAt(int i) async {



    if (i < 0 || i >= queue.length) return;



    final s = queue[i];



    final nowStarred = !s.starred;



    queue[i] = Song(



      id: s.id,



      title: s.title,



      artist: s.artist,



      album: s.album,



      albumId: s.albumId,



      durationSec: s.durationSec,



      coverArt: s.coverArt,



      starred: nowStarred,



      coverUrl: s.coverUrl,



      streamUrl: s.streamUrl,



      fromExternal: s.fromExternal,



      externalSource: s.externalSource,



    );



    notifyListeners();



    if (s.fromExternal) return;



    try {



      if (nowStarred) {



        await client?.starSong(s.id);



      } else {



        await client?.unstarSong(s.id);



      }



    } catch (e) {



      debugPrint('star toggle at failed: $e');



    }



  }







  /// 从播放队列移除第 i 首（删除当前歌则跳到下一首继续）



  Future<void> removeFromQueue(int i) async {



    if (i < 0 || i >= queue.length) return;



    // 删除的歌不再参与历史回溯（防 previous 插回已删歌）



    final removedId = queue[i].id;



    _history.removeWhere((s) => s.id == removedId);



    _forward.removeWhere((s) => s.id == removedId);



    if (_lastPlayedSong != null && _lastPlayedSong!.id == removedId) {



      _lastPlayedSong = null;



    }



    final wasCurrent = i == index;



    final q = List.of(queue)..removeAt(i);



    if (wasCurrent) {



      if (q.isEmpty) {



        queue = q;



        index = 0;



        notifyListeners();



        return;



      }



      index = index.clamp(0, q.length - 1);



      queue = q;



      notifyListeners();



      await playAt(index);



      return;



    }



    queue = q;



    if (i < index) index--;



    notifyListeners();



  }







  @override



  void dispose() {



    _completedSub.cancel();



    _playingSub.cancel();



    _positionSub.cancel();



    _stuckTimer.cancel();



    _saveTimer?.cancel();



    settings.removeListener(_startSleep);



    _cancelSleep();



    super.dispose();



  }



}



