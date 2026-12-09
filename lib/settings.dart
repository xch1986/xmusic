import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'subsonic.dart';
import 'external_api.dart';
import 'widgets.dart';
import 'audio_handler.dart';

enum AppThemeMode { system, light, dark }

class AppSettings extends ChangeNotifier {
  static const double minScale = 0.2;
  static const double maxScale = 4.0;
  static const double scaleStep = 0.1;

  static const _kScale = 'lyric_scale';
  static const _kScaleP = 'lyric_scale_p';
  static const _kScaleL = 'lyric_scale_l';
  static const _kUrl = 'server_url';
  static const _kUser = 'username';
  static const _kSalt = 'salt';
  static const _kToken = 'token';
  static const _kTheme = 'theme_mode';
  static const _kExternal = 'external_api_url';
  static const _kExternalList = 'external_api_list';
  static const _kExternalDisabled = 'external_api_disabled';
  static const _kDavUrl = 'webdav_url';
  static const _kDavUser = 'webdav_user';
  static const _kDavPass = 'webdav_pass';
  static const _kDavPath = 'webdav_path';
  static const _kDavName = 'webdav_name';
  static const _kBgColor = 'bg_color';
  static const _kCoverColorBg = 'cover_color_bg';
  static const _kLyricActive = 'lyric_active';
  static const _kLyricPast = 'lyric_past';
  static const _kLyricFuture = 'lyric_future';
  static const _kLyricStrokeEnabled = 'lyric_stroke_enabled';
  static const _kLyricStrokeColor = 'lyric_stroke_color';
  static const _kLyricStrokeAlpha = 'lyric_stroke_alpha';
  static const _kLyricStrokeWidth = 'lyric_stroke_width';
  static const _kAutoPlay = 'auto_play';
  static const _kDownloadPath = 'download_path';
  static const _kQqCookie = 'qq_cookie';
  static const _kFilterOld = 'filter_old';
  static const _kOldYear = 'old_year';
  static const _kBlacklist = 'blacklist';
  static const _kSyncNas = 'sync_nas';
  static const _kImportedQq = 'imported_qq_playlists';
  static const _kNavHintDismissed = 'nav_hint_dismissed';
  static const _kSleepEnabled = 'sleep_timer_enabled';
  static const _kSleepMinutes = 'sleep_timer_minutes';
  static const _kSleepFade = 'sleep_fade_volume';
  static const _kCarBottomInset = 'car_bottom_inset';
  static const _kListTextScale = 'list_text_scale';
  static const _kCarTopInset = 'car_top_inset';
  static const _kTvMode = 'tv_mode';
  // ---- 播放页布局自定义（倍率默认 1.0 = 原样；距顶/距底 dp 默认 0 = 用原值） ----
  static const _kPlayerCoverScale = 'player_cover_scale';
  static const _kPlayerLyricFontScale = 'player_lyric_font_scale';
  static const _kPlayerLyricLineScale = 'player_lyric_line_scale';
  static const _kPlayerControlGapScale = 'player_control_gap_scale';
  static const _kPlayerIconScale = 'player_icon_scale';
  static const _kPlayerMarginScale = 'player_margin_scale';
  static const _kPlayerTopPad = 'player_top_pad';
  static const _kPlayerBottomPad = 'player_bottom_pad';
  static const _kPlayerTopPadLand = 'player_top_pad_land';
  static const _kPlayerBottomPadLand = 'player_bottom_pad_land';
  // ---- 播放页高级细分参数（统一倍率 key，默认 1.0 = 原样） ----
  static const playerAdvKeys = <String>[
    'titleFont',        // 歌名字号
    'artistFont',       // 歌手/专辑字号
    'titleGap',         // 歌名-歌手间距
    'cornerIcon',       // 首页/返回图标大小
    'cornerGap',        // 首页/返回图标与歌名间距
    'controlIcon',      // 控制栏播放/上下曲图标大小
    'sideIcon',         // 侧栏图标大小（首页/返回钮不受此参数影响）
    'sideGap',          // 侧栏图标间距
    'lyricMargin',      // 歌词左右边距
    'seekGap',          // 进度条区上下间距
    'queueTitleFont',   // 播放列表歌名字号
    'queueArtistFont',  // 播放列表歌手字号
  ];
  static const _kPlayerAdvPrefix = 'player_adv_';
  // ---- 播放页区域纵向占比（倍率默认 1.0 = 原 flex/高度） ----
  static const playerAreaKeys = <String>[
    'pathArea',     // 路径区（来源文字行）高度占比
    'coverArea',    // 封面区高度/flex 占比
    'lyricArea',    // 歌词区高度/flex 占比
    'titleArea',    // 歌名区高度占比
    'controlArea',  // 控制栏区高度占比
  ];
  // ---- 播放页横屏双轴占比（x: 封面列/歌词列宽度；y: 路径/中部/底部，同段同高对齐） ----
  static const playerLandXKeys = <String>[
    'landXCover',   // 封面宽度占比
    'landXLyric',   // 歌词宽度占比（含左右侧栏）
  ];
  static const playerLandYKeys = <String>[
    'landYPath',    // 路径行高度占比
    'landYMid',     // 中部高度占比（封面+歌词同高对齐）
    'landYBottom',  // 底部高度占比（歌名块+控制栏同高对齐）
  ];
  /// 全部区域 key（竖屏 5 + 横屏 x2 + 横屏 y3），load/reset 用。
  static List<String> get playerAllAreaKeys =>
      <String>[...playerAreaKeys, ...playerLandXKeys, ...playerLandYKeys];
  static const _kPlayerAreaPrefix = 'player_area_';
  static const _kPlayerAreaLandYMigrated = 'player_area_land_y_migrated_431';
  // ---- EQ / 封面样式 ----
  static const _kEqPreset = 'eq_preset';
  static const _kEqCustom = 'eq_custom';
  static const _kCoverStyle = 'cover_style';
  /// 歌词默认色（"跟随默认"/从未设置时使用；避免 0 值在浅色主题被当成黑色）。
  /// [xmusic] 2026-09-27 修复：未设置或选"跟随默认"时当前走 onSurface（浅色=黑）。
  static const int lyricActiveDefault = 0xfffdd475; // 暖黄（当前行）
  static const int lyricPastDefault = 0xffdddddd;   // 浅灰（已唱）
  static const int lyricFutureDefault = 0xff00ff88; // 亮绿（未唱）
  // ---- 歌词描边 [xmusic v0.4.478] ----
  static const bool lyricStrokeEnabledDefault = true;
  static const int lyricStrokeColorDefault = 0; // 0=跟随明暗主题自动
  static const double lyricStrokeAlphaDefault = 0.28; // 深浅（描边不透明度）
  static const double lyricStrokeWidthDefault = 1.0; // 粗细（描边偏移半径 px）
  static const double minLyricStrokeAlpha = 0.0;
  static const double maxLyricStrokeAlpha = 1.0;
  static const double minLyricStrokeWidth = 0.0;
  static const double maxLyricStrokeWidth = 3.0;

  late final SharedPreferences _prefs;

