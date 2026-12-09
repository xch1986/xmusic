import 'dart:async';
import '../cover_glass.dart';
import '../toast.dart';
import 'home_shell.dart';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../lyrics.dart';
import '../player_controller.dart';
import '../settings.dart';
import '../subsonic.dart';
import '../widgets.dart';

import '../audio_handler.dart';

/// Full-screen player.
///
/// Portrait: cover -> current lyric line -> title -> seek bar -> controls.
/// Landscape: left = cover + controls, right = title + lyrics (car-friendly).
///
/// Colors come only from the app ColorScheme (system light/dark); nothing is
/// extracted from album art.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.settings, required this.controller});

  /// 路由名：用于播放页单例去重（popUntil 定位）。
  static const String routeName = 'playerPage';
  /// 当前栈中播放页实例数（>=1 说明已有一层，点歌不再重复 push）。
  static int _stackCount = 0;

  final AppSettings settings;
  final PlayerController controller;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

enum _OrientMode { auto, landscape, portrait }

class _PlayerPageState extends State<PlayerPage> {
  _OrientMode _orient = _OrientMode.auto;
  bool _advExpanded = true; // 播放页布局面板「精细调整」分组默认展开
  @override
  void initState() {
    super.initState();
    PlayerPage._stackCount++;
    // 显式允许所有四个方向（空列表在某些版本不生效/反而锁方向），跟随系统自动旋转
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    PlayerPage._stackCount--;
    // 离开播放页时还原系统方向（允许所有方向），避免把其他页面锁住
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  /// 三态循环：自动（跟随系统旋转）→ 强制横屏 → 强制竖屏 → 自动。
  /// 设备没开“自动旋转”时，也能用手动按钮切到想要的朝向。
  Future<void> _toggleRotation() async {
    final next =
        _OrientMode.values[(_orient.index + 1) % _OrientMode.values.length];
    await SystemChrome.setPreferredOrientations(switch (next) {
      _OrientMode.auto => const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      _OrientMode.landscape => const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      _OrientMode.portrait => const [DeviceOrientation.portraitUp],
    });
    if (mounted) setState(() => _orient = next);
  }

  /// 播放界面布局设置面板：滑块实时调节各项间距/大小，改动即持久化。
  void _showPlayerLayoutPanel(BuildContext context) {
    final s = widget.settings;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // 半透明面板 + 顶部圆角，透出播放页便于实时对比调整效果
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow.withOpacity(0.72),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.55,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => MediaQuery(
          // [xmusic v0.4.481] 布局面板在车机上被系统字体放大撑爆，固定 1.0 缩放
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.0)),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 10, 28, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.tune_rounded,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 10),
                  Text('播放界面布局',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx)),
                ]),
                const Text('1.00× = 你的默认基线（已固化为软件默认）；调完即时生效并保存。',
                    style: TextStyle(fontSize: 11, color: Colors.grey)),
                const SizedBox(height: 6),
                _groupTitle('封面'),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('封面样式', style: TextStyle(fontSize: 13)),
                      const SizedBox(height: 4),
                      Wrap(spacing: 8, runSpacing: 6, children: [
                        _coverStyleChip(s, 'iphone', 'iPhone'),
                        _coverStyleChip(s, 'discStatic', '静态唱片'),
                        _coverStyleChip(s, 'discSpin', '动态唱片'),
                      ]),
                    ],
                  ),
                ),
                _layoutSlider('封面大小', s.playerCoverScale, 0.5, 2.0,
                    s.setPlayerCoverScale, ctx, def: AppSettings.defaultCoverScale),
                _groupTitle('歌词'),
                _layoutSlider('歌词行距', s.playerLyricLineScale, 0.5, 2.0,
                    s.setPlayerLyricLineScale, ctx, def: AppSettings.defaultLyricLineScale),
                _advSlider('歌词左右边距', 'lyricMargin', ctx, s),
                _groupTitle('歌名 / 歌手'),
                _advSlider('歌名字号', 'titleFont', ctx, s),
                _advSlider('歌手/专辑字号', 'artistFont', ctx, s),
                _advSlider('歌名-歌手间距', 'titleGap', ctx, s),
                _groupTitle('图标按钮'),
                _advSlider('首页/返回图标大小', 'cornerIcon', ctx, s),
                _advSlider('侧栏图标大小', 'sideIcon', ctx, s),
                _advSlider('侧栏图标间距(首页↔歌名)', 'cornerGap', ctx, s),
                _groupTitle('控制栏'),
                _layoutSlider('控件间距', s.playerControlGapScale, 0.5, 3.0,
                    s.setPlayerControlGapScale, ctx, def: AppSettings.defaultControlGapScale),
                _advSlider('控制栏图标大小', 'controlIcon', ctx, s),
                _advSlider('进度条区上下间距', 'seekGap', ctx, s),
                _groupTitle('播放列表'),
                _advSlider('播放列表歌名字号', 'queueTitleFont', ctx, s),
                _advSlider('播放列表歌手字号', 'queueArtistFont', ctx, s),
                _groupTitle('整体'),
                _layoutSlider('左右边距', s.playerMarginScale, 0.0, 3.0,
                    s.setPlayerMarginScale, ctx, def: AppSettings.defaultMarginScale),
                _layoutSlider('竖屏距顶', s.playerTopPad, -40.0, 120.0,
                    s.setPlayerTopPad, ctx, unit: 'dp', def: AppSettings.defaultTopPad),
                _layoutSlider('竖屏距底', s.playerBottomPad, -40.0, 120.0,
                    s.setPlayerBottomPad, ctx, unit: 'dp', def: AppSettings.defaultBottomPad),
                _layoutSlider('横屏距顶', s.playerTopPadLand, -40.0, 120.0,
                    s.setPlayerTopPadLand, ctx, unit: 'dp', def: AppSettings.defaultTopPadLand),
                _layoutSlider('横屏距底', s.playerBottomPadLand, -40.0, 120.0,
                    s.setPlayerBottomPadLand, ctx, unit: 'dp', def: AppSettings.defaultBottomPadLand),
                if (MediaQuery.sizeOf(ctx).width >
                    MediaQuery.sizeOf(ctx).height) ...[
                  _groupTitle('横屏 x 列宽（封面列+歌词列=100%）'),
                  _groupSlider('封面列宽（含歌名块）', AppSettings.playerLandXKeys,
                      'landXCover', ctx, s),
                  _groupSlider('歌词列宽（含控制栏）', AppSettings.playerLandXKeys,
                      'landXLyric', ctx, s),
                  _groupTitle('横屏 y 高度（路径+中部+底部=100%）'),
                  _groupSlider('路径行高度', AppSettings.playerLandYKeys,
                      'landYPath', ctx, s),
                  _groupSlider('中部高度（封面=歌词同高）',
                      AppSettings.playerLandYKeys, 'landYMid', ctx, s),
                  _groupSlider('底部高度（歌名=控制栏同高）',
                      AppSettings.playerLandYKeys, 'landYBottom', ctx, s),
                ] else ...[
                  _groupTitle('竖屏 y 高度（单列五段总和 100%）'),
                  _areaSlider('路径行高度', 'pathArea', ctx, s),
                  _areaSlider('封面高度', 'coverArea', ctx, s),
                  _areaSlider('歌词高度', 'lyricArea', ctx, s),
                  _areaSlider('歌名歌手高度', 'titleArea', ctx, s),
                  _areaSlider('控制栏高度', 'controlArea', ctx, s),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: s.playerLayoutIsDefault
                      ? null
                      : () => s.resetPlayerLayout(),
                  icon: const Icon(Icons.restore_rounded),
                  label: const Text('恢复默认'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _showExportDialog(ctx, s),
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('导出设置'),
                ),
                     ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  /// 导出当前全部可调设置（JSON 文本弹窗，可复制）；用于把调好的值设为软件默认值。
  void _showExportDialog(BuildContext ctx, AppSettings s) {
    final text = s.exportSettingsJson();
    showDialog<void>(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        title: const Text('导出设置'),
        content: SizedBox(
          width: 520,
          height: 380,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (dCtx.mounted) Navigator.of(dCtx).pop();
              if (ctx.mounted) showTopToast(ctx, '已复制到剪贴板');
            },
            child: const Text('复制'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _layoutSlider(
      String label, double value, double min, double max,
      Future<void> Function(double) setter, BuildContext ctx,
      {String unit = '×', double def = 1.0}) {
    final rel = def == 0 ? value : value / def;
    final shown = unit == 'dp'
        ? '${rel.toStringAsFixed(2)}× (${value.toStringAsFixed(0)} dp)'
        : unit == '%'
            ? '${(value * 100).toStringAsFixed(0)}%'
            : '${rel.toStringAsFixed(2)}×';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            const Spacer(),
            Text(shown,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.primary)),
          ]),
          TvSlider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: 100,
            onChanged: (v) => setter(v),
          ),
        ],
      ),
    );
  }

  /// 高级细分滑块：值来自 settings.playerAdv(key)，显示相对基线（默认 1.00×）。
  Widget _advSlider(String label, String key, BuildContext ctx, AppSettings s) {
    final value = s.playerAdv(key);
    final def = s.playerAdvDefault(key);
    final rel = def == 0 ? value : value / def;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const Spacer(),
          Text('${rel.toStringAsFixed(2)}×',
              style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.primary)),
        ]),
        TvSlider(
          value: value.clamp(0.3, 3.0).toDouble(),
          min: 0.3,
          max: 3.0,
          divisions: 100,
          onChanged: (v) => s.setPlayerAdv(key, v),
        ),
      ]),
    );
  }

  /// 区域占比滑块：显示相对基线倍率 + 百分比（5 区总和恒为 100%），拖大某区其余按比例缩小。
  Widget _areaSlider(String label, String key, BuildContext ctx, AppSettings s) {
    final value = s.playerAreaPct(key);
    final defPct = s.playerAreaDefaultPct(key);
    final rel = defPct == 0 ? 1.0 : value / defPct;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const Spacer(),
          Text('${rel.toStringAsFixed(2)}× (${value.toStringAsFixed(0)}%)',
              style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.primary)),
        ]),
        TvSlider(
          value: value.clamp(2.0, 80.0).toDouble(),
          min: 2.0,
          max: 80.0,
          divisions: 78,
          onChanged: (v) => s.setPlayerAreaPct(key, v),
        ),
      ]),
    );
  }

  /// 面板分组标题。
  Widget _groupTitle(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Text('— $t —',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  /// 横屏双轴分组滑块：组内总和恒 100%，此消彼长（x 轴/ y 轴各一组）；显示相对基线倍率+百分比。
  Widget _groupSlider(String label, List<String> keys, String key,
      BuildContext ctx, AppSettings s) {
    final value = s.groupPct(keys, key);
    final defPct = s.groupDefaultPct(keys, key);
    final rel = defPct == 0 ? 1.0 : value / defPct;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const Spacer(),
          Text('${rel.toStringAsFixed(2)}× (${value.toStringAsFixed(0)}%)',
              style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.primary)),
        ]),
        TvSlider(
          value: value.clamp(2.0, 92.0).toDouble(),
          min: 2.0,
          max: 92.0,
          divisions: 90,
          onChanged: (v) => s.setGroupPct(keys, key, v),
        ),
      ]),
    );
  }

  /// 布局设置入口齿轮：与左右侧栏图标同大小（手机小图标/车机圆钮），齿轮图标。
  Widget _settingsButton(BuildContext context) {
    final car = _carUI(context);
    final bool _landP = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final double side = (_landP ? 18 : 30) * widget.settings.playerAdv('sideIcon');
    // 入口齿轮颜色与其他控制图标一致，非默认布局不做蓝色高亮
    final Color? color = null;
    final void Function() onTap = () => _showPlayerLayoutPanel(context);
    if (car) {
      return TvFocus(
        enabled: widget.settings.tvMode,
        onSelect: onTap,
        child: _MiniCornerButton(
          icon: Icons.settings,
          color: color,
          scale: widget.settings.playerAdv('sideIcon'),
          onTap: onTap,
        ),
      );
    }
    return TvFocus(
      enabled: widget.settings.tvMode,
      onSelect: onTap,
      child: IconButton(
        iconSize: side,
        tooltip: '界面设置',
        icon: Icon(Icons.settings, color: color),
        onPressed: onTap,
      ),
    );
  }

  /// 封面样式选择 chip（齿轮面板「基础」组）。
  Widget _coverStyleChip(AppSettings s, String key, String label) {
    return TvFocus(
      enabled: s.tvMode,
      onSelect: () => s.setCoverStyle(key),
      child: ChoiceChip(
        label: Text(label),
        selected: s.coverStyle == key,
        onSelected: (_) => s.setCoverStyle(key),
      ),
    );
  }

  /// 均衡器面板：预设 chips + 自定义 5 段滑块（60/230/910/3.6k/14k Hz）。
  void _showEqPanel(BuildContext context) {
    final s = widget.settings;
    const presetLabels = <String, String>{
      'off': '关闭',
      'flat': '平直',
      'bass': '重低音',
      'vocal': '人声增强',
      'stereo': '立体声',
      'pop': '流行',
      'rock': '摇滚',
      'classical': '古典',
      'jazz': '爵士',
      'electronic': '电子',
      'custom': '自定义',
    };
    const bandLabels = ['60Hz', '230Hz', '910Hz', '3.6kHz', '14kHz'];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          Theme.of(context).colorScheme.surfaceContainerLow.withOpacity(0.72),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.55,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.equalizer_rounded,
                      color: Theme.of(ctx).colorScheme.primary),
                  const SizedBox(width: 10),
                  const Text('均衡器',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx)),
                ]),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final e in presetLabels.entries)
                      TvFocus(
                        enabled: s.tvMode,
                        onSelect: () async {
                          await s.setEqPreset(e.key);
                          setSheet(() {});
                        },
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: s.eqPreset == e.key,
                          onSelected: (_) async {
                            await s.setEqPreset(e.key);
                            setSheet(() {});
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('自定义 5 段（拖动即切到自定义）',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
                for (var i = 0; i < 5; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Text(bandLabels[i],
                              style: const TextStyle(fontSize: 13)),
                          const Spacer(),
                          Text(
                              '${s.eqCustomGains[i] >= 0 ? '+' : ''}${s.eqCustomGains[i].toStringAsFixed(1)} dB',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(ctx).colorScheme.primary)),
                        ]),
                        TvSlider(
                          value: s.eqCustomGains[i]
                              .clamp(-15.0, 15.0)
                              .toDouble(),
                          min: -15.0,
                          max: 15.0,
                          divisions: 60,
                          onChanged: (v) async {
                            await s.setEqCustomGain(i, v);
                            setSheet(() {});
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }

  /// 封面按样式渲染：经典（圆角方图）/ 唱片（圆封面+唱片盘，播放旋转）/ iPhone（大圆角+柔影）。
  Widget _coverDisplay(Song song, double s, bool playing) {
    final style = widget.settings.coverStyle;
    final cov = CoverImage(
        client: widget.controller.client,
        coverId: song.coverArt,
        coverUrl: song.coverUrl,
        size: s,
        requestSize: 600);
    if (style == 'discStatic' || style == 'discSpin') {
      // [xmusic v0.4.481] 黑胶唱片：封面嵌入中心标签。
      // 静态唱片 = 盘面不转；动态唱片 = 播放时封面与盘面整体旋转。
      return _CdDisc(
        cover: cov,
        size: s * 0.86,
        spinning: playing,
        rotating: style == 'discSpin',
      );
    }
    if (style == 'iphone') {
      return Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(s * 0.14),
          boxShadow: [
            BoxShadow(
                color: Colors.black54,
                blurRadius: 40,
                offset: const Offset(0, 18)),
            BoxShadow(
                color: Colors.black26,
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(s * 0.14),
          child: cov,
        ),
      );
    }
    // 经典：现状（小圆角+柔影）
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s * 0.055),
        boxShadow: [
          BoxShadow(
              color: Colors.black38,
              blurRadius: 26,
              offset: const Offset(0, 12))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(s * 0.055),
        child: cov,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 车机横屏大屏：整页文字放大 1.35x（歌名/歌词/歌手/进度都跟着大）
    final _mq = MediaQuery.of(context);
    final _car = isCarScreen(context);
    return MediaQuery(
      data: _car ? _mq.copyWith(textScaler: const TextScaler.linear(1.35)) : _mq,
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.controller, widget.settings]),
      builder: (context, _) {
        final song = widget.controller.current;
        final landscape =
            MediaQuery.of(context).orientation == Orientation.landscape;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              // [xmusic] 2026-09-28 全 App 封面玻璃：背景透出当前播放歌曲封面图片（随切歌更新）
              Positioned.fill(
                child: CoverGlassBackground(
                  controller: widget.controller,
                  settings: widget.settings,
                ),
              ),
              SafeArea(
                // [xmusic] 距顶/距底横竖屏分开：横屏 player*PadLand，竖屏 player*Pad（负值允许=内容上移）
                top: false,
                minimum: EdgeInsets.only(
                    bottom: (landscape
                            ? widget.settings.playerBottomPadLand
                            : widget.settings.playerBottomPad)
                        .clamp(-40.0, 120.0)),
                child: Padding(
                  padding: EdgeInsets.only(
                      top: (landscape
                              ? widget.settings.playerTopPadLand
                              : widget.settings.playerTopPad)
                          .clamp(-40.0, 120.0)),
                  child: Stack(
                    children: [
                      song == null
                          ? const Center(child: Text('没有正在播放的歌曲'))
                          : landscape
                              ? _landscapeView(context, song)
                              : _portraitView(context, song),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
  }

  // ---- 竖屏：黑胶封面 -> 歌词(右侧按钮栏) -> 歌名歌手 -> 进度 -> 控制 ----
  Widget _portraitView(BuildContext context, Song song) {
    final theme = Theme.of(context);
    final size = MediaQuery.of(context).size.width * 0.5;
    return Column(
      children: [
        // 封面区：路径行 + 设置齿轮 + 黑胶封面（与歌词上下分栏，互不重叠）
        Expanded(
          flex: (5 * widget.settings.playerArea('coverArea')).round().clamp(1, 50),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 路径区：来源文字 + 设置齿轮同一行右端；pathArea 控制行高
              ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: 36 * widget.settings.playerArea('pathArea')),
                child: Padding(
                  padding: EdgeInsets.only(
                      left: 16 * widget.settings.playerMarginScale,
                      right: 0,
                      bottom: 4,
                      top: math.max(isCarScreen(context) ? 40 : 0,
                          MediaQuery.viewPaddingOf(context).top + 6)),
                  child: Row(
                    children: [
                      if ((widget.controller.queueSource ?? '').isNotEmpty)
                        Expanded(
                          child: Text(
                            widget.controller.queueSource!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant, fontSize: 16),
                          ),
                        )
                      else
                        const Spacer(),
                      _settingsButton(context),
                    ],
                  ),
                ),
              ),
              // 封面本体：LayoutBuilder 只包封面（路径行在外），s 按「路径行以下
              // 剩余高度」计算——封面图物理上不可能溢出画进歌词区
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final s = (math.min(size, box.maxHeight * 0.92) *
                            widget.settings.playerCoverScale)
                        .clamp(20.0, box.maxHeight * 0.90)
                        .toDouble();
                    return Center(
                      child: StreamBuilder<bool>(
                        stream: widget.controller.player.playingStream,
                        builder: (context, snap) {
                          return _coverDisplay(song, s, snap.data ?? false);
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        // 歌词区：左4右3侧栏 + 歌词（独立分栏；ClipRect 硬裁剪防歌词溢出叠到封面）
        Expanded(
          flex: (4 * widget.settings.playerArea('lyricArea')).round().clamp(1, 50),
          child: ClipRect(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _actionSidebarLeft(context),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: _lyricsArea(context, song.id),
                  ),
                ),
                _actionSidebar(context),
              ],
            ),
          ),
        ),
        // 歌名+歌手：左右各一个小玻璃按钮（首页/返回）；首页/返回↔歌名间距由「侧栏图标间距」(cornerGap) 控制
        Padding(
          padding: EdgeInsets.fromLTRB(8 * widget.settings.playerMarginScale,
            8 * widget.settings.playerArea('titleArea'),
            8 * widget.settings.playerMarginScale,
            2 * widget.settings.playerArea('titleArea')),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TvFocus(
                enabled: widget.settings.tvMode,
                onSelect: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  HomeShell.switchToHome();
                },
                child: _MiniCornerButton(icon: Icons.home_rounded, scale: widget.settings.playerAdv('cornerIcon'), onTap: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  HomeShell.switchToHome();
                }),
              ),
              SizedBox(width: 60 * widget.settings.playerAdv('cornerGap')),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _MarqueeText(song.title,
                      shrinkWrap: true,
                      textAlign: TextAlign.center,
                      maxWidth: MediaQuery.sizeOf(context).width - 140,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: ((isCarScreen(context) && MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height) ? 18 : 22) * widget.settings.playerAdv('titleFont'),
                        height: 1.2)),
                    SizedBox(height: ((isCarScreen(context) && MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height) ? 10 : 4) * widget.settings.playerAdv('titleGap')),
                    // 歌手+专辑也滚动（完整显示后半段，避免省略号截断）
                    _MarqueeText('${song.artist} - ${song.album}',
                      shrinkWrap: true,
                      textAlign: TextAlign.center,
                      maxWidth: MediaQuery.sizeOf(context).width - 140,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: ((isCarScreen(context) && MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height) ? 12 : 14) * widget.settings.playerAdv('artistFont'))),

                    // 外源歌正在解析播放地址时的加载反馈（并行兜底最多约15s，先告诉用户正在加载）
                    if (widget.controller.loadingUrl) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 12, height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2, color: theme.colorScheme.primary),
                          ),
                          const SizedBox(width: 8),
                          Text('正在解析播放地址…', style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary, fontSize: 13)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 60 * widget.settings.playerAdv('cornerGap')),
              TvFocus(
                enabled: widget.settings.tvMode,
                onSelect: () => Navigator.of(context).maybePop(),
                child: _MiniCornerButton(icon: Icons.arrow_back_ios_new_rounded, scale: widget.settings.playerAdv('cornerIcon'), onTap: () => Navigator.of(context).maybePop()),
              ),
            ],
          ),
        ),
        // 进度条+控制栏：整块玻璃面板（模糊+半透明，跟随深浅）
        Padding(
          padding: EdgeInsets.fromLTRB(
            16 * widget.settings.playerMarginScale,
            6 * widget.settings.playerAdv('seekGap') * widget.settings.playerArea('controlArea'),
            16 * widget.settings.playerMarginScale,
            10 * widget.settings.playerAdv('seekGap') * widget.settings.playerArea('controlArea')),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SeekBar(player: widget.controller.player, tvMode: widget.settings.tvMode),
              _Controls(controller: widget.controller, settings: widget.settings, compact: false, tvMode: widget.settings.tvMode, onShowQueue: () => _openQueue(context)),
            ],
          ),
        ),
      ],
    );
  }

  void _toggleBlacklist(Song? song) {
    if (song == null) return;
    final s = widget.settings;
    if (s.isBlacklisted(song)) {
      s.removeBlacklist(song);
      showTopToast(context, '已移出黑名单');
    } else {
      s.addBlacklist(song);
      showTopToast(context, '已加入黑名单，不再出现在榜单/歌单');
    }
  }

  // 右侧竖排按钮：歌词缩放、收藏、下载、上传NAS、黑名单。放在歌词板块右边，不占歌名行。
  /// 左侧动作栏（手机）：歌词缩放 + 收藏 + 黑名单；车机无需下载按钮，左侧为空。
  Widget _actionSidebarLeft(BuildContext context) {
    // [xmusic] 2026-11-24 左列4钮：A-、A+、收藏、不喜欢/黑名单（黑名单在收藏下方），车机/手机统一左4右3
    final car = _carUI(context);
    final bool _landP = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final double side = (_landP ? 18 : 30) * widget.settings.playerAdv('sideIcon');
    final double _gap = (_landP ? 2.0 : 6.0);
    if (car) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
        margin: const EdgeInsets.only(left: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TvFocus(enabled: widget.settings.tvMode, onSelect: widget.settings.canDecreaseLyricFor(_landP) ? () => widget.settings.decreaseLyricFor(_landP) : null,
              child: _MiniCornerButton(scale: widget.settings.playerAdv('sideIcon'), icon: Icons.text_decrease_rounded, onTap: widget.settings.canDecreaseLyricFor(_landP) ? () => widget.settings.decreaseLyricFor(_landP) : null)),
            SizedBox(height: 24),
            TvFocus(enabled: widget.settings.tvMode, onSelect: widget.settings.canIncreaseLyricFor(_landP) ? () => widget.settings.increaseLyricFor(_landP) : null,
              child: _MiniCornerButton(scale: widget.settings.playerAdv('sideIcon'), icon: Icons.text_increase_rounded, onTap: widget.settings.canIncreaseLyricFor(_landP) ? () => widget.settings.increaseLyricFor(_landP) : null)),
            SizedBox(height: 24),
            TvFocus(enabled: widget.settings.tvMode, onSelect: widget.controller.toggleStar,
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final starred = widget.controller.currentStarred;
                  return _MiniCornerButton(
                    scale: widget.settings.playerAdv('sideIcon'),
                    icon: starred ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: starred ? Theme.of(context).colorScheme.primary : null,
                    onTap: widget.controller.toggleStar,
                  );
                },
              ),
            ),
            SizedBox(height: 24),
            TvFocus(enabled: widget.settings.tvMode, onSelect: () { final sg = widget.controller.current; if (sg != null) _toggleBlacklist(sg); },
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final sg = widget.controller.current;
                  final blocked = sg != null && widget.settings.isBlacklisted(sg);
                  return _MiniCornerButton(
                    scale: widget.settings.playerAdv('sideIcon'),
                    icon: Icons.heart_broken_rounded,
                    color: blocked ? Theme.of(context).colorScheme.error : null,
                    onTap: sg == null ? null : () => _toggleBlacklist(sg),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      );
    }
    final Widget bar = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconTheme(
          data: IconThemeData(size: side),
          child: LyricSizeControls(settings: widget.settings, land: _landP),
        ),
        SizedBox(height: _gap),
        IconTheme(
          data: IconThemeData(size: side),
          child: _FavoriteButton(controller: widget.controller),
        ),
        SizedBox(height: _gap),
        IconTheme(
          data: IconThemeData(size: side),
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final sg = widget.controller.current;
              final blocked = sg != null && widget.settings.isBlacklisted(sg);
              return IconButton(
                iconSize: side,
                tooltip: blocked ? '移出黑名单' : '加入黑名单（榜单/歌单不再显示）',
                icon: Icon(Icons.heart_broken_rounded,
                    color: blocked ? Theme.of(context).colorScheme.error : null),
                onPressed: sg == null ? null : () => _toggleBlacklist(sg),
              );
            },
          ),
        ),
      ],
    );
    return Container(
      width: (_landP ? 40 : 44) * widget.settings.playerAdv('sideIcon'),
      margin: const EdgeInsets.only(left: 8),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: bar,
      ),
    );
  }

  Widget _actionSidebar(BuildContext context, {bool withGear = false}) {
    // [xmusic] 2026-11-24 右列3钮：EQ、下载、NAS（不喜欢/黑名单移左列收藏下方），车机/手机统一左4右3
    final car = _carUI(context);
    final bool _landP = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final double side = (_landP ? 18 : 30) * widget.settings.playerAdv('sideIcon');
    final double _gap = (_landP ? 2.0 : 6.0);
    Future<void> uploadNas() async {
      showTopToast(context, '正在上传到NAS…');
      final msg = await widget.controller.uploadCurrentToNas();
      if (!context.mounted) return;
      showTopToast(context, msg, duration: const Duration(seconds: 2));
    }
    if (car) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
        margin: const EdgeInsets.only(right: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (withGear) ...[
              _settingsButton(context),
              SizedBox(height: 24),
            ],
            TvFocus(enabled: widget.settings.tvMode, onSelect: () => _showEqPanel(context),
              child: _MiniCornerButton(scale: widget.settings.playerAdv('sideIcon'), icon: Icons.equalizer_rounded, onTap: () => _showEqPanel(context))),
            SizedBox(height: 24),
            TvFocus(enabled: widget.settings.tvMode, onSelect: () => _downloadMenu(context),
              child: _MiniCornerButton(scale: widget.settings.playerAdv('sideIcon'), icon: Icons.download_rounded, onTap: () => _downloadMenu(context))),
            SizedBox(height: 24),
            TvFocus(enabled: widget.settings.tvMode, onSelect: uploadNas,
              child: _MiniCornerButton(scale: widget.settings.playerAdv('sideIcon'), icon: Icons.cloud_download_rounded, onTap: uploadNas)),
          ],
        ),
      ),
      );
    }
    final Widget bar = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (withGear) ...[
          _settingsButton(context),
          SizedBox(height: _gap),
        ],
        IconTheme(
          data: IconThemeData(size: side),
          child: IconButton(
            iconSize: side,
            tooltip: '均衡器',
            icon: const Icon(Icons.equalizer_rounded),
            onPressed: () => _showEqPanel(context),
          ),
        ),
        SizedBox(height: _gap),
        IconTheme(
          data: IconThemeData(size: side),
          child: IconButton(
            // 接「侧栏图标大小」：IconButton 默认 iconSize 会覆盖外层 IconTheme
            iconSize: side,
            tooltip: '下载',
            icon: Icon(Icons.download_rounded),
            onPressed: () => _downloadMenu(context),
          ),
        ),
        SizedBox(height: _gap),
        IconTheme(
          data: IconThemeData(size: side),
          child: IconButton(
            iconSize: side,
            tooltip: '下载当前歌曲到NAS',
            icon: Icon(Icons.cloud_download_rounded),
            onPressed: uploadNas,
          ),
        ),
      ],
    );
    // 侧栏宽度跟随「侧栏图标大小」，避免 FittedBox(scaleDown) 把放大的图标又缩回去
    return Container(
      width: (_landP ? 40 : 44) * widget.settings.playerAdv('sideIcon'),
      margin: const EdgeInsets.only(right: 8),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: bar,
      ),
    );
  }

  // ---- 横屏（车机）：y 轴 3 段（路径/中部/底部，同段同高）× x 轴 2 列（封面列/歌词列）网格对齐 ----
  Widget _landscapeView(BuildContext context, Song song) {
    final theme = Theme.of(context);
    final car = isCarScreen(context);
    return LayoutBuilder(builder: (context, cons) {
      final totalH = cons.maxHeight;
      final landY = AppSettings.playerLandYKeys;
      final landX = AppSettings.playerLandXKeys;
      // y 轴 3 段（路径/中部/底部）按占比分割，总和恒 = totalH（同段同高对齐）；
      // 不足最小高度（30/80/100）时从其余段按比例扣减补足。
      double pathH = totalH * widget.settings.groupPct(landY, 'landYPath') / 100.0;
      double bottomH = totalH * widget.settings.groupPct(landY, 'landYBottom') / 100.0;
      if (pathH < 30.0) pathH = 30.0;
      if (bottomH < 100.0) bottomH = 100.0;
      double midH = totalH - pathH - bottomH;
      if (midH < 80.0) {
        final need = 80.0 - midH;
        final pExtra = math.max(0.0, pathH - 30.0);
        final bExtra = math.max(0.0, bottomH - 100.0);
        final avail = pExtra + bExtra;
        if (avail > 0) {
          pathH -= need * pExtra / avail;
          bottomH -= need * bExtra / avail;
        }
        midH = totalH - pathH - bottomH;
      }
      final xCover =
          widget.settings.groupPct(landX, 'landXCover').round().clamp(1, 100);
      final xLyric =
          widget.settings.groupPct(landX, 'landXLyric').round().clamp(1, 100);
      return Column(
        children: [
          // 1) 路径行：来源文字（y 轴 landYPath）
          SizedBox(
            height: pathH,
            child: Padding(
              padding: EdgeInsets.only(
                  left: 16 * widget.settings.playerMarginScale,
                  right: 16 * widget.settings.playerMarginScale,
                  bottom: 4,
                  top: math.max(car ? 40 : 0,
                      MediaQuery.viewPaddingOf(context).top + 6)),
              child: Row(
                children: [
                  if ((widget.controller.queueSource ?? '').isNotEmpty)
                    Expanded(
                      child: Text(
                        widget.controller.queueSource!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: car ? 20 : 16),
                      ),
                    )
                  else
                    const Spacer(),
                ],
              ),
            ),
          ),
          // 2) 中部：封面 | 歌词（同高对齐；x 轴两列：封面列=封面+歌名块 / 歌词列=歌词+控制栏）
          SizedBox(
            height: midH,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: xCover,
                  child: LayoutBuilder(builder: (context, box) {
                    final s = (math.min(box.maxWidth * (car ? 0.72 : 0.62),
                                box.maxHeight * (car ? 0.78 : 0.62)) *
                            widget.settings.playerCoverScale)
                        .clamp(20.0, box.maxHeight * 0.98)
                        .toDouble();
                    return Center(
                      child: StreamBuilder<bool>(
                        stream: widget.controller.player.playingStream,
                        builder: (context, snap) {
                          return _coverDisplay(song, s, snap.data ?? false);
                        },
                      ),
                    );
                  }),
                ),
                Expanded(
                  flex: xLyric,
                  child: ClipRect(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: car ? 8 : 4,
                        bottom: car ? 8 : 4,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _actionSidebarLeft(context),
                          Expanded(
                            child: _lyricsArea(context, song.id),
                          ),
                          _actionSidebar(context, withGear: true),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 3) 底部：歌名/歌手/专辑+首页/返回 | 进度条+播放控制栏（同高对齐，x 轴与上方两列一致）
          SizedBox(
            height: bottomH,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: xCover,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        16 * widget.settings.playerMarginScale,
                        6,
                        16 * widget.settings.playerMarginScale,
                        6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        TvFocus(
                          enabled: widget.settings.tvMode,
                          onSelect: () {
                            Navigator.of(context).popUntil((r) => r.isFirst);
                            HomeShell.switchToHome();
                          },
                          child: _MiniCornerButton(
                              icon: Icons.home_rounded,
                              scale: widget.settings.playerAdv('cornerIcon'),
                              onTap: () {
                                Navigator.of(context).popUntil((r) => r.isFirst);
                                HomeShell.switchToHome();
                              }),
                        ),
                        SizedBox(width: 60 * widget.settings.playerAdv('cornerGap')),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              _MarqueeText(song.title,
                                  textAlign: TextAlign.center,
                                  shrinkWrap: true,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontSize: (car ? 26 : 24) *
                                          widget.settings.playerAdv('titleFont'))),
                              SizedBox(
                                  height: (car ? 10 : 6) *
                                      widget.settings.playerAdv('titleGap')),
                              Text('${song.artist} - ${song.album}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontSize: (car ? 17 : 15) *
                                          widget.settings.playerAdv('artistFont'))),
                            ],
                          ),
                        ),
                        SizedBox(width: 60 * widget.settings.playerAdv('cornerGap')),
                        TvFocus(
                          enabled: widget.settings.tvMode,
                          onSelect: () => Navigator.of(context).maybePop(),
                          child: _MiniCornerButton(
                              icon: Icons.arrow_back_ios_new_rounded,
                              scale: widget.settings.playerAdv('cornerIcon'),
                              onTap: () => Navigator.of(context).maybePop()),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: xLyric,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        0,
                        2 * widget.settings.playerAdv('seekGap'),
                        8 * widget.settings.playerMarginScale,
                        (car ? 24 : 10) * widget.settings.playerAdv('seekGap')),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _SeekBar(
                            player: widget.controller.player,
                            tvMode: widget.settings.tvMode),
                        _Controls(
                            controller: widget.controller,
                            settings: widget.settings,
                            compact: false,
                            tvMode: widget.settings.tvMode,
                            onShowQueue: () => _openQueue(context)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  Widget _lyricsArea(BuildContext context, String songId, {int? visibleLines}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        widget.controller.reloadLyrics();
        showTopToast(context, '刷新歌词', duration: const Duration(milliseconds: 700));
      },
      onDoubleTap: () {
        widget.controller.reloadLyrics();
        showTopToast(context, '刷新歌词', duration: const Duration(milliseconds: 800));
      },
      onLongPress: () {
        widget.controller.reloadLyrics(switchSource: true);
        showTopToast(context, '歌词源：${widget.controller.lyricSourceName}', duration: const Duration(milliseconds: 900));
      },
      child: Builder(
        builder: (context) {
          if (widget.controller.lyricsLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          final lyrics = widget.controller.lyrics;
          if (lyrics == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('暂无歌词', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const Text('双击刷新', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            );
          }
          return LyricsView(
            key: ValueKey(songId),
            lyrics: lyrics,
            player: widget.controller.player,
            settings: widget.settings,
            visibleLines: visibleLines,
          );
        },
      ),
    );
  }

  // 五行歌词：限制歌词视口高度（行高=字号22×1.4 + 行距9×2，按歌词缩放系数计算）
  Widget _lyricsAreaFixed(BuildContext context, String songId, {int? visibleLines}) {
    final area = _lyricsArea(context, songId, visibleLines: visibleLines);
    if (visibleLines == null) return area;
    final scale = widget.settings.lyricScaleFor(MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height);
    return SizedBox(
      height: visibleLines * (22 * 1.4 + 9 * 2) * scale + 10,
      child: area,
    );
  }

  Future<void> _downloadMenu(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.phone_android_rounded),
              title: const Text('下载到手机'),
              onTap: () => Navigator.of(ctx).pop('local'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('上传到 NAS (WebDAV)'),
              onTap: () => Navigator.of(ctx).pop('nas'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    showTopToast(context, '正在下载…');
    final msg = choice == 'nas'
        ? await widget.controller.uploadCurrentToNas()
        : await widget.controller.downloadCurrentToLocal();
    if (!context.mounted) return;
    showTopToast(context, msg, duration: const Duration(seconds: 2));
  }



  void _openQueue(BuildContext context) {
    final mq = MediaQuery.of(context);
    // 横屏判定直接用宽>高（手机横屏最短边可能 <480，isCarScreen 会返回 false，
    // 必须只按方向判，车机横屏同样宽>高，两者都走右下浮窗）。
    final land = mq.size.width > mq.size.height;
    if (land) {
      // 横屏：右下角收窄小窗浮层。Navigator.push 全屏透明路由 + Stack + Positioned
      // 绝对定位右下（right/bottom 16），位置确定贴右下、不会居中；Container 显式高度
      // 让 _queuePanel 的 Column+Expanded 可靠填充列表；点面板外关闭。
      Navigator.push(
        context,
        PageRouteBuilder(
          opaque: false,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 150),
          pageBuilder: (ctx, _, __) {
            final h = MediaQuery.sizeOf(ctx).height;
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: Container(
                      width: 340,
                      height: h * 0.6,
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _queuePanel(ctx),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          Theme.of(context).colorScheme.surface.withValues(alpha: 0.78),
      // 固定 60% 屏高的内容区，_queuePanel 的 Column+Expanded 可靠填充列表
      // （DraggableScrollableSheet 在某些设备 Expanded 高度为 0，列表变空白）。
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.6,
        child: _queuePanel(ctx),
      ),
    );
  }

  Widget _queuePanel(BuildContext context,
      {ScrollController? scrollController}) {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text('播放列表',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, height: 1.0)),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final q = widget.controller.queue;
              final idx = widget.controller.index;
              return ListView.builder(
                controller: scrollController,
                padding: EdgeInsets.zero,
                itemCount: q.length,
                itemBuilder: (context, i) {
                  final active = i == idx;
                  final sn = q[i];
                  final cs = Theme.of(context).colorScheme;
                  final bl = widget.settings.isBlacklisted(sn);
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    minVerticalPadding: 0,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12),
                    leading: Text('${i + 1}',
                        style: TextStyle(
                            color: active ? cs.primary : cs.onSurfaceVariant)),
                    // 歌名 + 歌手同一行，短横线连接；超长时跑马灯滚动展示完整
                    // [xmusic] 歌名/歌手字号独立可调（播放列表歌名字号/歌手字号）
                    title: _MarqueeText(
                      (sn.title ?? '') +
                          ((sn.artist ?? '').isNotEmpty
                              ? ' - ${sn.artist}'
                              : ''),
                      span: TextSpan(children: [
                        TextSpan(
                            text: sn.title ?? '',
                            style: TextStyle(
                                color: active ? cs.primary : cs.onSurface,
                                fontSize: 14 *
                                    widget.settings.playerAdv('queueTitleFont'))),
                        if ((sn.artist ?? '').isNotEmpty)
                          TextSpan(
                              text: ' - ${sn.artist}',
                              style: TextStyle(
                                  color: active ? cs.primary : cs.onSurface,
                                  fontSize: 13 *
                                      widget.settings.playerAdv('queueArtistFont'))),
                      ]),
                      style: TextStyle(
                          color: active
                              ? cs.primary
                              : cs.onSurface),
                    ),
                    // 黑名单 / 删除 两图标
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 20,
                          icon: Icon(Icons.heart_broken_rounded,
                              color: bl ? Colors.orange : cs.onSurfaceVariant),
                          onPressed: () async {
                            if (bl) {
                              await widget.settings.removeBlacklist(sn);
                            } else {
                              await widget.settings.addBlacklist(sn);
                            }
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 20,
                          icon: Icon(Icons.delete_outline_rounded,
                              color: cs.onSurfaceVariant),
                          onPressed: () =>
                              widget.controller.removeFromQueue(i),
                        ),
                      ],
                    ),
                    onTap: () {
                      widget.controller.playAt(i);
                      Navigator.of(context).pop();
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

}

/// Big single line that tracks the currently-active lyric (portrait).
class _CurrentLyricLine extends StatefulWidget {
  const _CurrentLyricLine({required this.controller, required this.settings});

  final PlayerController controller;
  final AppSettings settings;
  @override
  State<_CurrentLyricLine> createState() => _CurrentLyricLineState();
}

class _CurrentLyricLineState extends State<_CurrentLyricLine> {
  StreamSubscription? _sub;
  int _line = -1;

  @override
  void initState() {
    super.initState();
    _sub = widget.controller.player.positionStream.listen((pos) {
      final ly = widget.controller.lyrics;
      if (ly == null || !ly.synced) return;
      final i = ly.indexAt(pos);
      if (i != _line) setState(() => _line = i);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ly = widget.controller.lyrics;
    final text = (ly == null || _line < 0 || _line >= ly.lines.length)
        ? ''
        : ly.lines[_line].text;
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final scale = widget.settings.lyricScaleFor(MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height);
        return Text(
          text.isEmpty ? '♪' : text,
          textAlign: TextAlign.left,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 22 * scale,
                fontWeight: FontWeight.w600,
              ),
        );
      },
    );
  }
}

/// Favorite heart for the current song.
class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.controller});
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final starred = controller.currentStarred;
        return IconButton(
          tooltip: starred ? '取消收藏' : '收藏',
          icon: Icon(
            starred ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: starred ? Theme.of(context).colorScheme.primary : null,
          ),
          onPressed: controller.toggleStar,
        );
      },
    );
  }
}

