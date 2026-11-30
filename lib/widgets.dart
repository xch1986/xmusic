import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'subsonic.dart';
import 'settings.dart';

/// 车机屏判定：横屏且最短边 >= 480dp（比亚迪等车机横屏大屏）。
/// 车机上文字等比放大，避免"手机上正常、车机上显小"。
bool isCarScreen(BuildContext context) {
  final s = MediaQuery.of(context).size;
  // 大屏（横竖）都按车机处理：比亚迪车机横屏/竖屏均为大屏，竖屏也走车机 UI
  return s.shortestSide >= 480;
}

/// 大屏字体放大系数：车机横屏大屏 1.35x；竖屏大屏(最短边>=480dp，如车机竖屏/平板) 1.25x；手机 1.0x。
double bigScreenTextScale(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  if (s.shortestSide >= 480) return 1.35;
  return 1.0;
}

/// 大屏字体放大包装：车机横屏1.35x / 竖屏大屏1.25x，手机原样。
class BigScreenText extends StatelessWidget {
  const BigScreenText({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final scale = bigScreenTextScale(context);
    if (scale <= 1.0) return child;
    // 外层（main.dart 全局大屏放大）已放大则不重复，避免双重放大
    final cur = mq.textScaler.scale(14) / 14;
    if (cur >= 1.15) return child;
    return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(scale)), child: child);
  }
}

/// Cover art loaded from the server (or a direct URL), with a neutral
/// placeholder. Colors come from the current theme only — nothing is
/// extracted from the art.
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.client,
    required this.coverId,
    this.coverUrl,
    this.size,
    this.radius = 12,
    this.requestSize = 600,
  });

  final SubsonicClient? client;
  final String? coverId;
  final String? coverUrl;
  final double? size;
  final double radius;
  final int requestSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // A direct URL wins over a server cover id (external songs).
    final url = coverUrl?.isNotEmpty == true
        ? Uri.parse(coverUrl!)
        : client?.coverUrl(coverId, size: requestSize);

    final placeholder = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.music_note_rounded, color: cs.onSurfaceVariant),
      ),
    );

    // 只按显示尺寸解码：车机长列表若把 600px 原图整张留在内存，
    // 100 首封面能吃掉上百 MB。缩略场景一律限制到 256px 以内。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final int decodePx = (((size ?? 96) * dpr).round()).clamp(48, 256).toInt();
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: url == null
            ? placeholder
            : (url.scheme == 'file'
                // 本地封面（file://）：直接用 Image.file 渲染，不走网络缓存
                ? Image.file(
                    File(url.toFilePath()),
                    fit: BoxFit.cover,
                    cacheWidth: decodePx,
                    cacheHeight: decodePx,
                    errorBuilder: (_, __, ___) => placeholder,
                  )
                : CachedNetworkImage(
                    imageUrl: url.toString(),
                    fit: BoxFit.cover,
                    memCacheWidth: decodePx,
                    memCacheHeight: decodePx,
                    fadeInDuration: const Duration(milliseconds: 200),
                    fadeOutDuration: const Duration(milliseconds: 200),
                    httpHeaders: _imgHeaders(url.toString()),
                    errorWidget: (_, __, ___) => placeholder,
                    placeholder: (_, __) => placeholder,
                  )),
      ),
    );
  }
}