  String serverUrl = '';
  String username = '';
  String salt = '';
  String token = '';
  String externalApiUrl = '';
  /// [xmusic v0.4.469] 外部API地址历史：内置 gdstudio + 用户新增；搜索时并发汇总。
  List<String> externalApiUrls = [];
  final Set<String> _disabledExternalApiUrls = <String>{};
  String webdavUrl = '';
  String webdavUser = '';
  String webdavPass = '';
  String webdavPath = '';
  String webdavName = '';
  double _lyricScalePortrait = defaultLyricScalePortrait;
  double _lyricScaleLandscape = defaultLyricScaleLandscape;
  int _bgColor = 0;
  bool _coverColorBg = true;
  int _lyricActive = lyricActiveDefault;
  int _lyricPast = lyricPastDefault;
  int _lyricFuture = lyricFutureDefault;
  bool _lyricStrokeEnabled = lyricStrokeEnabledDefault;
  int _lyricStrokeColor = lyricStrokeColorDefault;
  double _lyricStrokeAlpha = lyricStrokeAlphaDefault;
  double _lyricStrokeWidth = lyricStrokeWidthDefault;
  bool _autoPlay = true;
  bool _filterOld = true;
  Set<String> _blacklist = {};
  bool _syncNas = false;
  int _blacklistRev = 0;
  int get blacklistRev => _blacklistRev;
  int _oldYear = 1995;
  bool _navHintDismissed = false;
  /// 未配置 Navidrome 时的"前往配置"提醒是否已勾选"下次不再提醒"。
  bool get navHintDismissed => _navHintDismissed;
  // ---- 睡前模式 ----
  bool _sleepEnabled = false;
  int _sleepMinutes = 30;
  bool _sleepFade = true;
  /// 车机横屏底部避让高度（dp）：迪友桌面自绘导航条不进入 WindowInsets，
  /// 需要在设置里按实机调整，默认 64dp（固化基线）。
  double _carBottomInset = defaultCarBottomInset;
  double get carBottomInset => _carBottomInset;
  static const double minCarBottomInset = 0.0;
  static const double maxCarBottomInset = 120.0;
  Future<void> setCarBottomInset(double v) async {
    _carBottomInset = v.clamp(minCarBottomInset, maxCarBottomInset);
    await _prefs.setDouble(_kCarBottomInset, _carBottomInset);
    notifyListeners();
  }
  /// 车机横屏顶部避让（dp）：迪友桌面顶部状态条是自绘悬浮层，不进 WindowInsets。
  /// 默认 30dp（固化基线）；若顶部内容被状态条盖住，在设置里按实机调大。
  double _carTopInset = defaultCarTopInset;
  double get carTopInset => _carTopInset;
  static const double minCarTopInset = 0.0;
  static const double maxCarTopInset = 120.0;
  Future<void> setCarTopInset(double v) async {
    _carTopInset = v.clamp(minCarTopInset, maxCarTopInset);
    await _prefs.setDouble(_kCarTopInset, _carTopInset);
    notifyListeners();
  }
  /// TV 模式（遥控器操作）开关。开启后：
  /// 1) 顶部/底部避让改为电视过扫描安全区，不再套用「车机迪友桌面」避让；
  /// 2) 列表项与按钮获得焦点边框，方向键可导航、OK/确认键激活；
  /// 3) 支持遥控器媒体键（播放/暂停/上一曲/下一曲）。
  bool _tvMode = false;
  bool get tvMode => _tvMode;
  Future<void> setTvMode(bool v) async {
    if (v == _tvMode) return;
    _tvMode = v;
    await _prefs.setBool(_kTvMode, v);
    notifyListeners();
  }
  // ---- v0.4.433 固化基线（用户导出值 = 软件默认，滑块 1.00× = 此值） ----
  static const double defaultCoverScale = 1.2;
  static const double defaultLyricFontScale = 0.9119999999999999;
  static const double defaultLyricLineScale = 0.9017741935483872;
  static const double defaultControlGapScale = 1.8704301075268819;
  static const double defaultMarginScale = 0.33;
  static const double defaultTopPad = 32.0;
  static const double defaultBottomPad = 27.251612903225805;
  static const double defaultTopPadLand = 1.7720430107526883;
  static const double defaultBottomPadLand = 81.60000000000001;
  static const double defaultLyricScalePortrait = 1.1;
  static const double defaultLyricScaleLandscape = 1.2999999999999994;
  static const double defaultHomeCardScale = 0.9;
  static const double defaultHomeTitleFont = 0.7;
  static const double defaultCarBottomInset = 64.0;
  static const double defaultCarTopInset = 30.0;
  static const double defaultNavBarHeightScale = 1.0;
  static const double defaultNavBarTextScale = 1.0;
  static const String defaultCoverStyle = 'iphone';
  // ---- 播放页布局参数 ----
  static const double minPlayerScale = 0.5;
  static const double maxPlayerScale = 2.0;
  /// [xmusic] 歌词字号独立范围：放宽 0.2~4.0x（原 0.5~2.0 限制解除）。
  static const double minLyricFontScale = 0.2;
  static const double maxLyricFontScale = 4.0;
  double _playerCoverScale = defaultCoverScale;
  double get playerCoverScale => _playerCoverScale;
  double _playerLyricFontScale = defaultLyricFontScale;
  double get playerLyricFontScale => _playerLyricFontScale;
  double _playerLyricLineScale = defaultLyricLineScale;
  double get playerLyricLineScale => _playerLyricLineScale;
  double _playerControlGapScale = defaultControlGapScale;
  double get playerControlGapScale => _playerControlGapScale;
  double _playerIconScale = 1.0;
  double get playerIconScale => _playerIconScale;
  double _playerMarginScale = defaultMarginScale;
  double get playerMarginScale => _playerMarginScale;
  double _playerTopPad = defaultTopPad;
  double get playerTopPad => _playerTopPad;
  double _playerBottomPad = defaultBottomPad;
  double get playerBottomPad => _playerBottomPad;
  double _playerTopPadLand = defaultTopPadLand;
  double get playerTopPadLand => _playerTopPadLand;
  double _playerBottomPadLand = defaultBottomPadLand;
  double get playerBottomPadLand => _playerBottomPadLand;
  Future<void> setPlayerCoverScale(double v) async {
    _playerCoverScale = v.clamp(minPlayerScale, maxPlayerScale);
    await _prefs.setDouble(_kPlayerCoverScale, _playerCoverScale);
    notifyListeners();
  }
  Future<void> setPlayerLyricFontScale(double v) async {
    _playerLyricFontScale = v.clamp(minLyricFontScale, maxLyricFontScale);
    await _prefs.setDouble(_kPlayerLyricFontScale, _playerLyricFontScale);
    notifyListeners();
  }
  Future<void> setPlayerLyricLineScale(double v) async {
    _playerLyricLineScale = v.clamp(minPlayerScale, maxPlayerScale);
    await _prefs.setDouble(_kPlayerLyricLineScale, _playerLyricLineScale);
    notifyListeners();
  }
  Future<void> setPlayerControlGapScale(double v) async {
    _playerControlGapScale = v.clamp(0.5, 3.0);
    await _prefs.setDouble(_kPlayerControlGapScale, _playerControlGapScale);
    notifyListeners();
  }
  Future<void> setPlayerIconScale(double v) async {
    _playerIconScale = v.clamp(0.5, 2.0);
    await _prefs.setDouble(_kPlayerIconScale, _playerIconScale);
    notifyListeners();
  }
  Future<void> setPlayerMarginScale(double v) async {
    _playerMarginScale = v.clamp(0.0, 3.0);
    await _prefs.setDouble(_kPlayerMarginScale, _playerMarginScale);
    notifyListeners();
  }
  Future<void> setPlayerTopPad(double v) async {
    _playerTopPad = v.clamp(-40.0, 120.0);
    await _prefs.setDouble(_kPlayerTopPad, _playerTopPad);
    notifyListeners();
  }
  Future<void> setPlayerBottomPad(double v) async {
    _playerBottomPad = v.clamp(-40.0, 120.0);
    await _prefs.setDouble(_kPlayerBottomPad, _playerBottomPad);
    notifyListeners();
  }
  Future<void> setPlayerTopPadLand(double v) async {
    _playerTopPadLand = v.clamp(-40.0, 120.0);
    await _prefs.setDouble(_kPlayerTopPadLand, _playerTopPadLand);
    notifyListeners();
  }
  Future<void> setPlayerBottomPadLand(double v) async {
    _playerBottomPadLand = v.clamp(-40.0, 120.0);
    await _prefs.setDouble(_kPlayerBottomPadLand, _playerBottomPadLand);
    notifyListeners();
  }
  // ---- 播放页高级细分参数：统一 Map 存储（默认 = 固化基线） ----
  final Map<String, double> _playerAdv = {};
  /// adv 基线默认值（v0.4.433 固化用户导出值）：滑块显示 value/基线，1.00x 即此值。
  static const Map<String, double> playerAdvDefaults = {
    'titleFont': 1.0043548387096775,
    'artistFont': 1.0759354838709678,
    'titleGap': 1.002,
    'cornerIcon': 0.948,
    'cornerGap': 0.7353870967741936,
    'controlIcon': 1.066935483870968,
    'sideIcon': 0.7830000000000001,
    'sideGap': 2.0250000000000004,
    'lyricMargin': 0.5612903225806453,
    'seekGap': 0.43200000000000005,
    'queueTitleFont': 0.624,
    'queueArtistFont': 0.7636451612903226,
  };
  double playerAdvDefault(String key) => playerAdvDefaults[key] ?? 1.0;
  double playerAdv(String key) => _playerAdv[key] ?? playerAdvDefault(key);
  Future<void> setPlayerAdv(String key, double v) async {
    final val = v.clamp(0.3, 3.0);
    _playerAdv[key] = val;
    await _prefs.setDouble(_kPlayerAdvPrefix + key, val);
    notifyListeners();
  }
  // ---- 区域占比 Map（权重，归一化后 5 区总和恒为 100%，此消彼长） ----
  final Map<String, double> _playerArea = {};
  // 各键默认权重（未存档时生效）：v0.4.433 固化用户导出基线。
  // 权重仅在归一化时有意义（组内总和恒 100%）。
  static const Map<String, double> _playerAreaDefaults = {
    'pathArea': 0.7013036278789703,
    'coverArea': 1.0531937908988676,
    'lyricArea': 1.840054794520548,
    'titleArea': 1.404,
    'controlArea': 2.0227397260273974,
    'landXCover': 0.744279442311104,
    'landXLyric': 0.846390168970814,
    'landYPath': 0.36861664943932426,
    'landYMid': 1.5990588670399484,
    'landYBottom': 0.9017384165269535,
  };
  static double _areaDefault(String key) => _playerAreaDefaults[key] ?? 1.0;
  double playerAreaRaw(String key) => _playerArea[key] ?? _areaDefault(key);
  double get _playerAreaTotal {
    double t = 0;
    for (final k in playerAreaKeys) {
      t += (_playerArea[k] ?? _areaDefault(k));
    }
    return t <= 0 ? playerAreaKeys.length.toDouble() : t;
  }
  /// 归一化倍率：默认各 1.00x；某区调大，其余区自动变小（占比总和恒为 100%）。
  double playerArea(String key) =>
      playerAreaRaw(key) / _playerAreaTotal * playerAreaKeys.length;
  /// 该区百分比（5 区之和恒为 100%）。
  double playerAreaPct(String key) => playerAreaRaw(key) / _playerAreaTotal * 100.0;
  /// 该区默认百分比（基线权重归一化），滑块 1.00x 基线用。
  double playerAreaDefaultPct(String key) {
    double t = 0;
    for (final k in playerAreaKeys) {
      t += _areaDefault(k);
    }
    if (t <= 0) t = playerAreaKeys.length.toDouble();
    return _areaDefault(key) / t * 100.0;
  }
  /// 分组内默认百分比（基线权重归一化），滑块 1.00x 基线用。
  double groupDefaultPct(List<String> keys, String key) {
    double t = 0;
    for (final k in keys) {
      t += _areaDefault(k);
    }
    if (t <= 0) t = keys.length.toDouble();
    return _areaDefault(key) / t * 100.0;
  }
  /// 设置某区占比百分比（2%~80%）：其余区按当前权重比例自动缩小（此消彼长）。
  Future<void> setPlayerAreaPct(String key, double pct) async {
    final p = (pct / 100.0).clamp(0.02, 0.80);
    double others = 0;
    for (final k in playerAreaKeys) {
      if (k != key) others += (_playerArea[k] ?? _areaDefault(k));
    }
    if (others <= 0) others = playerAreaKeys.length - 1.0;
    final val = (p * others / (1 - p)).clamp(0.05, 30.0);
    _playerArea[key] = val;
    await _prefs.setDouble(_kPlayerAreaPrefix + key, val);
    notifyListeners();
  }
  /// 分组内百分比（组内权重归一，总和恒 100%）。横屏 x/y 轴用。
  double groupPct(List<String> keys, String key) {
    double t = 0;
    for (final k in keys) {
      t += (_playerArea[k] ?? _areaDefault(k));
    }
    if (t <= 0) t = keys.length.toDouble();
    return (_playerArea[key] ?? _areaDefault(key)) / t * 100.0;
  }
  /// 设置分组内某项百分比（2%~92%）：其余项按权重比例自动缩小（此消彼长）。
  Future<void> setGroupPct(List<String> keys, String key, double pct) async {
    final p = (pct / 100.0).clamp(0.02, 0.92);
    double others = 0;
    for (final k in keys) {
      if (k != key) others += (_playerArea[k] ?? _areaDefault(k));
    }
    if (others <= 0) others = keys.length - 1.0;
    final val = (p * others / (1 - p)).clamp(0.05, 30.0);
    _playerArea[key] = val;
    await _prefs.setDouble(_kPlayerAreaPrefix + key, val);
    notifyListeners();
  }
  // ---- 均衡器（EQ） ----
  /// 'off'/'flat'/'bass'/'vocal'/'stereo'/'pop'/'rock'/'classical'/'jazz'/'electronic'/'custom'
  String _eqPreset = 'off';
  List<double> _eqCustomGains = [0, 0, 0, 0, 0];
  String get eqPreset => _eqPreset;
  List<double> get eqCustomGains => _eqCustomGains;
  Future<void> _applyEq() =>
      applyEqualizer(preset: _eqPreset, customGains: _eqCustomGains);
  Future<void> setEqPreset(String v) async {
    _eqPreset = v;
    await _prefs.setString(_kEqPreset, v);
    await _applyEq();
    notifyListeners();
  }
  /// 拖自定义段滑块：自动切到 custom 预设并即时应用。
  Future<void> setEqCustomGain(int index, double v) async {
    _eqCustomGains[index] = v.clamp(-15.0, 15.0);
    _eqPreset = 'custom';
    await _prefs.setString(_kEqCustom, _eqCustomGains.join(','));
    await _prefs.setString(_kEqPreset, 'custom');
    await _applyEq();
    notifyListeners();
  }
  // ---- 封面样式：iphone / discStatic 静态唱片 / discSpin 动态唱片 ----
  String _coverStyle = defaultCoverStyle;
  String get coverStyle => _coverStyle;
  Future<void> setCoverStyle(String v) async {
    _coverStyle = v;
    await _prefs.setString(_kCoverStyle, v);
    notifyListeners();
  }