/// Playback mode toggle: 顺序 -> 随机 -> 单曲循环.
class _RepeatButton extends StatelessWidget {
  const _RepeatButton({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final mode = controller.repeat;
        final (icon, tooltip) = switch (mode) {
          PlayMode.sequential => (Icons.repeat_rounded, '顺序播放'),
          PlayMode.shuffle => (Icons.shuffle_rounded, '随机播放'),
          PlayMode.repeatOne => (Icons.repeat_one_rounded, '单曲循环'),
        };
        return IconButton(
          tooltip: tooltip,
          icon: Icon(icon),
          color: mode == PlayMode.sequential
              ? null
              : Theme.of(context).colorScheme.primary,
          onPressed: controller.cycleRepeat,
        );
      },
    );
  }
}

/// − 100% + buttons that change the lyric font scale (persisted).
class LyricSizeControls extends StatelessWidget {
  const LyricSizeControls({super.key, required this.settings, this.land = false});

  final AppSettings settings;
  final bool land;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '减小歌词字号',
              icon: const Icon(Icons.text_decrease),
              onPressed:
                  settings.canDecreaseLyricFor(land) ? () => settings.decreaseLyricFor(land) : null,
            ),
            IconButton(
              tooltip: '增大歌词字号',
              icon: const Icon(Icons.text_increase),
              onPressed:
                  settings.canIncreaseLyricFor(land) ? () => settings.increaseLyricFor(land) : null,
            ),
          ],
        );
      },
    );
  }
}