/// Album cover card used in grids and horizontal lists.
class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.album,
    required this.client,
    required this.onTap,
    this.width,
  });

  final Album album;
  final SubsonicClient? client;
  final VoidCallback onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final w = width ?? 140.0;
    return SizedBox(
      width: w,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverImage(
              client: client,
              coverId: album.coverArt,
              size: w,
              radius: 12,
              requestSize: 360,
            ),
            const SizedBox(height: 6),
            Text(album.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall),
            Text(album.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Song 不可变，收藏状态变化后用它重建一首歌。
Song withStarred(Song s, bool v) => Song(
      id: s.id,
      title: s.title,
      artist: s.artist,
      album: s.album,
      albumId: s.albumId,
      durationSec: s.durationSec,
      coverArt: s.coverArt,
      starred: v,
      coverUrl: s.coverUrl,
      streamUrl: s.streamUrl,
      fromExternal: s.fromExternal,
      externalSource: s.externalSource,
    );

/// A tappable song row with cover, title, artist, duration and a play button.
/// 过滤演唱会/现场/Live 版本歌曲（全局歌曲列表统一过滤）
bool isLiveOrConcert(String? title) {
  if (title == null || title.isEmpty) return false;
  final t = title.toLowerCase();
  return t.contains('演唱会') || t.contains('现场') || t.contains('live');
}

class SongTile extends StatefulWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.client,
    required this.onTap,
    this.trailing,
    this.showAlbum = false,
    this.leading,
    this.onFavorite,
    this.onBlacklist,
    this.blacklisted = false,
    this.onDelete,
    this.compact = false,
    this.textScale = 1.0,
    this.tvMode = false,
  });

  final Song song;
  final SubsonicClient? client;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showAlbum;
  final Widget? leading;
  /// 收藏回调（提供则左滑露出收藏按钮）
  final VoidCallback? onFavorite;
  /// 黑名单回调（提供则左滑露出黑名单按钮）
  final VoidCallback? onBlacklist;
  /// 当前是否已加入黑名单（黑名单按钮高亮）
  final bool blacklisted;
  /// 删除回调（提供则左滑露出删除按钮）
  final VoidCallback? onDelete;
  /// 紧凑列表模式：显式字号与行高，脱离全局大屏 1.5x 文字缩放。
  final bool compact;
  /// 列表文字缩放（由设置项 listTextScale 提供）。
  final double textScale;
  /// TV 模式：列表项获得焦点边框，方向键可导航、OK 激活（触发 onTap）。
  final bool tvMode;

  @override
  State<SongTile> createState() => _SongTileState();
}

class _SongTileState extends State<SongTile> {
  double _dx = 0;
  static const double _minDx = -144;