  // ---- 首页 UI：卡片图片大小 / 标题字号 ----
  double _homeCardScale = defaultHomeCardScale;
  double _homeTitleFont = defaultHomeTitleFont;
  double get homeCardScale => _homeCardScale;
  double get homeTitleFont => _homeTitleFont;
  Future<void> setHomeCardScale(double v) async {
    _homeCardScale = v.clamp(0.6, 1.8);
    await _prefs.setDouble('home_card_scale', _homeCardScale);
    notifyListeners();
  }

  Future<void> setHomeTitleFont(double v) async {
    _homeTitleFont = v.clamp(0.6, 2.0);
    await _prefs.setDouble('home_title_font', _homeTitleFont);
    notifyListeners();
  }

  // ---- 底部导航栏缩放 ----
  double _navBarHeightScale = defaultNavBarHeightScale;
  double _navBarTextScale = defaultNavBarTextScale;
  double get navBarHeightScale => _navBarHeightScale;
  double get navBarTextScale => _navBarTextScale;
  Future<void> setNavBarHeightScale(double v) async {
    _navBarHeightScale = v.clamp(0.5, 2.0);
    await _prefs.setDouble('nav_bar_height_scale', _navBarHeightScale);
    notifyListeners();
  }

  Future<void> setNavBarTextScale(double v) async {
    _navBarTextScale = v.clamp(0.5, 2.0);
    await _prefs.setDouble('nav_bar_text_scale', _navBarTextScale);
    notifyListeners();
  }