class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    required this.player,
    required this.settings,
    this.alignRight = false,
    this.visibleLines,
  });

  final Lyrics lyrics;
  final AudioPlayer player;
  final AppSettings settings;
  final bool alignRight;
  final int? visibleLines;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  static const double _baseFontSize = 22;
  double _anchor = 0.70; // 当前行锚点，按已唱1行动态算

  final ItemScrollController _scroll = ItemScrollController();
  StreamSubscription<Duration>? _positionSub;
  int _current = -1;

  @override
  void initState() {
    super.initState();
    if (widget.lyrics.synced) {
      _positionSub = widget.player.positionStream.listen((pos) {
        final i = widget.lyrics.indexAt(pos);
        if (i != _current) {
          setState(() => _current = i);
          // 切句走平滑滚动，让句与句过渡连贯；在 postFrame 定位，
          // 此时已唱行已折叠为零高、几何稳定，scrollTo 不会算错偏移。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _follow();
          });
        }
      });
    }
    widget.settings.addListener(_onScaleChanged);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onScaleChanged);
    _positionSub?.cancel();
    super.dispose();
  }

  void _onScaleChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  void _follow({bool jump = false, int retries = 2}) {
    if (_current < 0) return;
    if (!_scroll.isAttached) {
      // 尚未挂载（首帧/重建中）：下一帧重试，不能静默丢弃
      if (retries <= 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow(jump: jump, retries: retries - 1);
      });
      return;
    }
    if (jump) {
      _scroll.jumpTo(index: _current, alignment: _anchor);
    } else {
      _scroll.scrollTo(
        index: _current,
        alignment: _anchor,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lines = widget.lyrics.lines;
    final synced = widget.lyrics.synced;

    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final scale = widget.settings.lyricScaleFor(MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height);
        final fontScale = scale * widget.settings.playerLyricFontScale;

        return LayoutBuilder(
          builder: (context, constraints) {
            // [xmusic v0.4.471] 顶部保留已播的上一句：当前行下移到约 2.1 行处。
            final _rowH = (_baseFontSize * 1.4 + 18) * fontScale;
            _anchor = (_rowH * (_current > 0 ? 2.1 : 1.1)) / constraints.maxHeight;
            _anchor = _anchor.clamp(0.02, 0.32);
            return ScrollablePositionedList.builder(
              itemScrollController: _scroll,
              itemCount: lines.length,
              padding: EdgeInsets.only(
                left: 24 * widget.settings.playerAdv('lyricMargin'),
                right: 24 * widget.settings.playerAdv('lyricMargin'),
                top: constraints.maxHeight * 0.04,
                bottom: constraints.maxHeight * 0.26,
              ),
              itemBuilder: (context, i) {
                final line = lines[i];
                final active = !synced || i == _current;
                // [xmusic v0.4.471] 顶部保留已播的上一句；更早的已唱行折叠为零高。
                if (synced && i < _current - 1) {
                  return const SizedBox.shrink();
                }
                // [xmusic v0.4.478] 歌词描边：颜色/深浅/粗细均由设置控制。
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final _sc = widget.settings;
                final strokeColor = _sc.lyricStrokeColor != 0
                    ? Color(_sc.lyricStrokeColor)
                    : (isDark ? Colors.white : Colors.black);
                final stroke = strokeColor.withValues(alpha: _sc.lyricStrokeAlpha);
                final sw = _sc.lyricStrokeWidth;
                final strokeShadows = _sc.lyricStrokeEnabled && sw > 0
                    ? <Shadow>[
                        Shadow(color: stroke, blurRadius: 0, offset: Offset(sw, sw)),
                        Shadow(color: stroke, blurRadius: 0, offset: Offset(-sw, -sw)),
                        Shadow(color: stroke, blurRadius: 0, offset: Offset(sw, -sw)),
                        Shadow(color: stroke, blurRadius: 0, offset: Offset(-sw, sw)),
                      ]
                    : <Shadow>[];

                return Padding(
                  padding: EdgeInsets.symmetric(
                      vertical: 9 * scale * widget.settings.playerLyricLineScale),
                  child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: _baseFontSize * fontScale,
                        height: 1.4,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        shadows: [
                          ...strokeShadows,
                          const Shadow(color: Colors.black26, blurRadius: 4),
                        ],
                        color: active
                            ? (widget.settings.lyricActive != 0
                                ? Color(widget.settings.lyricActive)
                                : Color(AppSettings.lyricActiveDefault))
                            : (i < _current
                                ? (widget.settings.lyricPast != 0
                                    ? Color(widget.settings.lyricPast)
                                    : Color(AppSettings.lyricPastDefault))
                                : (widget.settings.lyricFuture != 0
                                    ? Color(widget.settings.lyricFuture)
                                    : Color(AppSettings.lyricFutureDefault))),
                      ),
                        child: Text(line.text.isEmpty ? '♪' : line.text,
                          textAlign: TextAlign.center),
                    ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// 播放页左上角玻璃按钮：半透明底 + 主题色图标，始终最上层且不遮挡歌词。
class _CornerButton extends StatelessWidget {
  const _CornerButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // [xmusic] 2026-09-24 车机图标统一：左上角主页/返回按钮图标与控制栏一致（车机48/手机40）
    final car = isCarScreen(context);
    final s = car ? 56.0 : 44.0;
    final isz = car ? 48.0 : 40.0;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: theme.colorScheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(s),
        child: InkWell(
          borderRadius: BorderRadius.circular(s),
          onTap: onTap,
          child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(s),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(icon, size: isz, color: theme.colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}
/// 黑胶唱片旋转：播放时匀速转一圈12秒，暂停时停在当前角度
class _SpinRotator extends StatefulWidget {
  const _SpinRotator({required this.spinning, required this.child});
  final bool spinning;
  final Widget child;
  @override
  State<_SpinRotator> createState() => _SpinRotatorState();
}
class _SpinRotatorState extends State<_SpinRotator> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 12));
  @override
  void initState() { super.initState(); if (widget.spinning) _c.repeat(); }
  @override
  void didUpdateWidget(covariant _SpinRotator old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_c.isAnimating) _c.repeat();
    else if (!widget.spinning && _c.isAnimating) _c.stop();
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => RotationTransition(turns: _c, child: widget.child);
}
/// [xmusic] 2026-09-27 黑胶唱片：黑色盘面 + 凹槽纹 + 专辑封面(留边) + 反光 + 中心孔，
/// 播放时整体旋转；叠加识别卡针（播放落下搭在唱片上，暂停抬起）。
class _CdDisc extends StatelessWidget {
  const _CdDisc({
    super.key,
    required this.cover,
    required this.size,
    required this.spinning,
    this.rotating = true,
  });
  /// 专辑封面（已按 label 尺寸构建，label ≈ size*0.76）
  final Widget cover;
  /// 唱片直径
  final double size;
  /// 播放中（驱动卡针落下）
  final bool spinning;
  /// [xmusic v0.4.481] 盘面是否旋转（静态唱片 = false，播放中也不转）
  final bool rotating;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: size * 1.14,
      height: size * 1.14,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 环境光晕：主题色低透明度大光斑，让唱片浮在玻璃上
          Container(
            width: size * 1.14,
            height: size * 1.14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  theme.colorScheme.primary.withValues(alpha: 0.14),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.75],
              ),
            ),
          ),
          // 旋转的 CD 唱片（静态唱片：spinning && rotating = false，盘面静止）
          _SpinRotator(
            spinning: spinning && rotating,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // [xmusic v0.4.481] 半透明黑胶盘面：中心略透，能透出底层封面玻璃
                Container(
                  width: size, height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: [
                        Color(0xE61A1D24),
                        Color(0xC00D0F13),
                        Color(0xA80A0B0E),
                        Color(0xD90A0B0D),
                      ],
                      stops: [0.0, 0.34, 0.70, 1.0],
                    ),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 26,
                          offset: const Offset(0, 12)),
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 60,
                          spreadRadius: -6,
                          offset: const Offset(0, 18)),
                    ],
                  ),
                ),
                // 黑胶凹槽纹：双层明暗交替，靠近外圈更密
                Positioned.fill(
                  child: IgnorePointer(child: CustomPaint(painter: _VinylGroovesPainter(size: size))),
                ),
                // 中心标签金属亮环（包住封面边缘）
                Container(
                  width: size * 0.66,
                  height: size * 0.66,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16), width: 1.1),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 8,
                          spreadRadius: 1),
                    ],
                  ),
                ),
                // 专辑封面：居中并留出金属边 = CD 盘面
                Padding(
                  padding: EdgeInsets.all(size * 0.18),
                  child: ClipOval(child: cover),
                ),
                // 反光扫过（随唱片旋转）
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: const Alignment(-0.7, -1.0),
                          end: const Alignment(0.7, 1.0),
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.13),
                            Colors.transparent,
                          ],
                          stops: const [0.44, 0.52, 0.60],
                        ),
                      ),
                    ),
                  ),
                ),
                // [xmusic v0.4.481] 外缘高光圈：黑胶边缘的一圈反光，提升质感
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12), width: 1.4),
                      ),
                    ),
                  ),
                ),
                // 中心孔
                Container(
                  width: size * 0.055, height: size * 0.055,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF14161C)),
                ),
              ],
            ),
          ),
          // 识别卡针（不随唱片旋转，叠在唱片上）
          SizedBox(
            width: size, height: size,
            child: _Tonearm(spinning: spinning, discSize: size),
          ),
        ],
      ),
    );
  }
}
/// 黑胶唱片纹：同心凹槽细环（双层明暗交替 + 外缘加密）。
class _VinylGroovesPainter extends CustomPainter {
  _VinylGroovesPainter({required this.size});
  final double size;
  @override
  void paint(Canvas canvas, Size s) {
    final c = size / 2;
    final bright = Paint()
      ..color = const Color(0xFF7C8698).withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final dark = Paint()
      ..color = Colors.black.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    double r = size * 0.335;
    var flip = false;
    while (r < size * 0.485) {
      canvas.drawCircle(Offset(c, c), r, flip ? bright : dark);
      // 外圈间距更密，模拟真实黑胶压纹
      r += size * (0.0135 + 0.00012 * (r / size));
      flip = !flip;
    }
    // 标签区外缘两道细高光
    final edge = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    canvas.drawCircle(Offset(c, c), size * 0.330, edge);
    canvas.drawCircle(Offset(c, c), size * 0.3335, edge);
  }
  @override
  bool shouldRepaint(_VinylGroovesPainter old) => old.size != size;
}
/// 黑胶识别卡针：播放时落下搭在唱片上，暂停时抬起。
class _Tonearm extends StatefulWidget {
  const _Tonearm({super.key, required this.spinning, required this.discSize});
  final bool spinning;
  final double discSize;
  @override
  State<_Tonearm> createState() => _TonearmState();
}
class _TonearmState extends State<_Tonearm> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    reverseDuration: const Duration(milliseconds: 450),
  );
  late final Animation<double> _anim = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);
  @override
  void initState() { super.initState(); _c.value = widget.spinning ? 1.0 : 0.0; }
  @override
  void didUpdateWidget(covariant _Tonearm old) {
    super.didUpdateWidget(old);
    if (widget.spinning && _c.value < 1.0) _c.forward();
    else if (!widget.spinning && _c.value > 0.0) _c.reverse();
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(widget.discSize),
      painter: _TonearmPainter(lift: 1.0 - _anim.value),
    );
  }
}
class _TonearmPainter extends CustomPainter {
  _TonearmPainter({required this.lift});
  /// 0 = 落下(播放)，1 = 抬起(暂停)
  final double lift;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / 2;
    final r = size.width / 2;
    // 唱臂座：唱片右上方（真实黑胶唱机：曲臂从右后侧伸出）
    final pivot = Offset(c + r * 0.82, r * 0.10);
    // 针落点：唱片中心偏左上（半径 0.30r、角度 -0.55）
    const a = -0.55;
    final needle = Offset(c + r * 0.30 * math.cos(a), c + r * 0.30 * math.sin(a));
    // 抬起：暂停绕唱臂座抬起（针离开唱片朝右上），播放归位
    final liftRad = -lift * 0.55;
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(liftRad);
    final dx = needle.dx - pivot.dx;
    final dy = needle.dy - pivot.dy;
    final armLen = math.sqrt(dx * dx + dy * dy);
    canvas.rotate(math.atan2(dy, dx));
    // 臂：细长略带弧度（二次贝塞尔曲臂，更接近黑胶唱机）
    final armPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Color(0xFF2C3140), Color(0xFF565E70)],
      ).createShader(Rect.fromLTWH(0, -4, armLen, 8));
    final armPath = Path()
      ..moveTo(0, -2.8)
      ..quadraticBezierTo(armLen * 0.55, -5.0, armLen, -1.8)
      ..lineTo(armLen + r * 0.08, 2.2)
      ..quadraticBezierTo(armLen * 0.55, 3.2, 0, 2.8)
      ..close();
    canvas.drawPath(armPath, armPaint);
    // 针头（唱针）：臂末端小圆头，斜向唱片
    canvas.translate(armLen, 0);
    canvas.rotate(-0.7);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-7, -2.4, 18, 6.2), const Radius.circular(3)),
      Paint()..color = const Color(0xFF1A1D24),
    );
    canvas.drawCircle(const Offset(12, 0), 2.8, Paint()..color = const Color(0xFF8B93A5));
    canvas.restore();
    // 唱臂座（盖在最上层，随唱片尺寸缩放）
    canvas.drawCircle(pivot, r * 0.055, Paint()..color = const Color(0xFF3A4150));
    canvas.drawCircle(pivot, r * 0.028, Paint()..color = const Color(0xFF14161C));
  }
  @override
  bool shouldRepaint(_TonearmPainter old) => old.lift != lift;
}
/// 车机/大屏判定：横屏或最短边 >=480dp 均视为大屏（含竖屏车机），用于放大按钮/图标
bool _carUI(BuildContext context) =>
    isCarScreen(context) || MediaQuery.sizeOf(context).shortestSide >= 480;