  bool get _enabled =>
      widget.onFavorite != null ||
      widget.onBlacklist != null ||
      widget.onDelete != null;

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.compact;
    final tile = ListTile(
      dense: c,
      visualDensity: c ? const VisualDensity(horizontal: 0, vertical: -2) : null,
      contentPadding: c
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 0)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: widget.leading ??
          CoverImage(
            client: widget.client,
            coverId: widget.song.coverArt,
            coverUrl: widget.song.coverUrl,
            size: widget.tvMode ? 56 : (c ? 40 : 44),
            radius: 8,
            requestSize: 120,
          ),
      title: Text(widget.song.title ?? '',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: c ? TextStyle(fontSize: 16 * widget.textScale, height: 1.1) : null),
      subtitle: Text(
        widget.showAlbum
            ? '${widget.song.artist ?? ''} · ${widget.song.album ?? ''}'
            : (widget.song.artist ?? '未知'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: c ? TextStyle(fontSize: 12.5 * widget.textScale, height: 1.1) : null,
      ),
      trailing: widget.trailing ??
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.song.durationSec != null)
                Text(formatDuration(Duration(seconds: widget.song.durationSec!)),
                    style: (c
                            ? TextStyle(fontSize: 12 * widget.textScale)
                            : theme.textTheme.bodySmall)
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              SizedBox(width: c ? 4 : 8),
              Icon(Icons.play_circle_outline,
                  size: c ? 22 : 24,
                  color: theme.colorScheme.primary),
            ],
          ),
      onTap: () {
        if (_dx < -20) {
          _close();
        } else {
          widget.onTap();
        }
      },
    );
    final Widget built = !c
        ? tile
        : MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.0)),
            child: tile,
          );
    // TV 模式：列表项获得焦点边框，方向键可导航、OK 激活（触发 onTap）。
    if (widget.tvMode) {
      return TvFocus(onSelect: widget.onTap, child: built);
    }
    return built;
  }

  void _close() => setState(() => _dx = 0);

  Widget _swipeBtn(IconData icon, Color color, VoidCallback onTap,
      {bool active = false}) {
    return GestureDetector(
      onTap: () {
        onTap();
        _close();
      },
      child: Container(
        width: 48,
        color: color.withValues(alpha: active ? 0.85 : 0.65),
        alignment: Alignment.center,
        child: Icon(icon, color: Colors.white, size: 24),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 全局过滤：演唱会/现场/Live 版本歌曲不展示（列表项高度为 0，不占位不空行）
    if (isLiveOrConcert(widget.song.title)) {
      return const SizedBox.shrink();
    }
    if (!_enabled) return _content(context);
    final theme = Theme.of(context);
    return Stack(
      children: [
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          child: IgnorePointer(
            // 未左滑开时按钮不可点也不可见（AnimatedOpacity 0），
            // 左滑（_dx<0）才渐显——既保留"左滑露出"交互，又不让按钮平时透出透明列表项。
            ignoring: _dx >= -20,
            child: AnimatedOpacity(
              opacity: _dx < -20 ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 150),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onFavorite != null)
                    _swipeBtn(
                        widget.song.starred
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        Colors.redAccent,
                        widget.onFavorite!,
                        active: widget.song.starred),
                  if (widget.onBlacklist != null)
                    _swipeBtn(Icons.heart_broken_rounded, Colors.orange,
                        widget.onBlacklist!,
                        active: widget.blacklisted),
                  if (widget.onDelete != null)
                    _swipeBtn(Icons.delete_outline_rounded, Colors.blueGrey,
                        widget.onDelete!),
                ],
              ),
            ),
          ),
        ),
        GestureDetector(
          onHorizontalDragUpdate: (d) {
            setState(() => _dx = (_dx + d.delta.dx).clamp(_minDx, 0.0));
          },
          onHorizontalDragEnd: (_) {
            setState(() => _dx = _dx < -48 ? _minDx : 0);
          },
          child: Transform.translate(
            offset: Offset(_dx, 0),
            child: Container(
              // 透明底：列表项不再是白色瓷砖，露出页面封面玻璃背景
              // （此前 colorScheme.surface=纯白 255 是"详情页/播放列表背景发白"的根源）
              color: Colors.transparent,
              child: _content(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// Section header with an optional action button.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
      child: Row(
        children: [
          Text(title, style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700)),
          const Spacer(),
          if (actionLabel != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

String formatDuration(Duration d) {
  final m = d.inMinutes.remainder(100).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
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

/// TV（遥控器）焦点包装：给任意子组件加焦点边框，方向键可导航，
/// OK/确认键（Enter/Select）触发 onSelect；获得焦点时自动滚动进视野。
/// enabled=false 时原样返回 child（车机/手机零开销、行为不变）。
class TvFocus extends StatefulWidget {
  const TvFocus({
    super.key,
    required this.child,
    this.enabled = true,
    this.onSelect,
    this.autofocus = false,
    this.focusNode,
  });

  final Widget child;
  final bool enabled;
  final VoidCallback? onSelect;
  final bool autofocus;
  /// 外部焦点节点（可选）：用于把焦点交给指定控件（如 OK 大类进小类）。
  /// 传入时由调用方创建与 dispose。
  final FocusNode? focusNode;

  @override
  State<TvFocus> createState() => _TvFocusState();
}

class _TvFocusState extends State<TvFocus> {
  late final FocusNode _focusNode;
  bool _ownNode = true;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
      _ownNode = false;
    } else {
      _focusNode = FocusNode();
    }
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!mounted) return;
    final f = _focusNode.hasFocus;
    if (f == _focused) return;
    setState(() => _focused = f);
    if (f) {
      // 获得焦点时滚动进视野，长列表不会跑出屏幕
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(context,
            alignment: 0.5, duration: const Duration(milliseconds: 250));
      });
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    if (_ownNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final cs = Theme.of(context).colorScheme;
    // Actions 捕获 OK/确认键（Enter/Select 默认映射为 ActivateIntent）。
    // Focus 提供焦点节点并绘制焦点边框；descendantsAreFocusable=false
    // 让子组件（IconButton/ListTile）不单独成为焦点停靠点，整块只有一个焦点。
    // 触摸两步确认：TV 模式下用 AbsorbPointer 吞掉 child 原本的一点即执行，
    // 由外层 Listener 接管——第一下只请求焦点（亮框），第二下才执行 onSelect；
    // 遥控器 OK 走 Actions/ActivateIntent，不经过指针链路，仍直接执行 onSelect。
    return Actions(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<Intent>(
          onInvoke: (_) {
            widget.onSelect?.call();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        descendantsAreFocusable: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _focusNode.requestFocus();
            widget.onSelect?.call();
          },
          child: AbsorbPointer(
            absorbing: true,
            child: Container(
              decoration: _focused
                  ? BoxDecoration(
                      border: Border.all(color: cs.primary, width: 3),
                      borderRadius: BorderRadius.circular(10),
                    )
                  : null,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// TV 应用内软键盘：Android TV 系统输入法常不弹出（小米电视等），
/// 用自绘键盘 + 遥控器方向键/OK 输入；点「完成」把文本写回 controller。
Future<void> showTvKeyboard(
  BuildContext context,
  TextEditingController controller, {
  String label = '',
  bool obscure = false,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      String text = controller.text;
      bool upper = true;
      bool symbols = false;
      bool first = true;

      Widget keyBtn(String caption, VoidCallback onTap, {bool wide = false}) {
        final k = TvFocus(
          enabled: true,
          autofocus: first,
          onSelect: onTap,
          child: Container(
            height: 54,
            margin: const EdgeInsets.all(3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(caption,
                style: TextStyle(fontSize: 22, color: cs.onSurface)),
          ),
        );
        if (first) first = false;
        return Expanded(flex: wide ? 2 : 1, child: k);
      }

      return Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: StatefulBuilder(
            builder: (context, setState) {
              void ins(String s) {
                text += s;
                setState(() {});
              }

              final letters = [
                ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
                ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
                ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
                ['z', 'x', 'c', 'v', 'b', 'n', 'm', ',', '.'],
              ];
              final syms = [
                [':', '/', '.', '-', '_', '@', '#', r'$'],
                ['%', '^', '&', '*', '(', ')', '+', '='],
                ['?', '!', "'", '"', ';', '<', '>', '~'],
                ['[', ']', '{', '}', '|', '#', '%', '&'],
              ];
              final rows = symbols ? syms : letters;
              return Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Icon(Icons.keyboard_rounded, color: cs.primary),
                      const SizedBox(width: 8),
                      Text(label.isEmpty ? '输入' : label,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(ctx).pop()),
                    ]),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border.all(color: cs.outlineVariant),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        text.isEmpty
                            ? '…'
                            : (obscure ? '•' * text.length : text),
                        style: TextStyle(fontSize: 22, color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...rows.map((row) => Row(
                          children: row.map((ch) {
                            final shown =
                                (!symbols && upper && ch.length == 1 &&
                                        ch.codeUnitAt(0) >= 97 &&
                                        ch.codeUnitAt(0) <= 122)
                                    ? ch.toUpperCase()
                                    : ch;
                            return keyBtn(shown, () => ins(shown));
                          }).toList(),
                        )),
                    Row(children: [
                      if (!symbols)
                        keyBtn(upper ? '小写' : '大写', () {
                          upper = !upper;
                          setState(() {});
                        }),
                      keyBtn(symbols ? 'ABC' : '符号', () {
                        symbols = !symbols;
                        setState(() {});
                      }),
                      keyBtn('空格', () => ins(' '), wide: true),
                      keyBtn('退格', () {
                        if (text.isNotEmpty) {
                          text = text.substring(0, text.length - 1);
                          setState(() {});
                        }
                      }),
                      keyBtn('完成', () {
                        controller.text = text;
                        Navigator.of(ctx).pop();
                      }, wide: true),
                    ]),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
}

/// TV 专用滑块：左右键调值、上下键交给系统焦点导航移出（解决裸 Slider
/// 吞掉方向键导致焦点卡死的问题）；获焦显示边框。触摸拖动保持可用。
class TvSlider extends StatefulWidget {
  const TvSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.label,
    this.tapJumps = false,
    this.onCommit,
  });
  final double value;
  final double min;
  final double max;
  /// 值变化回调（拖动中内部 ~80ms 节流 + 交互结束必定回调最终值）。
  final ValueChanged<double> onChanged;
  final int? divisions;
  final String? label;
  /// true=点按轨道跳值（进度条用）；false=点按仅选中该调整项、拖动才调值（防误触）。
  final bool tapJumps;
  /// 交互结束（拖动抬起/点按跳值）时的最终提交（如进度条 seek）；不传则调用 [onChanged]。
  final ValueChanged<double>? onCommit;

  @override
  State<TvSlider> createState() => _TvSliderState();
}

class _TvSliderState extends State<TvSlider> {
  final FocusNode _fn = FocusNode();
  bool _focused = false;
  bool _selected = false; // 触摸点击选中（不改值）
  double _dragBase = 0; // 拖动起始值（相对位移调值，点一下不会跳）
  double _dragDx = 0; // 累计水平位移
  double? _dragValue; // 拖动中的本地值：仅本控件 setState，避免整面板重建导致卡顿
  bool _dragging = false;
  DateTime _lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _fn.addListener(() {
      if (mounted && _fn.hasFocus != _focused) {
        setState(() => _focused = _fn.hasFocus);
      }
    });
  }

  @override
  void dispose() {
    _fn.dispose();
    super.dispose();
  }

  double get _step => widget.divisions != null
      ? (widget.max - widget.min) / widget.divisions!
      : (widget.max - widget.min) / 50.0;

  double get _shown =>
      (_dragValue ?? widget.value).clamp(widget.min, widget.max).toDouble();

  // 拖动过程节流回调（~80ms），避免每个指针像素都写设置/重建整面板
  void _emit(double v, {bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastEmit).inMilliseconds < 80) return;
    _lastEmit = now;
    widget.onChanged(v.clamp(widget.min, widget.max).toDouble());
  }

  void _finish(double v) {
    final out = v.clamp(widget.min, widget.max).toDouble();
    _lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
    (widget.onCommit ?? widget.onChanged)(out);
    if (mounted) setState(() => _dragValue = null);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget slider = Slider(
      value: _shown,
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions,
      label: widget.label,
      onChanged: widget.tapJumps
          ? (v) {
              setState(() => _dragValue = v);
              _emit(v);
            }
          : (_) {},
      onChangeEnd: widget.tapJumps ? (v) => _finish(v) : null,
    );
    if (!widget.tapJumps) {
      // 防误触：点按仅选中（高亮该调整项）不改值；拖动用原始指针事件（无滑动阈值迟滞）按相对位移调值
      slider = Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          _dragBase = _shown;
          _dragDx = 0;
          _dragging = false;
        },
        onPointerMove: (e) {
          _dragDx += e.delta.dx;
          if (!_dragging) {
            if (_dragDx.abs() < 2) return;
            _dragging = true;
            setState(() => _selected = true);
          }
          final w = context.size?.width ?? 240.0;
          final range = widget.max - widget.min;
          final v = (_dragBase + (_dragDx / w) * range)
              .clamp(widget.min, widget.max)
              .toDouble();
          setState(() => _dragValue = v);
          _emit(v);
        },
        onPointerUp: (_) {
          if (!_dragging) {
            setState(() => _selected = !_selected);
            return;
          }
          _finish(_shown);
        },
        onPointerCancel: (_) {
          if (_dragging) _finish(_shown);
        },
        child: AbsorbPointer(child: slider),
      );
    }
    return Focus(
      focusNode: _fn,
      descendantsAreFocusable: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            widget.onChanged(
                (_shown - _step).clamp(widget.min, widget.max).toDouble());
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            widget.onChanged(
                (_shown + _step).clamp(widget.min, widget.max).toDouble());
            return KeyEventResult.handled;
          }
        }
        // 上下键不消费，交给系统默认焦点导航移动到其它项
        return KeyEventResult.ignored;
      },
      child: Container(
        decoration: (_focused || _selected)
            ? BoxDecoration(
                border: Border.all(color: cs.primary, width: 2),
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: slider,
      ),
    );
  }
}

// ===== 局域网配置推送 =====
// 手机与车机/电视同一局域网时，把 NAS / Navidrome 配置直接推送到目标设备。
// 协议：UDP 广播到 kLanPushPort，包体 = kLanPushMagic + "\n" + JSON。
// 发送端连发 3 次防丢包；接收端校验魔数后弹确认框，用户点「应用」才写配置。

const int kLanPushPort = 47820;
const String kLanPushMagic = 'XMPUSH1';

/// 发送配置推送：payload 为 {"subsonic":{...},"webdav":{...}}（只带已配置段）。
/// 连发 3 次、间隔 150ms，返回实际发送次数（0 = socket 创建失败）。
Future<int> sendLanConfigPush(Map<String, dynamic> payload) async {
  final data = utf8.encode('$kLanPushMagic\n${jsonEncode(payload)}');
  RawDatagramSocket? sock;
  try {
    sock = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4, 0, reuseAddress: true,
    );
    sock.broadcastEnabled = true;
    for (var i = 0; i < 3; i++) {
      sock.send(data, InternetAddress('255.255.255.255'), kLanPushPort);
      if (i < 2) await Future.delayed(const Duration(milliseconds: 150));
    }
    return 3;
  } catch (_) {
    return 0;
  } finally {
    sock?.close();
  }
}

/// 局域网配置推送接收器：常驻监听 kLanPushPort，
/// 收到合法包后经 onPayload 回调上抛（由 UI 层弹确认框）。
class LanPushReceiver {
  LanPushReceiver({required this.onPayload});

  /// 收到合法推送包时回调（JSON 已解码为 Map）。
  final void Function(Map<String, dynamic> payload) onPayload;

  RawDatagramSocket? _sock;
  StreamSubscription<RawSocketEvent>? _sub;
  final Set<String> _localAddrs = {};

  Future<void> start() async {
    await _cacheLocalAddrs();
    try {
      _sock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4, kLanPushPort, reuseAddress: true,
      );
    } catch (_) {
      return;
    }
    _sub = _sock!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _sock!.receive();
      if (dg == null) return;
      if (_localAddrs.contains(dg.address.address)) return;
      final text = utf8.decode(dg.data, allowMalformed: true);
      if (!text.startsWith('$kLanPushMagic\n')) return;
      try {
        final map = jsonDecode(text.substring(kLanPushMagic.length + 1));
        if (map is Map) {
          onPayload(map.cast<String, dynamic>());
        }
      } catch (_) {}
    });
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _sock?.close();
    _sock = null;
  }

  Future<void> _cacheLocalAddrs() async {
    try {
      final ifs = await NetworkInterface.list(
        includeLoopback: false, type: InternetAddressType.IPv4,
      );
      for (final ni in ifs) {
        for (final a in ni.addresses) {
          _localAddrs.add(a.address);
        }
      }
    } catch (_) {}
  }
}


/// Web 配置服务器：手机浏览器访问 http://<设备IP>:8765 填写配置。
/// 参考电视软件配网方式，支持 Navidrome + NAS/WebDAV 配置。
class WebConfigServer {
  HttpServer? _server;
  final AppSettings settings;
  final void Function(String message)? onLog;

  WebConfigServer({required this.settings, this.onLog});

  bool get running => _server != null;
  int get port => 8765;

  /// 启动服务器，返回 http://<ip>:<port>
  Future<String> start() async {
    if (_server != null) return _url;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen(_handleRequest, onError: (e) => onLog?.call('服务器错误: $e'));
    final ip = await _getLocalIp();
    final url = 'http://$ip:$port';
    onLog?.call('Web 配置已启动: $url');
    return url;
  }

  void stop() {
    _server?.close(force: true);
    _server = null;
    onLog?.call('Web 配置已停止');
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        req.response.headers.contentType = ContentType.html;
        req.response.write(_buildHtml());
      } else if (req.method == 'POST' && path == '/config') {
        final body = await utf8.decoder.bind(req).join();
        await _applyConfig(body);
        req.response.headers.contentType = ContentType.html;
        req.response.write('<html><body style="font-family:sans-serif;text-align:center;padding:40px"><h2>\u2705 配置已保存</h2><p>可以关闭此页面</p></body></html>');
      } else {
        req.response.statusCode = 404;
        req.response.write('Not Found');
      }
    } catch (e) {
      req.response.statusCode = 500;
      req.response.write('Error: $e');
    }
    await req.response.close();
  }

  Future<void> _applyConfig(String body) async {
    final j = jsonDecode(body) as Map<String, dynamic>;
    final sub = (j['subsonic'] as Map?)?.cast<String, dynamic>();
    if (sub != null && (sub['url'] ?? '').toString().isNotEmpty) {
      final salt = SubsonicClient.randomSalt();
      final token = SubsonicClient.makeToken((sub['pass'] ?? '').toString(), salt);
      await settings.saveLoginRaw(
        (sub['url'] ?? '').toString().trim(),
        (sub['user'] ?? '').toString().trim(),
        salt,
        token,
      );
      onLog?.call('Navidrome 配置已保存: ${sub['user']}@${sub['url']}');
    }
    final dav = (j['webdav'] as Map?)?.cast<String, dynamic>();
    if (dav != null && (dav['url'] ?? '').toString().isNotEmpty) {
      await settings.setWebdav(
        (dav['url'] ?? '').toString().trim(),
        (dav['user'] ?? '').toString().trim(),
        (dav['pass'] ?? '').toString(),
        path: (dav['path'] ?? '').toString().trim(),
        name: (dav['name'] ?? '').toString().trim(),
      );
      onLog?.call('NAS 配置已保存: ${dav['url']}');
    }
  }

  String _buildHtml() {
    return '<!DOCTYPE html>'
      '<html lang="zh">'
      '<head><meta charset="UTF-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1.0">'
      '<title>xmusic \u914d\u7f6e</title>'
      '<style>'
      '*{box-sizing:border-box;margin:0;padding:0}'
      'body{font-family:sans-serif;background:#1a1a2e;color:#eee;padding:16px;max-width:600px;margin:0 auto}'
      'h1{font-size:20px;text-align:center;margin:16px 0;color:#e94560}'
      'h2{font-size:16px;margin:20px 0 10px;padding-bottom:6px;border-bottom:1px solid #333}'
      'label{display:block;margin:12px 0 4px;font-size:14px;color:#aaa}'
      'input{width:100%;padding:10px 12px;border:1px solid #444;border-radius:8px;background:#16213e;color:#eee;font-size:15px}'
      'input:focus{outline:none;border-color:#e94560}'
      'button{width:100%;padding:14px;margin:24px 0 8px;border:none;border-radius:10px;background:#e94560;color:#fff;font-size:17px;font-weight:700;cursor:pointer}'
      '.note{font-size:12px;color:#666;text-align:center;margin-top:12px}'
      '</style></head><body>'
      '<h1>\ud83c\udfb5 xmusic \u8bbe\u5907\u914d\u7f6e</h1>'
      '<h2>Navidrome \u670d\u52a1\u5668</h2>'
      '<label>\u670d\u52a1\u5668\u5730\u5740</label><input id="sub_url" placeholder="http://192.168.1.100:4533">'
      '<label>\u7528\u6237\u540d</label><input id="sub_user">'
      '<label>\u5bc6\u7801</label><input id="sub_pass" type="password">'
      '<h2>NAS / WebDAV</h2>'
      '<label>\u5730\u5740</label><input id="dav_url" placeholder="http://192.168.1.100:5005">'
      '<label>\u7528\u6237\u540d</label><input id="dav_user">'
      '<label>\u5bc6\u7801</label><input id="dav_pass" type="password">'
      '<label>\u8def\u5f84</label><input id="dav_path" placeholder="/music">'
      '<label>\u663e\u793a\u540d\u79f0</label><input id="dav_name">'
      '<button onclick="submit()">\u63d0\u4ea4\u914d\u7f6e</button>'
      '<p class="note">\u63d0\u4ea4\u540e\u76f4\u63a5\u5199\u5165\u8bbe\u5907</p>'
      '<script>'
      'function submit(){'
      'var v=function(id){return document.getElementById(id).value.trim()};'
      'var d={subsonic:{url:v("sub_url"),user:v("sub_user"),pass:document.getElementById("sub_pass").value},'
      'webdav:{url:v("dav_url"),user:v("dav_user"),pass:document.getElementById("dav_pass").value,path:v("dav_path"),name:v("dav_name")}};'
      'if(!d.subsonic.url && !d.webdav.url){alert("\u8bf7\u81f3\u5c11\u586b\u5199\u4e00\u9879");return;}'
      'fetch("/config",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(d)})'
      '.then(function(r){return r.text()}).then(function(h){document.open();document.write(h);document.close()})'
      '.catch(function(e){alert("\u63d0\u4ea4\u5931\u8d25: "+e)})}'
      '</script></body></html>';
  }

  Future<String> _getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
          includeLinkLocal: false, type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  String get _url {
    return 'http://$_localIpCache:$port';
  }

  String? _localIpCache;
  Future<String> get _localIp async {
    _localIpCache ??= await _getLocalIp();
    return _localIpCache!;
  }
}