  /// 播放页布局是否仍全部为中性默认（用于面板显示"恢复默认"状态）。
  bool get playerLayoutIsDefault =>
      _playerCoverScale == defaultCoverScale && _playerLyricFontScale == defaultLyricFontScale &&
      _playerLyricLineScale == defaultLyricLineScale && _playerControlGapScale == defaultControlGapScale &&
      _playerMarginScale == defaultMarginScale &&
      _playerTopPad == defaultTopPad && _playerBottomPad == defaultBottomPad &&
      _playerTopPadLand == defaultTopPadLand && _playerBottomPadLand == defaultBottomPadLand &&
      playerAdvKeys.every((k) => playerAdv(k) == playerAdvDefault(k)) &&
      playerAllAreaKeys.every((k) => playerAreaRaw(k) == _areaDefault(k));

  /// 导出全部用户可调设置为 JSON（用于把当前调好的值设为软件默认值）。
  String exportSettingsJson() {
    final adv = <String, double>{
      for (final k in playerAdvKeys) k: playerAdv(k),
    };
    final area = <String, double>{
      for (final k in playerAllAreaKeys) k: playerAreaRaw(k),
    };
    final m = <String, dynamic>{
      'adv': adv,
      'area': area,
      'playerCoverScale': playerCoverScale,
      'playerLyricFontScale': playerLyricFontScale,
      'playerLyricLineScale': playerLyricLineScale,
      'playerControlGapScale': playerControlGapScale,
      'playerMarginScale': playerMarginScale,
      'playerTopPad': playerTopPad,
      'playerBottomPad': playerBottomPad,
      'playerTopPadLand': playerTopPadLand,
      'playerBottomPadLand': playerBottomPadLand,
      'lyricScalePortrait': lyricScaleFor(false),
      'lyricScaleLandscape': lyricScaleFor(true),
      'eqPreset': eqPreset,
      'eqCustomGains': eqCustomGains,
      'coverStyle': coverStyle,
      'homeTitleFont': homeTitleFont,
      'homeCardScale': homeCardScale,
      'listTextScale': listTextScale,
      'tvMode': tvMode,
      'carBottomInset': carBottomInset,
      'carTopInset': carTopInset,
    };
    return const JsonEncoder.withIndent('  ').convert(m);
  }

  Future<void> resetPlayerLayout() async {
    _playerCoverScale = defaultCoverScale; _playerLyricFontScale = defaultLyricFontScale;
    _playerLyricLineScale = defaultLyricLineScale; _playerControlGapScale = defaultControlGapScale;
    _playerIconScale = 1.0; _playerMarginScale = defaultMarginScale;
    _playerTopPad = defaultTopPad; _playerBottomPad = defaultBottomPad;
    _playerTopPadLand = defaultTopPadLand; _playerBottomPadLand = defaultBottomPadLand;
    await _prefs.remove(_kPlayerCoverScale);
    await _prefs.remove(_kPlayerLyricFontScale);
    await _prefs.remove(_kPlayerLyricLineScale);
    await _prefs.remove(_kPlayerControlGapScale);
    await _prefs.remove(_kPlayerIconScale);
    await _prefs.remove(_kPlayerMarginScale);
    await _prefs.remove(_kPlayerTopPad);
    await _prefs.remove(_kPlayerBottomPad);
    await _prefs.remove(_kPlayerTopPadLand);
    await _prefs.remove(_kPlayerBottomPadLand);
    for (final k in playerAdvKeys) {
      _playerAdv.remove(k);
      await _prefs.remove(_kPlayerAdvPrefix + k);
    }
    for (final k in playerAllAreaKeys) {
      _playerArea.remove(k);
      await _prefs.remove(_kPlayerAreaPrefix + k);
    }
    notifyListeners();
  }
  /// 排行榜/歌单列表文字大小：车机全局 1.5x 缩放会把双行列表撑到一屏只剩 2 首，
  /// 列表页单独用这个缩放（默认 1.0），在设置里可调。
  double _listTextScale = 1.0;
  double get listTextScale => _listTextScale;
  static const double minListTextScale = 0.8;
  static const double maxListTextScale = 1.4;
  Future<void> setListTextScale(double v) async {
    _listTextScale = v.clamp(minListTextScale, maxListTextScale);
    await _prefs.setDouble(_kListTextScale, _listTextScale);
    notifyListeners();
  }

  bool get sleepEnabled => _sleepEnabled;
  int get sleepMinutes => _sleepMinutes;
  bool get sleepFade => _sleepFade;
  Future<void> setSleepEnabled(bool v) async {
    _sleepEnabled = v;
    await _prefs.setBool(_kSleepEnabled, v);
    notifyListeners();
  }
  Future<void> setSleepMinutes(int v) async {
    _sleepMinutes = v.clamp(10, 90);
    await _prefs.setInt(_kSleepMinutes, _sleepMinutes);
    notifyListeners();
  }
  Future<void> setSleepFade(bool v) async {
    _sleepFade = v;
    await _prefs.setBool(_kSleepFade, v);
    notifyListeners();
  }
  String downloadPath = '';
  String qqCookie = '';
  /// 导入的 QQ 歌单列表（id + 歌单名），音乐库"导入歌单"门类使用。
  List<Map<String, String>> importedQqPlaylists = [];
  AppThemeMode _themeMode = AppThemeMode.system;

  double get lyricScale => _lyricScalePortrait;
  double lyricScaleFor(bool land) => land ? _lyricScaleLandscape : _lyricScalePortrait;
  int get bgColor => _bgColor;
  bool get coverColorBg => _coverColorBg;
  int get lyricActive => _lyricActive;
  int get lyricPast => _lyricPast;
  int get lyricFuture => _lyricFuture;
  bool get lyricStrokeEnabled => _lyricStrokeEnabled;
  int get lyricStrokeColor => _lyricStrokeColor;
  double get lyricStrokeAlpha => _lyricStrokeAlpha;
  double get lyricStrokeWidth => _lyricStrokeWidth;
  bool get autoPlay => _autoPlay;
  bool get filterOld => _filterOld;
  int get oldYear => _oldYear;
  AppThemeMode get themeMode => _themeMode;
  bool get canIncreaseLyric => _lyricScalePortrait < maxScale - 1e-9;
  bool get canDecreaseLyric => _lyricScalePortrait > minScale + 1e-9;
  bool canIncreaseLyricFor(bool land) => (land ? _lyricScaleLandscape : _lyricScalePortrait) < maxScale - 1e-9;
  bool canDecreaseLyricFor(bool land) => (land ? _lyricScaleLandscape : _lyricScalePortrait) > minScale + 1e-9;
  bool get webdavConfigured => webdavUrl.trim().isNotEmpty;
  bool get syncNas => _syncNas;
  Future<void> setSyncNas(bool v) async {
    _syncNas = v;
    await _prefs.setBool(_kSyncNas, v);
    notifyListeners();
  }

  Future<void> setNavHintDismissed(bool v) async {
    _navHintDismissed = v;
    await _prefs.setBool(_kNavHintDismissed, v);
    notifyListeners();
  }