/// 小玻璃圆钮（歌名行两侧：首页/返回）
class _MiniCornerButton extends StatelessWidget {
  const _MiniCornerButton({required this.icon, this.onTap, this.color, this.scale = 1.0});
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;
  final double scale;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Material(
          color: theme.colorScheme.surface.withValues(alpha: 0.18),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              // [xmusic] 2026-09-28 手机主页/返回也加大：56 容器 / 40 图标（对齐控制栏图标），车机 64/48
              // scale 由播放页高级参数驱动：首页/返回钮用「首页/返回图标大小」，侧栏钮用「侧栏图标大小」（默认 1.0 = 原样）
              width: (_carUI(context) ? 64 : 44) * scale,
              height: (_carUI(context) ? 64 : 44) * scale,
              child: Icon(icon,
                  size: (_carUI(context) ? 48 : 30) * scale,
                  color: color ?? theme.colorScheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
/// 玻璃面板：BackdropFilter 毛玻璃 + 半透明主题色 + 细描边（跟随深浅主题）。
/// 参考迪友桌面（eightbitlab BlurView）的毛玻璃卡片：模糊 + 通透 + 细边框。
class _GlassPanel extends StatelessWidget {
  const _GlassPanel({
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 22,
    this.blur = 12,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              // 深浅自适应：深色更沉稳、浅色更通透
              color: cs.surface.withValues(alpha: isDark ? 0.52 : 0.40),
              border: Border.all(
                color: cs.onSurface.withValues(alpha: isDark ? 0.16 : 0.10),
                width: 0.6,
              ),
              borderRadius: BorderRadius.circular(borderRadius),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.player, this.tvMode = false});

  final AudioPlayer player;
  final bool tvMode;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;

    return StreamBuilder<Duration?>(
      stream: widget.player.durationStream,
      builder: (context, durationSnap) {
        final total = durationSnap.data ?? Duration.zero;
        final maxMs =
            total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;

        return StreamBuilder<Duration>(
          stream: widget.player.positionStream,
          builder: (context, positionSnap) {
            final pos = positionSnap.data ?? Duration.zero;
            final value =
                (_dragMs ?? pos.inMilliseconds.toDouble()).clamp(0.0, maxMs);

            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 5,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
                  ),
                      child: widget.tvMode
                      ? TvSlider(
                          tapJumps: true,
                          value: value.toDouble(),
                          min: 0.0,
                          max: maxMs,
                          onChanged: (v) {
                            setState(() => _dragMs = v);
                          },
                          onCommit: (v) {
                            widget.player.seek(Duration(milliseconds: v.round()));
                            setState(() => _dragMs = null);
                          },
                        )
                      : Slider(
                          value: value.toDouble(),
                          max: maxMs,
                          onChanged: (v) => setState(() => _dragMs = v),
                          onChangeEnd: (v) {
                            widget.player.seek(Duration(milliseconds: v.round()));
                            setState(() => _dragMs = null);
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDuration(Duration(milliseconds: value.round())),
                          style: style?.copyWith(fontSize: 16)),
                      Text(formatDuration(total), style: style?.copyWith(fontSize: 16)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.controller,
    required this.settings,
    required this.compact,
    required this.tvMode,
    this.onShowQueue,
  });

  final PlayerController controller;
  final AppSettings settings;
  final bool compact;
  final bool tvMode;
  final VoidCallback? onShowQueue;

  @override
  Widget build(BuildContext context) {
    final gap = compact ? 20.0 : 20.0;
    // 播放界面布局自定义：控件间距 / 图标大小倍率（默认 1.0 = 原样）
    final ctrlGap = gap * settings.playerControlGapScale;
    // [xmusic] 2026-09-24 车机图标统一：左上角/右侧栏/控制栏图标尺寸全部一致（车机48/手机40）
    // 2026-11-28 去掉 iconScale 主倍率：控制栏图标只由「控制栏图标大小」(controlIcon) 控制
    final car = isCarScreen(context);
    final land = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final controlIconScale = settings.playerAdv('controlIcon');
    final playSize = (car ? (land ? 76.0 : 82.0) : 40.0) * controlIconScale;
    final navSize = (car ? (land ? 76.0 : 82.0) : 40.0) * controlIconScale;
    final sideIcon = (car ? 72.0 : 40.0) * controlIconScale;
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TvFocus(
          enabled: tvMode,
          onSelect: controller.cycleRepeat,
          child: IconButton(
            iconSize: sideIcon,
            tooltip: '播放模式',
            icon: Icon(switch (controller.repeat) {
              PlayMode.sequential => Icons.repeat_rounded,
              PlayMode.shuffle => Icons.shuffle_rounded,
              PlayMode.repeatOne => Icons.repeat_one_rounded,
            }),
            color: controller.repeat == PlayMode.sequential ? null : cs.primary,
            onPressed: controller.cycleRepeat,
          ),
        ),
        SizedBox(width: ctrlGap),
        TvFocus(
          enabled: tvMode,
          onSelect: controller.previous,
          child: IconButton.filledTonal(
            iconSize: navSize,
            style: IconButton.styleFrom(
              // 玻璃质感：半透明圆钮，浮在壁纸上
              backgroundColor: cs.primary.withValues(alpha: 0.16),
              foregroundColor: cs.onSurface,
              side: BorderSide(color: cs.primary.withValues(alpha: 0.10), width: 0.5),
            ),
            icon: const Icon(Icons.skip_previous_rounded),
            onPressed: controller.previous,
          ),
        ),
        SizedBox(width: ctrlGap),
        TvFocus(
          enabled: tvMode,
          onSelect: controller.togglePlay,
          child: IconButton.filled(
            iconSize: playSize,
            style: IconButton.styleFrom(
              backgroundColor: cs.primary,
              shadowColor: cs.shadow.withValues(alpha: 0.35),
              elevation: 4,
            ),
            icon: Icon(controller.playing
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded),
            onPressed: controller.togglePlay,
          ),
        ),
        SizedBox(width: ctrlGap),
        TvFocus(
          enabled: tvMode,
          onSelect: controller.hasNext ? controller.next : null,
          child: IconButton.filledTonal(
            iconSize: navSize,
            style: IconButton.styleFrom(
              backgroundColor: cs.primary.withValues(alpha: 0.16),
              foregroundColor: cs.onSurface,
              side: BorderSide(color: cs.primary.withValues(alpha: 0.10), width: 0.5),
            ),
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: controller.hasNext ? controller.next : null,
          ),
        ),
        SizedBox(width: ctrlGap),
        TvFocus(
          enabled: tvMode,
          onSelect: onShowQueue,
          child: IconButton(
            iconSize: sideIcon,
            tooltip: '播放列表',
            icon: const Icon(Icons.queue_music_rounded),
            onPressed: onShowQueue,
          ),
        ),
      ],
    );
  }
}


/// 播放页单例入口：栈中已存在播放页则归一到最上层（不重复 push），
/// 否则 push 一层。避免从不同列表反复点歌把播放页堆叠多层（“返回要两次”）。
Future<void> openPlayerPage(
  BuildContext context, {
  required AppSettings settings,
  required PlayerController controller,
}) async {
  final nav = Navigator.of(context);
  if (PlayerPage._stackCount > 0) {
    nav.popUntil(
        (r) => r.isFirst || r.settings.name == PlayerPage.routeName);
    return;
  }
  await nav.push(MaterialPageRoute(
    settings: const RouteSettings(name: PlayerPage.routeName),
    builder: (_) => PlayerPage(settings: settings, controller: controller),
  ));
}


/// 歌名滚动组件：文本超出可用宽度时循环左右滚动展示（不超出则普通省略号文本）。
class _MarqueeText extends StatefulWidget {
  const _MarqueeText(this.text,
      {super.key, this.style, this.textAlign = TextAlign.start, this.maxWidth, this.span,
      this.shrinkWrap = false});
  final String text;
  final TextStyle? style;
  /// 可选富文本（如歌名/歌手不同字号）；提供后优先于 [text]/[style]。
  final InlineSpan? span;
  final TextAlign textAlign;
  /// 确定的可视宽度；不传则用父约束。传明确宽度可避免 LayoutBuilder 拿到不准确的约束。
  final double? maxWidth;
  /// true=短文本按实际宽度收缩包裹（首页/返回↔歌名簇布局需要），false=撑满可用宽度。
  final bool shrinkWrap;
  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final ScrollController _s;
  @override
  void initState() {
    super.initState();
    _s = ScrollController();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))
      ..addListener(_tick)
      ..repeat();
  }
  void _tick() {
    if (!mounted || !_s.hasClients) return;
    // maxScrollExtent 由 SingleChildScrollView 实际布局算出（真实文本宽-视口宽）：
    // 长文本 >0 → 真实滚动、尾部必然滚入；短文本 <=0 → 静止完整显示，不滚动
    _s.jumpTo(_s.position.maxScrollExtent * _c.value);
  }
  @override
  void dispose() {
    _s.dispose();
    _c.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, cons) {
      final tp = TextPainter(
        text: widget.span ?? TextSpan(text: widget.text, style: widget.style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(ctx),
      )..layout();
      final boxW = widget.maxWidth != null
          ? widget.maxWidth!
          : (cons.maxWidth.isFinite
              ? cons.maxWidth
              : (MediaQuery.sizeOf(ctx).width * 0.86));
      if (boxW <= 0) return const SizedBox.shrink();
      // 短文本（能完整显示）：不滚动，按 textAlign 对齐（居中则真正居中），完整展示
      if (tp.width <= boxW) {
        final t = Text.rich(
            widget.span ?? TextSpan(text: widget.text, style: widget.style),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            textAlign: widget.textAlign);
        return widget.shrinkWrap
            ? SizedBox(width: tp.width, child: t)
            : Align(
                alignment: widget.textAlign == TextAlign.center
                    ? Alignment.center
                    : Alignment.centerLeft,
                child: t);
      }
      return ClipRect(
        child: SizedBox(
          width: boxW,
          height: tp.height,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            controller: _s,
            child: Text.rich(
                widget.span ?? TextSpan(text: widget.text, style: widget.style),
                maxLines: 1,
                softWrap: false,
                textAlign: widget.textAlign),
          ),
        ),
      );
    });
  }
}