  bool get hasLogin =>
      serverUrl.isNotEmpty && username.isNotEmpty &&
      salt.isNotEmpty && token.isNotEmpty;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    serverUrl = _prefs.getString(_kUrl) ?? '';
    username = _prefs.getString(_kUser) ?? '';
    salt = _prefs.getString(_kSalt) ?? '';
    token = _prefs.getString(_kToken) ?? '';
    externalApiUrls = List<String>.from(_prefs.getStringList(_kExternalList) ?? const <String>[]);
    _disabledExternalApiUrls
      ..clear()
      ..addAll(_prefs.getStringList(_kExternalDisabled) ?? const <String>[]);
    final legacyExternal = _prefs.getString(_kExternal) ?? '';
    if (legacyExternal.isNotEmpty && !externalApiUrls.contains(legacyExternal)) {
      externalApiUrls.add(legacyExternal);
      await _prefs.setStringList(_kExternalList, externalApiUrls);
    }
    _syncExternalApiPrimary();
    webdavUrl = _prefs.getString(_kDavUrl) ?? '';
    webdavUser = _prefs.getString(_kDavUser) ?? '';
    webdavPass = _prefs.getString(_kDavPass) ?? '';
    webdavPath = _prefs.getString(_kDavPath) ?? '';
    webdavName = _prefs.getString(_kDavName) ?? '';
    _lyricScalePortrait = (_prefs.getDouble(_kScaleP) ?? _prefs.getDouble(_kScale) ?? defaultLyricScalePortrait).clamp(minScale, maxScale);
    _lyricScaleLandscape = (_prefs.getDouble(_kScaleL) ?? defaultLyricScaleLandscape).clamp(minScale, maxScale);
    _themeMode = AppThemeMode.values[_prefs.getInt(_kTheme) ?? 0];
    _bgColor = _prefs.getInt(_kBgColor) ?? 0;
    _coverColorBg = true; // 用户明确要求封面透出，忽略旧 prefs 的 false
    _lyricActive = _prefs.getInt(_kLyricActive) ?? lyricActiveDefault;
    _lyricPast = _prefs.getInt(_kLyricPast) ?? lyricPastDefault;
    _lyricFuture = _prefs.getInt(_kLyricFuture) ?? lyricFutureDefault;
    _lyricStrokeEnabled = _prefs.getBool(_kLyricStrokeEnabled) ?? lyricStrokeEnabledDefault;
    _lyricStrokeColor = _prefs.getInt(_kLyricStrokeColor) ?? lyricStrokeColorDefault;
    _lyricStrokeAlpha = (_prefs.getDouble(_kLyricStrokeAlpha) ?? lyricStrokeAlphaDefault)
        .clamp(minLyricStrokeAlpha, maxLyricStrokeAlpha);
    _lyricStrokeWidth = (_prefs.getDouble(_kLyricStrokeWidth) ?? lyricStrokeWidthDefault)
        .clamp(minLyricStrokeWidth, maxLyricStrokeWidth);
    _autoPlay = _prefs.getBool(_kAutoPlay) ?? true;
    _filterOld = _prefs.getBool(_kFilterOld) ?? true;
    _oldYear = _prefs.getInt(_kOldYear) ?? 1995;
    _blacklist = (_prefs.getStringList(_kBlacklist) ?? const []).toSet();
    _syncNas = _prefs.getBool(_kSyncNas) ?? false;
    _navHintDismissed = _prefs.getBool(_kNavHintDismissed) ?? false;
    _sleepEnabled = _prefs.getBool(_kSleepEnabled) ?? false;
    _sleepMinutes = (_prefs.getInt(_kSleepMinutes) ?? 30).clamp(10, 90);
    _sleepFade = _prefs.getBool(_kSleepFade) ?? true;
    _carBottomInset = (_prefs.getDouble(_kCarBottomInset) ?? defaultCarBottomInset)
        .clamp(minCarBottomInset, maxCarBottomInset);
    _listTextScale = (_prefs.getDouble(_kListTextScale) ?? 1.0)
        .clamp(minListTextScale, maxListTextScale);
    _carTopInset = (_prefs.getDouble(_kCarTopInset) ?? defaultCarTopInset)
        .clamp(minCarTopInset, maxCarTopInset);
    _tvMode = _prefs.getBool(_kTvMode) ?? false;
    _playerCoverScale = (_prefs.getDouble(_kPlayerCoverScale) ?? defaultCoverScale).clamp(minPlayerScale, maxPlayerScale);
    _playerLyricFontScale = (_prefs.getDouble(_kPlayerLyricFontScale) ?? defaultLyricFontScale).clamp(minLyricFontScale, maxLyricFontScale);
    _playerLyricLineScale = (_prefs.getDouble(_kPlayerLyricLineScale) ?? defaultLyricLineScale).clamp(minPlayerScale, maxPlayerScale);
    _playerControlGapScale = (_prefs.getDouble(_kPlayerControlGapScale) ?? defaultControlGapScale).clamp(0.5, 3.0);
    _playerIconScale = (_prefs.getDouble(_kPlayerIconScale) ?? 1.0).clamp(0.5, 2.0);
    _playerMarginScale = (_prefs.getDouble(_kPlayerMarginScale) ?? defaultMarginScale).clamp(0.0, 3.0);
    _playerTopPad = (_prefs.getDouble(_kPlayerTopPad) ?? defaultTopPad).clamp(-40.0, 120.0);
    _playerBottomPad = (_prefs.getDouble(_kPlayerBottomPad) ?? defaultBottomPad).clamp(-40.0, 120.0);
    _playerTopPadLand = (_prefs.getDouble(_kPlayerTopPadLand) ?? defaultTopPadLand).clamp(-40.0, 120.0);
    _playerBottomPadLand = (_prefs.getDouble(_kPlayerBottomPadLand) ?? defaultBottomPadLand).clamp(-40.0, 120.0);
    for (final k in playerAdvKeys) {
      final v = _prefs.getDouble(_kPlayerAdvPrefix + k);
      if (v != null) _playerAdv[k] = v.clamp(0.3, 3.0);
    }
    for (final k in playerAllAreaKeys) {
      final v = _prefs.getDouble(_kPlayerAreaPrefix + k);
      if (v != null) _playerArea[k] = v.clamp(0.05, 30.0);
    }
    // 一次性迁移（v0.4.431）：横屏 y 轴默认权重由均分改为 路径10%/中部62%/底部28%，
    // 清掉旧均分语义下的 y 轴存档让新默认立即生效（x 列宽/竖屏各区存档保留）。
    if (_prefs.getBool(_kPlayerAreaLandYMigrated) != true) {
      for (final k in playerLandYKeys) {
        _playerArea.remove(k);
        await _prefs.remove(_kPlayerAreaPrefix + k);
      }
      await _prefs.setBool(_kPlayerAreaLandYMigrated, true);
    }
    // EQ / 封面样式恢复
    _eqPreset = _prefs.getString(_kEqPreset) ?? 'off';
    _eqCustomGains = (_prefs.getString(_kEqCustom) ?? '')
        .split(',')
        .map((e) => double.tryParse(e.trim()) ?? 0.0)
        .toList();
    while (_eqCustomGains.length < 5) {
      _eqCustomGains.add(0.0);
    }
    final _cs = _prefs.getString(_kCoverStyle) ?? defaultCoverStyle;
    // [xmusic v0.4.481] 旧封面样式值归一化：classic→iPhone，vinyl→动态唱片
    _coverStyle = _cs == 'classic' ? 'iphone' : (_cs == 'vinyl' ? 'discSpin' : _cs);
    _homeCardScale = _prefs.getDouble('home_card_scale') ?? defaultHomeCardScale;
    _homeTitleFont = _prefs.getDouble('home_title_font') ?? defaultHomeTitleFont;
    _navBarHeightScale = _prefs.getDouble('nav_bar_height_scale') ?? defaultNavBarHeightScale;
    _navBarTextScale = _prefs.getDouble('nav_bar_text_scale') ?? defaultNavBarTextScale;
    unawaited(_applyEq());
    unawaited(syncBlacklistPull()); // 启动时从 NAS 拉取合并黑名单
    downloadPath = _prefs.getString(_kDownloadPath) ?? '';
    qqCookie = _prefs.getString(_kQqCookie) ?? '';
    importedQqPlaylists = (_prefs.getStringList(_kImportedQq) ?? const [])
        .map((e) {
      try {
        return (jsonDecode(e) as Map).cast<String, String>();
      } catch (_) {
        return <String, String>{};
      }
    }).where((e) => e.isNotEmpty).toList();
    notifyListeners();
  }

  /// 自诊断：返回 SharedPreferences 里 imported_qq_playlists 的原始字符串列表。
  List<String> debugImportedQqRaw() =>
      _prefs.getStringList(_kImportedQq) ?? const [];

  SubsonicClient buildClient() {
    return SubsonicClient(
      baseUrl: serverUrl,
      username: username,
      salt: salt,
      token: token,
    );
  }

  Future<void> saveLogin(SubsonicClient client) async {
    serverUrl = client.baseUrl.trim();
    username = client.username.trim();
    salt = client.salt;
    token = client.token;
    notifyListeners();
    await _prefs.setString(_kUrl, serverUrl);
    await _prefs.setString(_kUser, username);
    await _prefs.setString(_kSalt, salt);
    await _prefs.setString(_kToken, token);
  }

  /// 局域网推送接收端专用：直接写入登录四元组（salt+token 令牌对可跨设备复用）。
  Future<void> saveLoginRaw(String url, String user, String s, String t) async {
    serverUrl = url.trim();
    username = user.trim();
    salt = s;
    token = t;
    notifyListeners();
    await _prefs.setString(_kUrl, serverUrl);
    await _prefs.setString(_kUser, username);
    await _prefs.setString(_kSalt, salt);
    await _prefs.setString(_kToken, token);
  }

  Future<void> clearLogin() async {
    serverUrl = '';
    username = '';
    salt = '';
    token = '';
    notifyListeners();
    await _prefs.remove(_kUrl);
    await _prefs.remove(_kUser);
    await _prefs.remove(_kSalt);
    await _prefs.remove(_kToken);
  }

  /// QQ音乐 Cookie（设置里填写后解锁 QQ 榜单/播放）。
  Future<void> setQqCookie(String v) async {
    qqCookie = v.trim();
    notifyListeners();
    if (qqCookie.isEmpty) {
      await _prefs.remove(_kQqCookie);
    } else {
      await _prefs.setString(_kQqCookie, qqCookie);
    }
  }

  /// 添加导入的 QQ 歌单（同 id 去重并置顶）。
  Future<void> addImportedQqPlaylist(String id, String name,
      {String cover = ''}) async {
    importedQqPlaylists.removeWhere((e) => e['id'] == id);
    importedQqPlaylists.insert(0, {
      'id': id,
      'name': name,
      if (cover.isNotEmpty) 'cover': cover,
    });
    notifyListeners();
    await _prefs.setStringList(
        _kImportedQq, importedQqPlaylists.map((e) => jsonEncode(e)).toList());
    unawaited(syncBlacklistPush()); // 同步导入歌单到 NAS
  }

  /// 补写导入歌单的封面（旧版导入的数据无 cover 字段，进 ID 歌单页时懒加载回写）。
  Future<void> updateImportedQqCover(String id, {String? cover}) async {
    if (cover == null || cover.trim().isEmpty) return;
    final i = importedQqPlaylists.indexWhere((e) => e['id'] == id);
    if (i < 0) return;
    final old = importedQqPlaylists[i];
    if ((old['cover'] ?? '').toString() == cover.trim()) return;
    importedQqPlaylists[i] = {
      'id': id,
      'name': old['name'] ?? '',
      'cover': cover.trim(),
    };
    notifyListeners();
    await _prefs.setStringList(
        _kImportedQq, importedQqPlaylists.map((e) => jsonEncode(e)).toList());
    // 不主动 push NAS（批量补封面避免刷屏），下次同步时自动带上 cover。
  }

  /// 删除导入的 QQ 歌单。
  Future<void> removeImportedQqPlaylist(String id) async {
    importedQqPlaylists.removeWhere((e) => e['id'] == id);
    notifyListeners();
    await _prefs.setStringList(
        _kImportedQq, importedQqPlaylists.map((e) => jsonEncode(e)).toList());
    unawaited(syncBlacklistPush());
  }

  /// 重命名导入的 QQ 歌单（改本地名并同步 NAS）。
  Future<void> renameImportedQqPlaylist(String id, String name) async {
    final i = importedQqPlaylists.indexWhere((e) => e['id'] == id);
    if (i < 0) return;
    importedQqPlaylists[i] = {'id': id, 'name': name, if (importedQqPlaylists[i]['cover'] != null) 'cover': importedQqPlaylists[i]['cover']!};
    notifyListeners();
    await _prefs.setStringList(
        _kImportedQq, importedQqPlaylists.map((e) => jsonEncode(e)).toList());
    unawaited(syncBlacklistPush());
  }

  Future<void> setLyricScale(double v) async {
    v = v.clamp(minScale, maxScale);
    if ((v - _lyricScalePortrait).abs() < 0.01) return;
    _lyricScalePortrait = v;
    notifyListeners();
    await _prefs.setDouble(_kScale, v);
  }

  void increaseLyric() => setLyricScale(_lyricScalePortrait + scaleStep);
  void decreaseLyric() => setLyricScale(_lyricScalePortrait - scaleStep);

  Future<void> setLyricScaleFor(bool land, double v) async {
    v = v.clamp(minScale, maxScale);
    final cur = land ? _lyricScaleLandscape : _lyricScalePortrait;
    if ((v - cur).abs() < 0.01) return;
    if (land) { _lyricScaleLandscape = v; } else { _lyricScalePortrait = v; }
    notifyListeners();
    await _prefs.setDouble(land ? _kScaleL : _kScaleP, v);
  }

  void increaseLyricFor(bool land) => setLyricScaleFor(land, (land ? _lyricScaleLandscape : _lyricScalePortrait) + scaleStep);
  void decreaseLyricFor(bool land) => setLyricScaleFor(land, (land ? _lyricScaleLandscape : _lyricScalePortrait) - scaleStep);

  Future<void> setBgColor(int v) async {
    _bgColor = v;
    notifyListeners();
    await _prefs.setInt(_kBgColor, v);
  }

  Future<void> setCoverColorBg(bool v) async {
    _coverColorBg = v;
    notifyListeners();
    await _prefs.setBool(_kCoverColorBg, v);
  }

  Future<void> setLyricColors({int? active, int? past, int? future}) async {
    if (active != null) _lyricActive = active;
    if (past != null) _lyricPast = past;
    if (future != null) _lyricFuture = future;
    notifyListeners();
    await _prefs.setInt(_kLyricActive, _lyricActive);
    await _prefs.setInt(_kLyricPast, _lyricPast);
    await _prefs.setInt(_kLyricFuture, _lyricFuture);
  }

  Future<void> setLyricStroke({
    bool? enabled, int? color, double? alpha, double? width,
  }) async {
    if (enabled != null) _lyricStrokeEnabled = enabled;
    if (color != null) _lyricStrokeColor = color;
    if (alpha != null) _lyricStrokeAlpha = alpha.clamp(minLyricStrokeAlpha, maxLyricStrokeAlpha);
    if (width != null) _lyricStrokeWidth = width.clamp(minLyricStrokeWidth, maxLyricStrokeWidth);
    notifyListeners();
    await _prefs.setBool(_kLyricStrokeEnabled, _lyricStrokeEnabled);
    await _prefs.setInt(_kLyricStrokeColor, _lyricStrokeColor);
    await _prefs.setDouble(_kLyricStrokeAlpha, _lyricStrokeAlpha);
    await _prefs.setDouble(_kLyricStrokeWidth, _lyricStrokeWidth);
  }

  Future<void> setAutoPlay(bool v) async {
    _autoPlay = v;
    notifyListeners();
    await _prefs.setBool(_kAutoPlay, v);
  }

  Future<void> setDownloadPath(String v) async {
    final path = v.trim();
    if (path == downloadPath) return;
    downloadPath = path;
    notifyListeners();
    await _prefs.setString(_kDownloadPath, path);
  }

  /// 是否过滤老歌（默认开）：仅剔除能确认发行年份早于阈值的歌，年份缺失不误杀。
  Future<void> setFilterOld(bool v) async {
    _filterOld = v;
    notifyListeners();
    await _prefs.setBool(_kFilterOld, v);
  }

  Future<void> setOldYear(int v) async {
    _oldYear = v;
    notifyListeners();
    await _prefs.setInt(_kOldYear, v);
  }

  /// 歌曲是否属于老歌（被过滤）：年份能确认且早于阈值。
  bool isOld(Song s) => s.year != null && s.year! < _oldYear;

  /// 歌曲黑名单（不喜欢）：跨源按 "标题|歌手" 判重，加入后不再出现在排行榜/歌单/推荐。
  // 黑名单按歌手过滤：加入一首即屏蔽该歌手全部（解决热歌榜同歌手刷屏）
  static String _songKey(Song s) =>
      (s.artist.isNotEmpty ? s.artist : s.title).toLowerCase().trim();
  bool isBlacklisted(Song s) {
    final a = (s.artist.isNotEmpty ? s.artist : s.title).toLowerCase().trim();
    if (a.isEmpty) return false;
    // 部分匹配：榜单/歌单里的歌手可能带 feat、多歌手（如"檀健次、王心凌"），黑名单含其主歌手即滤
    return _blacklist.any((k) {
      final kk = k.toLowerCase().trim();
      if (kk.isEmpty) return false;
      return a == kk || a.contains(kk) || kk.contains(a);
    });
  }
  Future<void> addBlacklist(Song s) async {
    _blacklist.add(_songKey(s));
    _blacklistRev++;
    notifyListeners();
    await _prefs.setStringList(_kBlacklist, _blacklist.toList());
    unawaited(syncBlacklistPush());
  }
  Future<void> removeBlacklist(Song s) async {
    _blacklist.remove(_songKey(s));
    _blacklistRev++;
    notifyListeners();
    await _prefs.setStringList(_kBlacklist, _blacklist.toList());
    unawaited(syncBlacklistPush());
  }

  /// 黑名单条目（歌手/歌名），供设置界面查看
  List<String> get blacklistItems => _blacklist.toList();

  /// 按 key 删除黑名单条目
  Future<void> removeBlacklistKey(String key) async {
    _blacklist.remove(key);
    _blacklistRev++;
    notifyListeners();
    await _prefs.setStringList(_kBlacklist, _blacklist.toList());
    unawaited(syncBlacklistPush());
  }

  // ---- 黑名单 NAS(WebDAV) 同步：收藏在 Navidrome 服务器端自动互通，黑名单本机存储需云同步 ----
  String _nasUrl(String file) {
    final base = webdavUrl.replaceAll(RegExp(r'/+$'), '');
    final sub = (webdavPath.trim().isEmpty ? 'Music/xmusic' : webdavPath.trim())
        .replaceAll(RegExp(r'^/|/$'), '');
    return '$base/$sub/$file';
  }
  Map<String, String> _davHeaders() {
    final auth = base64Encode(utf8.encode('${webdavUser}:${webdavPass}'));
    return {
      'Authorization': 'Basic $auth',
      'Content-Type': 'application/json',
    };
  }

  /// NAS 专用 HTTP 客户端：强制 IPv4（DoH 阿里优先取 A 记录，系统 DNS 兜底），
  /// 绕过运营商 DNS 污染与 AAAA/IPv6 黑洞（2026-12-02 根因：AAAA 记录使
  /// 手机优先走不通的 IPv6 路径；关 NAS 的 v6 解析即通）。TLS/SNI 仍按原域名。
  http.Client? _nasCli;
  http.Client _nasClient() {
    _nasCli ??= IOClient(HttpClient()..connectionFactory = _connectIpv4);
    return _nasCli!;
  }

  static Future<ConnectionTask<Socket>> _connectIpv4(
      Uri url, String? proxyHost, int? proxyPort) async {
    InternetAddress? addr;
    try {
      final r = await http
          .get(Uri.parse(
              'https://dns.alidns.com/resolve?name=${url.host}&type=A'))
          .timeout(const Duration(seconds: 6));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      for (final a in ((j['Answer'] as List?) ?? const [])) {
        if ((a['type'] as num?)?.toInt() == 1) {
          final ip = InternetAddress.tryParse((a['data'] ?? '').toString());
          if (ip != null && ip.type == InternetAddressType.IPv4) {
            addr = ip;
            break;
          }
        }
      }
    } catch (_) {}
    if (addr == null) {
      try {
        final list = await InternetAddress.lookup(url.host,
            type: InternetAddressType.IPv4);
        if (list.isNotEmpty) addr = list.first;
      } catch (_) {}
    }
    if (addr == null) {
      throw SocketException('IPv4 解析失败：${url.host}（DoH 与系统 DNS 均无 A 记录）');
    }
    return Socket.startConnect(addr, url.port);
  }

  /// 上传黑名单 + 导入歌单到 NAS；返回 null=成功，否则为可展示的失败原因。
  Future<String?> syncBlacklistPush() async {
    if (!_syncNas) return '未开启"同步到 NAS"开关';
    if (!webdavConfigured) return '未配置 WebDAV 地址';
    try {
      final url = Uri.parse(_nasUrl('xmusic_blacklist.json'));
      // 尝试用 MKCOL 自动创建目录（失败忽略，PUT 仍会执行并返回真实错误）
      try {
        final dir = Uri.parse(_nasUrl(''));
        final mk = http.Request('MKCOL', dir);
        mk.headers['Authorization'] = _davHeaders()['Authorization']!;
        await _nasClient().send(mk).timeout(const Duration(seconds: 8));
      } catch (_) {}
      // 防覆盖：本地为空而远端非空时保留远端（本地数据丢失时不许把 NAS 备份抹成空）
      var blOut = _blacklist.toList();
      var plOut = importedQqPlaylists;
      try {
        final rr = await _nasClient()
            .get(url, headers: _davHeaders())
            .timeout(const Duration(seconds: 15));
        if (rr.statusCode == 200) {
          final d = jsonDecode(utf8.decode(rr.bodyBytes));
          if (d is List) {
            if (blOut.isEmpty) blOut = d.cast<String>().toList();
          } else if (d is Map) {
            final rbl =
                ((d['blacklist'] as List?) ?? const []).cast<String>().toList();
            final rpl = ((d['qqplaylists'] as List?) ?? const [])
                .cast<Map>()
                .map((m) => {
                      'id': (m['id'] ?? '').toString(),
                      'name': (m['name'] ?? '').toString(),
                      if (((m['cover'] ?? '') as String).isNotEmpty)
                        'cover': (m['cover'] ?? '').toString(),
                    })
                .toList();
            if (blOut.isEmpty && rbl.isNotEmpty) blOut = rbl;
            if (plOut.isEmpty && rpl.isNotEmpty) plOut = rpl;
          }
        }
      } catch (_) {}
      final resp = await _nasClient()
          .put(url, headers: _davHeaders(), body: jsonEncode({
            'blacklist': blOut,
            'qqplaylists': plOut,
          }))
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 300) return null;
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return 'NAS 拒绝访问(${resp.statusCode})：检查 WebDAV 账号密码';
      }
      if (resp.statusCode == 404 || resp.statusCode == 409) {
        return 'NAS 返回 ${resp.statusCode}：检查 WebDAV 地址路径和 Music/xmusic 目录';
      }
      return 'NAS 返回 ${resp.statusCode}';
    } catch (e) {
      return '连接失败：${e.runtimeType}（检查地址/端口/frpc 转发）';
    }
  }
  /// 从 NAS 拉取黑名单 + 导入歌单并合并（只增不删）。
  /// force=true 时无视「同步到 NAS」开关（手动恢复用）；
  /// 返回 null=成功，否则为可展示的失败原因。
  Future<String?> syncBlacklistPull({bool force = false}) async {
    if (!webdavConfigured) return force ? '未配置 WebDAV 地址' : null;
    if (!force && !_syncNas) return null;
    try {
      final resp = await _nasClient()
          .get(Uri.parse(_nasUrl('xmusic_blacklist.json')),
              headers: _davHeaders())
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return 'NAS 返回 ${resp.statusCode}';
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is List) {
        // 旧格式：只有黑名单
        final merged = {..._blacklist, ...decoded.cast<String>().toSet()};
        if (merged.length != _blacklist.length) {
          _blacklist = merged;
          await _prefs.setStringList(_kBlacklist, _blacklist.toList());
          notifyListeners();
        }
      } else if (decoded is Map) {
        final merged =
            {..._blacklist, ...((decoded['blacklist'] as List?) ?? const []).cast<String>().toSet()};
        if (merged.length != _blacklist.length) {
          _blacklist = merged;
          await _prefs.setStringList(_kBlacklist, _blacklist.toList());
          notifyListeners();
        }
        final remotePl = ((decoded['qqplaylists'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => {
                  'id': (m['id'] ?? '').toString(),
                  'name': (m['name'] ?? '').toString(),
                  if (((m['cover'] ?? '') as String).isNotEmpty)
                    'cover': (m['cover'] ?? '').toString(),
                })
            .toList();
        var plChanged = false;
        for (final rp in remotePl) {
          if (rp['id']!.isEmpty) continue;
          if (!importedQqPlaylists.any((e) => e['id'] == rp['id'])) {
            importedQqPlaylists.add(rp);
            plChanged = true;
          }
        }
        if (plChanged) {
          await _prefs.setStringList(_kImportedQq,
              importedQqPlaylists.map((e) => jsonEncode(e)).toList());
          notifyListeners();
        }
      }
      return null;
    } catch (e) {
      return '拉取失败：${e.runtimeType}（检查网络/DNS/NAS 地址）';
    }
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    await _prefs.setInt(_kTheme, mode.index);
  }

  /// [xmusic v0.4.469] 内置 gdstudio + 用户新增地址（去重；内置项不可删除）。
  List<String> get allExternalApiUrls {
    final all = <String>[ExternalApi.defaultAggregate];
    for (final u in externalApiUrls) {
      final v = u.trim();
      if (v.isNotEmpty && !all.contains(v)) all.add(v);
    }
    return all;
  }

  bool isExternalApiEnabled(String url) =>
      !_disabledExternalApiUrls.contains(url.trim());

  List<String> get activeExternalApiUrls {
    final all = allExternalApiUrls.where(isExternalApiEnabled).toList();
    return all.isEmpty ? <String>[ExternalApi.defaultAggregate] : all;
  }

  void _syncExternalApiPrimary() {
    final active = activeExternalApiUrls;
    final custom = active.where((u) => u != ExternalApi.defaultAggregate);
    externalApiUrl = (custom.isEmpty ? active : custom).first;
  }

  Future<void> addExternalApi(String url) async {
    final v = url.trim();
    if (v.isEmpty || v == ExternalApi.defaultAggregate || externalApiUrls.contains(v)) return;
    externalApiUrls.add(v);
    _disabledExternalApiUrls.remove(v);
    await _prefs.setStringList(_kExternalList, externalApiUrls);
    await _prefs.setStringList(_kExternalDisabled, _disabledExternalApiUrls.toList());
    _syncExternalApiPrimary();
    notifyListeners();
  }

  Future<void> removeExternalApi(String url) async {
    final v = url.trim();
    if (v == ExternalApi.defaultAggregate || !externalApiUrls.remove(v)) return;
    _disabledExternalApiUrls.remove(v);
    await _prefs.setStringList(_kExternalList, externalApiUrls);
    await _prefs.setStringList(_kExternalDisabled, _disabledExternalApiUrls.toList());
    _syncExternalApiPrimary();
    notifyListeners();
  }

  Future<void> toggleExternalApi(String url, bool enabled) async {
    final v = url.trim();
    if (!enabled && activeExternalApiUrls.length <= 1) return;
    if (enabled) {
      _disabledExternalApiUrls.remove(v);
    } else {
      _disabledExternalApiUrls.add(v);
    }
    await _prefs.setStringList(_kExternalDisabled, _disabledExternalApiUrls.toList());
    _syncExternalApiPrimary();
    notifyListeners();
  }

  /// 兼容旧调用：非空地址改为「新增」而非替换。
  Future<void> setExternalApiUrl(String url) async {
    final v = url.trim();
    if (v.isEmpty) {
      externalApiUrl = ExternalApi.defaultAggregate;
      notifyListeners();
      await _prefs.setString(_kExternal, externalApiUrl);
      return;
    }
    await addExternalApi(v);
  }

  Future<void> setWebdav(String url, String user, String pass, {String path = '', String name = ''}) async {
    webdavUrl = url.trim();
    webdavUser = user.trim();
    webdavPass = pass;
    webdavPath = path.trim();
    webdavName = name.trim();
    notifyListeners();
    await _prefs.setString(_kDavUrl, webdavUrl);
    await _prefs.setString(_kDavUser, webdavUser);
    await _prefs.setString(_kDavPass, webdavPass);
    await _prefs.setString(_kDavPath, webdavPath);
    await _prefs.setString(_kDavName, webdavName);
  }
}

/// 车机横屏底部避让统一计算。
/// 迪友桌面（com.dy.launcher）的底部导航条是应用自绘的悬浮容器
/// （manifest 声明 SYSTEM_ALERT_WINDOW，布局 navigation_bar_container_layout.xml），
/// 不进入系统 WindowInsets；且 xmusic 横屏启用了 immersiveSticky，
/// MediaQuery.padding.bottom 会被清零，所以不能只看 padding。
/// 取「系统 viewPadding.bottom」与「设置里的车机避让值」的较大者；
/// 手机 / 车机竖屏沿用系统 inset。
double carBottomInsetOf(BuildContext context, AppSettings settings) {
  final mq = MediaQuery.of(context);
  final isCarScreen = mq.size.shortestSide >= 480;
  final isLandscape = mq.size.width > mq.size.height;
  if (!isCarScreen || !isLandscape) return mq.padding.bottom;
  final sys = mq.viewPadding.bottom;
  return sys > settings.carBottomInset ? sys : settings.carBottomInset;
}

/// 电视过扫描安全区（TV safe area / overscan）：电视边缘约 5% 不显示内容，
/// 留出固定内边距避免画面被裁切。仅供 home_shell 左右 Padding 使用；
/// 顶/底避让改由 carTopInsetOf / carBottomInsetOf 统一走设置滑块值（v0.4.434+）。
double tvSafeInsetOf(BuildContext context) {
  return 48.0;
}

/// 车机横屏顶部避让统一计算。
/// 迪友桌面顶部状态条是自绘悬浮容器（status_bar_container_layout.xml，
/// layout_height=@dimen/dp_30），不进系统 WindowInsets，只能按实机调。
/// 原先 home_shell 写死 28dp 顶部 padding，叠加三个 tab 各自空 AppBar 的
/// 56dp 标题区（音乐库还有 48dp TabBar），形成一条没有内容的顶部空白。
/// 现在空标题区压到 0，顶部只取设置里的可调值（默认 0 = 不留白）；
/// 手机 / 车机竖屏保持原行为 0，由各自 Scaffold / AppBar 处理系统栏。
double carTopInsetOf(BuildContext context, AppSettings settings) {
  final mq = MediaQuery.of(context);
  final isCarScreen = mq.size.shortestSide >= 480;
  final isLandscape = mq.size.width > mq.size.height;
  if (!isCarScreen || !isLandscape) return 0.0;
  return settings.carTopInset;
}
