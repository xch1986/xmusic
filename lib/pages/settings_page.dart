import 'dart:io';

import '../toast.dart';
import '../widgets.dart';



import 'package:flutter/material.dart';

import 'package:audio_service/audio_service.dart';

import 'package:permission_handler/permission_handler.dart';



import '../app_version.dart';

import '../permissions.dart';

import '../player_controller.dart';

import '../settings.dart';

import '../external_api.dart';

import '../widgets.dart';

import 'login_page.dart';



class SettingsPage extends StatelessWidget {

  const SettingsPage({

    super.key,

    required this.settings,

    required this.controller,

  });



  final AppSettings settings;

  final PlayerController controller;



  void _showWebdavDialog(BuildContext context) {

    final urlCtl = TextEditingController(text: settings.webdavUrl);

    final userCtl = TextEditingController(text: settings.webdavUser);

    final passCtl = TextEditingController(text: settings.webdavPass);

    final pathCtl = TextEditingController(text: settings.webdavPath);

    final nameCtl = TextEditingController(text: settings.webdavName);

    _showAppDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        title: const Text('WebDAV (NAS)'),

        content: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            TextField(

              controller: urlCtl,

              keyboardType: TextInputType.url,

              readOnly: settings.tvMode,

              onTap: settings.tvMode ? () => showTvKeyboard(context, urlCtl, label: 'WebDAV 地址') : null,

              decoration: const InputDecoration(labelText: 'WebDAV 地址', isDense: true),

            ),

            TextField(controller: userCtl, readOnly: settings.tvMode, onTap: settings.tvMode ? () => showTvKeyboard(context, userCtl, label: '用户名') : null, decoration: const InputDecoration(labelText: '用户名', isDense: true)),

            TextField(controller: passCtl, obscureText: true, readOnly: settings.tvMode, onTap: settings.tvMode ? () => showTvKeyboard(context, passCtl, label: '密码', obscure: true) : null, decoration: const InputDecoration(labelText: '密码', isDense: true)),

            TextField(controller: pathCtl, readOnly: settings.tvMode, onTap: settings.tvMode ? () => showTvKeyboard(context, pathCtl, label: '下载路径') : null, decoration: const InputDecoration(labelText: '下载路径（如 /Music/）', isDense: true)),

            TextField(controller: nameCtl, readOnly: settings.tvMode, onTap: settings.tvMode ? () => showTvKeyboard(context, nameCtl, label: 'NAS 名称') : null, decoration: const InputDecoration(labelText: 'NAS 名称（如 飞牛）', isDense: true)),

          ],

        ),

        actions: [

          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),

          FilledButton(

            onPressed: () {

              settings.setWebdav(urlCtl.text, userCtl.text, passCtl.text, path: pathCtl.text, name: nameCtl.text);

              Navigator.of(ctx).pop();

            },

            child: const Text('保存'),

          ),

        ],

      ),

    );

  }





  /// 取色弹窗文字细描边：弹窗内白字在浅色/自定义背景上可读（不压字）

  static TextStyle _stroke(TextStyle? base) => (base ?? const TextStyle());

  /// [xmusic v0.4.478] 二级菜单统一：半透明 88% + 屏蔽车机字体放大 + 限高屏幕 50%。
  Future<T?> _showAppDialog<T>({
    required BuildContext context,
    required Widget Function(BuildContext) builder,
  }) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(1.0)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.5),
          child: Theme(
            data: Theme.of(ctx).copyWith(
              dialogTheme: DialogThemeData(
                backgroundColor: Theme.of(ctx).colorScheme.surface.withValues(alpha: 0.88),
                surfaceTintColor: Colors.transparent,
              ),
            ),
            child: builder(ctx),
          ),
        ),
      ),
    );
  }



  void _showBlacklistEditor(BuildContext context, AppSettings settings) {

    _showAppDialog<void>(

      context: context,

      builder: (ctx) {

        return AlertDialog(

          title: const Text('黑名单管理'),

          content: SizedBox(

            width: double.maxFinite,

            height: 300,

            child: StatefulBuilder(

              builder: (ctx, setState) {

                final cur = settings.blacklistItems;

                if (cur.isEmpty) {

                  return const Center(child: Text('暂无黑名单'));

                }

                return ListView.builder(

                  itemCount: cur.length,

                  itemBuilder: (_, i) => ListTile(

                    dense: true,

                    title: Text(cur[i]),

                    trailing: IconButton(

                      icon: const Icon(Icons.delete_outline),

                      onPressed: () async {

                        await settings.removeBlacklistKey(cur[i]);

                        if (ctx.mounted) setState(() {});

                      },

                    ),

                  ),

                );

              },

            ),

          ),

          actions: [

            TextButton(

                onPressed: () => Navigator.of(ctx).pop(), child: const Text('关闭')),

          ],

        );

      },

    );

  }



  void _showColorPicker(BuildContext context, String title, int currentColor, ValueChanged<int> onPick, {bool isTheme = false}) {

    double alpha = currentColor != 0 ? (currentColor >> 24) / 255.0 : 1.0;

    HSVColor hsv = currentColor != 0 ? HSVColor.fromColor(Color(currentColor)) : HSVColor.fromColor(Colors.amber);

    final hexCtl = TextEditingController(text: currentColor != 0 ? '#${(currentColor & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}' : '');



    // 主题色：低饱和、精简（参考QQ/网易云播放器配色）

    final themePresets = [

      const Color(0xFF6B8CC4), // QQ蓝

      const Color(0xFFC46B6B), // 网易红

      const Color(0xFF6BB88C), // 清新绿

      const Color(0xFF9B7EC4), // 优雅紫

      const Color(0xFFC4A86B), // 暖橙

      const Color(0xFFC46B9B), // 樱粉

      const Color(0xFF6BB8B8), // 青碧

      const Color(0xFF8C8C9E), // 雾灰

      const Color(0xFF5C6B8C), // 深蓝灰

      const Color(0xFF8C7A6B), // 暖棕

    ];

    // 歌词色：鲜艳高对比

    final lyricPresets = [

      const Color(0xFFFFFFFF), // 白

      const Color(0xFFFFFF00), // 亮黄

      const Color(0xFF00FFFF), // 青

      const Color(0xFF00FF88), // 绿

      const Color(0xFFFF6B9B), // 粉

      const Color(0xFFFF8C42), // 橙

      const Color(0xFFB366FF), // 紫

      const Color(0xFF8899AA), // 灰蓝（已唱）

      const Color(0xFF666677), // 深灰（未唱）

      const Color(0xFFCCDDFF), // 淡蓝白

    ];

    final presets = isTheme ? themePresets : lyricPresets;



    _showAppDialog(

      context: context,

      builder: (ctx) => StatefulBuilder(

        builder: (ctx, setD) {

          final c = hsv.toColor().withOpacity(alpha);

          return AlertDialog(

            title: Text(title, style: _stroke(null)),

            content: SingleChildScrollView(

              child: Column(

                mainAxisSize: MainAxisSize.min,

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  // 十六进制

                  Row(children: [

                    Container(width: 40, height: 40, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),

                    const SizedBox(width: 12),

                    Expanded(

                      child: TextField(

                        controller: hexCtl,

                        style: _stroke(Theme.of(ctx).textTheme.bodyLarge),

                        decoration: InputDecoration(

                          labelText: '十六进制',

                          isDense: true,

                          labelStyle: _stroke(null),

                        ),

                        onChanged: (v) {

                          final hex = v.replaceAll('#', '').trim();

                          if (hex.length == 8) {

                            final val = int.tryParse(hex, radix: 16);

                            if (val != null) setD(() { alpha = (val >> 24) / 255.0; hsv = HSVColor.fromColor(Color(val)); });

                          } else if (hex.length == 6) {

                            final val = int.tryParse(hex, radix: 16);

                            if (val != null) setD(() => hsv = HSVColor.fromColor(Color(0xFF000000 | val)));

                          }

                        },

                      ),

                    ),

                  ]),

                  const SizedBox(height: 16),

                  // 调色板

                  Text('调色板', style: _stroke(const TextStyle(fontWeight: FontWeight.bold))),

                  const SizedBox(height: 8),

                  Wrap(

                    spacing: 12, runSpacing: 12,

                    children: presets.map((col) => GestureDetector(

                      onTap: () => setD(() => hsv = HSVColor.fromColor(col)),

                      child: Container(

                        width: 36, height: 36,

                        decoration: BoxDecoration(

                          color: col, shape: BoxShape.circle,

                          boxShadow: [

                            BoxShadow(

                              color: col.withValues(alpha: 0.5),

                              blurRadius: 8,

                              spreadRadius: 1,

                            ),

                          ],

                        ),

                      ),

                    )).toList(),

                  ),

                  const SizedBox(height: 16),

                  // 精细调整

                  Text('精细调整', style: _stroke(const TextStyle(fontWeight: FontWeight.bold))),

                  _slider('透明度', alpha, 0, 1, (v) => setD(() => alpha = v)),

                  _slider('色相', hsv.hue, 0, 360, (v) => setD(() => hsv = HSVColor.fromAHSV(alpha, v, hsv.saturation, hsv.value))),

                  _slider('饱和度', hsv.saturation, 0, 1, (v) => setD(() => hsv = HSVColor.fromAHSV(alpha, hsv.hue, v, hsv.value))),

                  _slider('明度', hsv.value, 0, 1, (v) => setD(() => hsv = HSVColor.fromAHSV(alpha, hsv.hue, hsv.saturation, v))),

                ],

              ),

            ),

            actions: [

              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text('取消', style: _stroke(null))),

              TextButton(

                onPressed: () { onPick(0); Navigator.of(ctx).pop(); },

                child: Text('跟随默认', style: _stroke(null)),

              ),

              FilledButton(

                onPressed: () {

                  final rgb = (hsv.toColor().value & 0xFFFFFF);

                  onPick(((alpha * 255).round() << 24) | rgb);

                  Navigator.of(ctx).pop();

                },

                child: const Text('确定'),

              ),

            ],

          );

        },

      ),

    );

  }



  /// [xmusic v0.4.478] 歌词描边摘要。
  String _lyricStrokeSummary(AppSettings s) {
    if (!s.lyricStrokeEnabled) return '已关闭';
    final c = s.lyricStrokeColor != 0 ? '自定义色' : '跟随主题';
    return '$c · 深浅 ${s.lyricStrokeAlpha.toStringAsFixed(2)} · 粗细 ${s.lyricStrokeWidth.toStringAsFixed(1)}';
  }

  /// [xmusic v0.4.478] 歌词描边设置面板。
  void _showLyricStrokeSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnimatedBuilder(
        animation: settings,
        builder: (ctx, _) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(1.0)),
          child: Container(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.5),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surface.withValues(alpha: 0.88),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Text('歌词描边', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
                SwitchListTile(
                  title: const Text('启用描边'),
                  value: settings.lyricStrokeEnabled,
                  onChanged: (v) => settings.setLyricStroke(enabled: v),
                ),
                ListTile(
                  leading: const Icon(Icons.palette),
                  title: const Text('描边颜色'),
                  subtitle: const Text('自动 = 深色底白边/浅色底黑边'),
                  trailing: settings.lyricStrokeColor != 0
                      ? Container(width: 24, height: 24, decoration: BoxDecoration(color: Color(settings.lyricStrokeColor), borderRadius: BorderRadius.circular(4)))
                      : const Text('自动'),
                  onTap: () => _showColorPicker(context, '描边颜色', settings.lyricStrokeColor,
                      (c) => settings.setLyricStroke(color: c)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: _slider('深浅', settings.lyricStrokeAlpha,
                      AppSettings.minLyricStrokeAlpha, AppSettings.maxLyricStrokeAlpha,
                      (v) => settings.setLyricStroke(alpha: v)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: _slider('粗细', settings.lyricStrokeWidth,
                      AppSettings.minLyricStrokeWidth, AppSettings.maxLyricStrokeWidth,
                      (v) => settings.setLyricStroke(width: v)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [xmusic] TV 模式用 TvSlider（左右键调值、上下键交还焦点导航），触屏仍用系统 Slider。
  /// 显示调整子面板：滑块整合于此，点进才能调（防遥控器方向键卡在滑块上）。
  /// 面板半透明（surface 88%），透出底下设置页，方便查看调整效果。
  void _showDisplayAdjustSheet(BuildContext context) {

    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (ctx) => AnimatedBuilder(

        animation: settings,

        builder: (ctx, _) => Container(

          constraints: BoxConstraints(

              maxHeight: MediaQuery.sizeOf(ctx).height * 0.5),

          decoration: BoxDecoration(

            color: Theme.of(ctx).colorScheme.surface.withOpacity(0.88),

            borderRadius:

                const BorderRadius.vertical(top: Radius.circular(16)),

          ),

          child: ListView(

            shrinkWrap: true,

            padding: const EdgeInsets.symmetric(vertical: 8),

            children: [

              const Padding(

                padding: EdgeInsets.fromLTRB(20, 8, 20, 4),

                child: Text('显示调整（点进调整，防遥控器卡住）',

                    style: TextStyle(

                        fontSize: 15, fontWeight: FontWeight.w700)),

              ),

          ListTile(

            leading: const Icon(Icons.dashboard_customize_outlined),

            title: const Text('首页卡片大小'),

            subtitle: Text('${(settings.homeCardScale * 100).round()}%'),

            trailing: SizedBox(

              width: 220,

              child: _tvSlider(

                value: settings.homeCardScale,

                min: 0.6,

                max: 1.8,

                divisions: 12,

                onChanged: (v) => settings.setHomeCardScale(v),

              ),

            ),

          ),
          ListTile(

            leading: const Icon(Icons.title_rounded),

            title: const Text('首页标题字号'),

            subtitle: Text('${(settings.homeTitleFont * 100).round()}%'),

            trailing: SizedBox(

              width: 220,

              child: _tvSlider(

                value: settings.homeTitleFont,

                min: 0.6,

                max: 2.0,

                divisions: 14,

                onChanged: (v) => settings.setHomeTitleFont(v),

              ),

            ),

          ),
          ListTile(

            leading: const Icon(Icons.height_rounded),

            title: const Text('全局播放控制栏高度'),

            subtitle: Text('${(settings.navBarHeightScale * 100).round()}%'),

            trailing: SizedBox(

              width: 220,

              child: _tvSlider(

                value: settings.navBarHeightScale,

                min: 0.5,

                max: 2.0,

                divisions: 15,

                onChanged: (v) => settings.setNavBarHeightScale(v),

              ),

            ),

          ),
          ListTile(

            leading: const Icon(Icons.text_fields_rounded),

            title: const Text('全局播放控制栏文字'),

            subtitle: Text('${(settings.navBarTextScale * 100).round()}%'),

            trailing: SizedBox(

              width: 220,

              child: _tvSlider(

                value: settings.navBarTextScale,

                min: 0.5,

                max: 2.0,

                divisions: 15,

                onChanged: (v) => settings.setNavBarTextScale(v),

              ),

            ),

          ),
          // ===== 顶部避让 =====

          ListTile(

            leading: const Icon(Icons.vertical_align_top),

            title: const Text('顶部避让'),

            subtitle: Text('当前 ${settings.carTopInset.round()} dp · 默认 30dp（固化基线）；若顶部内容被迪友状态条盖住再调大'),

          ),

          Padding(

            padding: const EdgeInsets.symmetric(horizontal: 20),

            child: Row(

              children: [

                const Icon(Icons.straighten_rounded, size: 20),

                Expanded(

                  child: _tvSlider(

                    min: AppSettings.minCarTopInset,

                    max: AppSettings.maxCarTopInset,

                    divisions: 12,

                    value: settings.carTopInset,

                    label: '${settings.carTopInset.round()} dp',

                    onChanged: (v) => settings.setCarTopInset(v.roundToDouble()),

                  ),

                ),

                Text('${settings.carTopInset.round()} dp',

                    style: Theme.of(context).textTheme.bodySmall),

              ],

            ),

          ),
          ListTile(

            leading: const Icon(Icons.vertical_align_bottom_rounded),

            title: const Text('底部避让'),

            subtitle: Text('当前 ${settings.carBottomInset.round()} dp · 用于避开迪友桌面底部导航条'),

          ),

          Padding(

            padding: const EdgeInsets.symmetric(horizontal: 20),

            child: Row(

              children: [

                const Icon(Icons.straighten_rounded, size: 20),

                Expanded(

                  child: _tvSlider(

                    min: AppSettings.minCarBottomInset,

                    max: AppSettings.maxCarBottomInset,

                    divisions: 15,

                    value: settings.carBottomInset,

                    label: '${settings.carBottomInset.round()} dp',

                    onChanged: (v) => settings.setCarBottomInset(v.roundToDouble()),

                  ),

                ),

                Text('${settings.carBottomInset.round()} dp',

                    style: Theme.of(context).textTheme.bodySmall),

              ],

            ),

          ),
          // ===== 歌曲列表显示大小 =====

          ListTile(

            leading: const Icon(Icons.format_size_rounded),

            title: const Text('歌曲列表显示大小'),

            subtitle: Text('当前 ${(settings.listTextScale * 100).round()}% · 排行榜/歌单一屏显示的歌曲数'),

          ),

          Padding(

            padding: const EdgeInsets.symmetric(horizontal: 20),

            child: Row(

              children: [

                const Icon(Icons.text_fields_rounded, size: 20),

                Expanded(

                  child: _tvSlider(

                    min: AppSettings.minListTextScale,

                    max: AppSettings.maxListTextScale,

                    divisions: 12,

                    value: settings.listTextScale,

                    label: '${(settings.listTextScale * 100).round()}%',

                    onChanged: (v) =>

                        settings.setListTextScale((v * 20).roundToDouble() / 20),

                  ),

                ),

                Text('${(settings.listTextScale * 100).round()}%',

                    style: Theme.of(context).textTheme.bodySmall),

              ],

            ),

          ),

            ],

          ),

        ),

      ),

    );

  }

  Widget _tvSlider({
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    int? divisions,
    String? label,
  }) {
    return TvSlider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      label: label,
      onChanged: onChanged,
    );
  }

  Widget _slider(String label, double val, double min, double max, ValueChanged<double> onChanged) {

    return Padding(

      padding: const EdgeInsets.symmetric(vertical: 4),

      child: Row(children: [

        SizedBox(width: 72, child: Text(label, style: _stroke(const TextStyle(fontSize: 13)), maxLines: 1)),

        Expanded(child: _tvSlider(value: val, min: min, max: max, onChanged: onChanged)),

        SizedBox(width: 56, child: Text(val.toStringAsFixed(2), style: _stroke(const TextStyle(fontSize: 12)), maxLines: 1)),

      ]),

    );

  }



  @override

  Widget build(BuildContext context) {

    // [xmusic] 车机横屏：空 AppBar 标题区压到 0，去掉顶部「状态栏」留白。

    final carLand = MediaQuery.sizeOf(context).shortestSide >= 480 &&

        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;

    // 车机横屏大屏：整页文字放大 1.35x

    final theme = Theme.of(context);

    final _mq = MediaQuery.of(context);

    final _car = isCarScreen(context);

    // 车机（横/竖）设置页字号再加大一档，列表文字更清晰

    final _scale = _car ? (MediaQuery.sizeOf(context).width < MediaQuery.sizeOf(context).height ? 1.6 : 1.5) : bigScreenTextScale(context);

    return MediaQuery(

      data: _scale > 1.0 ? _mq.copyWith(textScaler: TextScaler.linear(_scale)) : _mq,

      child: Builder(

        builder: (ctx) {

          return IconTheme(

        // [xmusic] 2026-09-24 车机图标适配：设置页列表图标整体放大

        data: IconThemeData(size: _car ? 28 : 24),

        child: Scaffold(

          // [xmusic] 2026-09-28 设置页透明：透出全局封面玻璃背景（之前是初始底色）

          backgroundColor: Colors.transparent,

      appBar: AppBar(

        // [xmusic] 顶部留白全去：竖屏也压到 0，且不套 SafeArea 顶部

        toolbarHeight: 0.0,

        primary: false,

        backgroundColor: Colors.transparent,

      ),

      body: ListView(

        children: [

          // ===== TV / 遥控 =====

          SwitchListTile(

            secondary: const Icon(Icons.tv_rounded),

            title: const Text('TV 模式（遥控器操作）'),

            subtitle: const Text('开启后适配电视分辨率并支持遥控器方向键 / OK / 媒体键；列表与按钮显示焦点边框'),

            value: settings.tvMode,

            onChanged: (v) => settings.setTvMode(v),

          ),

          const Divider(),

          // ===== 主题 =====

          _sectionTitle(theme, '主题'),

          ListTile(

            leading: const Icon(Icons.palette_outlined),

            title: const Text('主题模式'),

            subtitle: Text(_themeName(settings.themeMode)),

            onTap: () => _showThemeModeDialog(context),

          ),

          SwitchListTile(

            secondary: const Icon(Icons.wallpaper_rounded),

            title: const Text('用当前歌曲封面透出背景'),

            subtitle: const Text('开启后全App背景自动透出当前封面的模糊色彩（跟随深浅主题）'),

            value: settings.coverColorBg,

            onChanged: (v) => settings.setCoverColorBg(v),

          ),

          ListTile(

            leading: const Icon(Icons.color_lens_outlined),

            title: const Text('自定义背景色'),

            trailing: settings.bgColor != 0

                ? Container(width: 24, height: 24, decoration: BoxDecoration(color: Color(settings.bgColor), borderRadius: BorderRadius.circular(4)))

                : const Icon(Icons.chevron_right),

            onTap: () => _showColorPicker(context, '背景色', settings.bgColor, (c) => settings.setBgColor(c), isTheme: false),

          ),


          ListTile(

            leading: const Icon(Icons.tune_rounded),

            title: const Text('显示调整'),

            subtitle: const Text('卡片/字号/避让等滑块收在这里，点进调整'),

            trailing: const Icon(Icons.chevron_right_rounded),

            onTap: () => _showDisplayAdjustSheet(context),

          ),

          ListTile(

            leading: const Icon(Icons.volume_up_rounded, color: Colors.amber),

            title: const Text('当前行颜色'),

            trailing: settings.lyricActive != 0

                ? Container(width: 24, height: 24, decoration: BoxDecoration(color: Color(settings.lyricActive), borderRadius: BorderRadius.circular(4)))

                : const Text('默认'),

            onTap: () => _showColorPicker(context, '当前行颜色', settings.lyricActive, (c) => settings.setLyricColors(active: c)),

          ),

          ListTile(

            leading: const Icon(Icons.check_circle_outline, color: Colors.green),

            title: const Text('已唱行颜色'),

            trailing: settings.lyricPast != 0

                ? Container(width: 24, height: 24, decoration: BoxDecoration(color: Color(settings.lyricPast), borderRadius: BorderRadius.circular(4)))

                : const Text('默认'),

            onTap: () => _showColorPicker(context, '已唱行颜色', settings.lyricPast, (c) => settings.setLyricColors(past: c)),

          ),

          ListTile(

            leading: const Icon(Icons.radio_button_unchecked, color: Colors.grey),

            title: const Text('未唱行颜色'),

            trailing: settings.lyricFuture != 0

                ? Container(width: 24, height: 24, decoration: BoxDecoration(color: Color(settings.lyricFuture), borderRadius: BorderRadius.circular(4)))

                : const Text('默认'),

            onTap: () => _showColorPicker(context, '未唱行颜色', settings.lyricFuture, (c) => settings.setLyricColors(future: c)),

          ),

          ListTile(

            leading: const Icon(Icons.color_lens, color: Colors.cyan),

            title: const Text('歌词描边'),

            subtitle: Text(_lyricStrokeSummary(settings)),

            trailing: Switch(

              value: settings.lyricStrokeEnabled,

              onChanged: (v) => settings.setLyricStroke(enabled: v),

            ),

            onTap: () => _showLyricStrokeSheet(context),

          ),

          const Divider(),



          // ===== 个性化 =====

          _sectionTitle(theme, '个性化'),

          SwitchListTile(

            secondary: const Icon(Icons.play_circle_outline_rounded),

            title: const Text('启动时自动播放'),

            value: settings.autoPlay,

            onChanged: (v) => settings.setAutoPlay(v),

          ),

          SwitchListTile(

            secondary: const Icon(Icons.sync_rounded),

            title: const Text('同步黑名单到 NAS'),

            subtitle: const Text('开启后黑名单和 ID 歌单自动通过 WebDAV 同步手机/车机'),

            value: settings.syncNas,

            onChanged: (v) => settings.setSyncNas(v),

          ),

          ListTile(

            leading: const Icon(Icons.playlist_remove_rounded),

            title: const Text('黑名单管理'),

            subtitle: Text('${settings.blacklistItems.length} 条（歌手/歌名），点开查看和删减'),

            trailing: const Icon(Icons.chevron_right_rounded),

            onTap: () => _showBlacklistEditor(context, settings),

          ),

          ListTile(

            leading: const Icon(Icons.cloud_sync_rounded),

            title: const Text('立即同步到 NAS'),

            subtitle: const Text('把黑名单和 ID 歌单立即上传；失败会显示原因'),

            trailing: const Icon(Icons.sync_rounded),

            onTap: () async {

              final messenger = ScaffoldMessenger.of(context);

              messenger.showSnackBar(const SnackBar(content: Text('同步中…')));

              final err = await settings.syncBlacklistPush();

              if (!context.mounted) return;

              messenger.showSnackBar(SnackBar(

                  content: Text(err == null

                      ? '同步成功（黑名单 + ID 歌单已上传）'

                      : err)));

            },

          ),

          ListTile(

            leading: const Icon(Icons.cloud_download_outlined),

            title: const Text('WebDAV'),

            subtitle: Text(settings.webdavConfigured ? settings.webdavUrl : '未配置'),

            onTap: () => _showWebdavDialog(context),

          ),

          ListTile(

            leading: const Icon(Icons.dns_rounded),

            title: const Text('Navidrome 服务器'),

            subtitle: Text(settings.hasLogin ? '${settings.username}@${settings.serverUrl}' : '未登录'),

            onTap: () {

              Navigator.of(context).push(

                MaterialPageRoute(builder: (_) => LoginPage(settings: settings)),

              );

            },

            trailing: settings.hasLogin

                ? TextButton(onPressed: () => settings.clearLogin(), child: const Text('退出'))

                : const Icon(Icons.chevron_right),

          ),
          ListTile(

            leading: const Icon(Icons.cast_connected_rounded),

            title: const Text('推送配置到局域网设备'),

            subtitle: const Text('手机/电视/车机在同一局域网时可直接推送'),

            onTap: () async {

              final payload = <String, dynamic>{};

              if (settings.hasLogin) {

                payload['subsonic'] = {

                  'url': settings.serverUrl,

                  'user': settings.username,

                  'salt': settings.salt,

                  'token': settings.token,

                };

              }

              if (settings.webdavConfigured) {

                payload['webdav'] = {

                  'url': settings.webdavUrl,

                  'user': settings.webdavUser,

                  'pass': settings.webdavPass,

                  'path': settings.webdavPath,

                  'name': settings.webdavName,

                };

              }

              final messenger = ScaffoldMessenger.of(context);

              if (payload.isEmpty) {

                messenger.showSnackBar(

                  SnackBar(content: const Text('请先配置 NAS 或 Navidrome')),

                );

                return;

              }

              final n = await sendLanConfigPush(payload);

              messenger.showSnackBar(

                SnackBar(content: Text(n > 0 ? '已发送 $n 次推送，请在目标设备确认' : '推送失败')),

              );

            },

          ),

          // ===== 车机适配 =====

          const Divider(),



          // ===== 源 =====

          _sectionTitle(theme, '源'),


          ListTile(

            leading: const Icon(Icons.api_rounded),

            title: const Text('外部API管理'),

            subtitle: Text('已保存 ${settings.allExternalApiUrls.length} 个地址（内置 + 自定义），搜索时并发汇总\n'

                "主地址：${settings.externalApiUrl.trim().isEmpty ? '内置 gdstudio' : settings.externalApiUrl}"),

            onTap: () => _showExternalApiDialog(context),

          ),

          // 外网搜索源：展示说明（不做单选，搜索时自动聚合全部源），

          // 点进去展示具体地址，只读不可改。

          ListTile(

            leading: const Icon(Icons.public_rounded),

            title: const Text('外网搜索源'),

            subtitle: const Text('LX(网易云/QQ聚合) + 网易云直连 + QQ + 酷我 + 聚合API\n已移除 B站；播放按来源分发，点击查看详情'),

            isThreeLine: true,

            onTap: () => _showSourcesInfo(context),

          ),

          const Divider(),



          // ===== 下载 =====

          _sectionTitle(theme, '下载'),

          ListTile(

            leading: const Icon(Icons.folder_open_rounded),

            title: const Text('申请存储权限'),

            subtitle: const Text('访问本地音乐需要'),

            onTap: () async {

              final status = await Permission.audio.request();

              if (!context.mounted) return;

              final msg = status.isGranted

                  ? '已授予存储权限'

                  : '未授予，请在系统设置-应用-音素-权限中手动开启';

              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

            },

          ),

          ListTile(

            leading: const Icon(Icons.folder_outlined),

            title: const Text('本地下载路径'),

            subtitle: Text(settings.downloadPath.isEmpty ? '/storage/emulated/0/Music（默认）' : settings.downloadPath),

            onTap: () => _pickDownloadDirectory(context),

          ),

          const Divider(),



          // ===== 关于 =====

          _sectionTitle(theme, '关于'),

          const ListTile(

            leading: Icon(Icons.info_outline_rounded),

            title: Text('音素 xmusic'),

            subtitle: Text('Navidrome / Subsonic 客户端'),

          ),

          ListTile(

            leading: const Icon(Icons.tag_rounded),

            title: const Text('版本'),

            subtitle: const Text(appVersion),

          ),

          const SizedBox(height: 24),

        ],

      ),

      ),

      );

        },

      ),

    );

  }



  Widget _sectionTitle(ThemeData theme, String title) {

    return Padding(

      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),

      child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),

    );

  }



  String _themeName(AppThemeMode m) {

    switch (m) {

      case AppThemeMode.system: return '跟随系统';

      case AppThemeMode.light: return '浅色';

      case AppThemeMode.dark: return '深色';

    }

  }



  void _showThemeModeDialog(BuildContext context) {

    _showAppDialog(

      context: context,

      builder: (ctx) => SimpleDialog(

        title: const Text('主题模式'),

        children: [

          for (final m in AppThemeMode.values)

            RadioListTile<AppThemeMode>(

              value: m,

              groupValue: settings.themeMode,

              title: Text(_themeName(m)),

              onChanged: (v) {

                if (v != null) settings.setThemeMode(v);

                Navigator.of(ctx).pop();

              },

            ),

        ],

      ),

    );

  }



  /// 目录选择器：从 /storage/emulated/0 开始逐层浏览，选中后保存。

  Future<void> _pickDownloadDirectory(BuildContext context) async {

    final start = settings.downloadPath.isNotEmpty

        ? settings.downloadPath

        : '/storage/emulated/0';

    final picked = await showModalBottomSheet<String>(

      context: context,

      isScrollControlled: true,

      builder: (_) => _DirectoryPickerSheet(initialPath: start),

    );

    if (picked != null && picked.isNotEmpty) {

      settings.setDownloadPath(picked);

      if (context.mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(content: Text('下载目录已设为 $picked')),

        );

      }

    }

  }



  /// 外网搜索源详情：只读展示各源具体地址，不可更改。

  void _showSourcesInfo(BuildContext context) {

    _showAppDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        title: const Text('外网搜索源'),

        content: SingleChildScrollView(

          child: Column(

            mainAxisSize: MainAxisSize.min,

            crossAxisAlignment: CrossAxisAlignment.start,

            children: [

              _srcRow('聚合API', settings.externalApiUrl.trim().isEmpty

                  ? 'https://music-api.gdstudio.xyz（内置默认）'

                  : settings.externalApiUrl),

              _srcRow('LX（网易云/QQ聚合）', 'music-api.gdstudio.xyz / injahow'),

              _srcRow('网易云直连', 'https://music.163.com'),

              _srcRow('QQ音乐', 'https://c.y.qq.com（播放受版权/VIP限制）'),

              _srcRow('酷我(KW)', 'http://www.kuwo.cn'),

              const SizedBox(height: 8),

              Text('搜索在线歌曲时自动聚合：LX + 网易云直连 + QQ + 酷我 + 聚合API（gdstudio 内置，已移除 B站）。'

                  '播放按歌曲来源分发、受版权/VIP 自动切换音源；'

                  '如需自定义聚合，请在上方「外部API管理」新增地址；可测试连通、启停与删除，内置 gdstudio 不可删除。',

                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(

                      color: Theme.of(ctx).colorScheme.onSurfaceVariant)),

            ],

          ),

        ),

        actions: [

          FilledButton(

            onPressed: () => Navigator.of(ctx).pop(),

            child: const Text('知道了'),

          ),

        ],

      ),

    );

  }



  Widget _srcRow(String label, String value) {

    return Padding(

      padding: const EdgeInsets.symmetric(vertical: 6),

      child: Row(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          SizedBox(

            width: 110,

            child: Text(label,

                style: const TextStyle(fontWeight: FontWeight.w700)),

          ),

          Expanded(

            child: Text(value,

                style: const TextStyle(fontSize: 13),

                maxLines: 3,

                overflow: TextOverflow.ellipsis),

          ),

        ],

      ),

    );

  }



  /// QQ音乐 Cookie 输入：粘贴 y.qq.com 请求头里的 Cookie 整串即可解锁 QQ 榜单/播放。

  void _showQqCookieDialog(BuildContext context) {

    final ctl = TextEditingController(text: settings.qqCookie);

    _showAppDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        title: const Text('QQ音乐 Cookie'),

        content: SingleChildScrollView(

          child: Column(

            mainAxisSize: MainAxisSize.min,

            crossAxisAlignment: CrossAxisAlignment.start,

            children: [

              const Text(

                  'QQ 每日30首 / 各榜单现已匿名可用（无需 Cookie 也能刷出来）。\n'

                  '填写 Cookie 可进一步解锁会员/付费歌曲的 QQ 直连播放；'

                  '若播放受版权限制会自动切换其他音源。',

                  style: TextStyle(fontSize: 13)),

              const SizedBox(height: 10),

              TextField(

                controller: ctl,

                maxLines: 3,

                style: const TextStyle(fontSize: 13),

                decoration: const InputDecoration(

                  labelText: 'Cookie（整串粘贴）',

                  hintText: 'uin=o123456; qqmusic_key=...',

                  isDense: true,

                  border: OutlineInputBorder(),

                ),

              ),

              const SizedBox(height: 14),

              const Text('如何获取：',

                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),

              const SizedBox(height: 4),

              const Text(

                '1. 电脑浏览器（Chrome/Edge）登录 https://y.qq.com，随便播放一首歌\n'

                '2. 按 F12 → Network（网络）面板 → 刷新页面，在请求列表里找\n'

                '   名称含 musicu.fcg 的请求（找不到就点开任意歌曲再刷新）\n'

                '3. 点开该请求 → Request Headers（请求标头）→ 复制 Cookie 一行的\n'

                '   完整值（很长一串，从 pac_uid 一直到 ts_last）\n'

                '4. 整串粘贴，不要删改任何字段、不要打码\n'

                '重要：必须从请求头复制！浏览器「应用」面板里看不到 HttpOnly\n'

                '字段（psrf_qqaccess_token 等），从那里复制会缺关键登录凭证，\n'

                '验证必失败。Cookie 含登录态勿外泄，失效后重新获取即可。',

                style: TextStyle(fontSize: 12, height: 1.6),

              ),

            ],

          ),

        ),

        actions: [

          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),

          TextButton(

            onPressed: () async {

              final cookie = ctl.text.trim();

              if (cookie.isEmpty) {

                showTopToast(ctx, '请先粘贴 Cookie 再验证');

                return;

              }

              showTopToast(ctx, '验证中...', duration: const Duration(seconds: 2));

              final res = await controller.external.qqCookieValidDetailed(cookie);

              if (!ctx.mounted) return;

              showTopToast(

                ctx,

                res.$1 ? 'Cookie 有效，QQ 榜单/播放已解锁' : 'Cookie 无效：\n${res.$2}',

                duration: const Duration(seconds: 4),

              );

            },

            child: const Text('验证'),

          ),

          FilledButton(

            onPressed: () async {

              final cookie = ctl.text.trim();

              if (cookie.isEmpty) {

                showTopToast(ctx, '请先粘贴 Cookie 再保存');

                return;

              }

              showTopToast(ctx, '保存并验证中...', duration: const Duration(seconds: 2));

              final res = await controller.external.qqCookieValidDetailed(cookie);

              settings.setQqCookie(cookie);

              if (!ctx.mounted) return;

              Navigator.of(ctx).pop();

              showTopToast(

                ctx,

                res.$1

                    ? '已保存，Cookie 有效，QQ 榜单/播放已解锁'

                    : '已保存，但 Cookie 无效：\n${res.$2}',

                duration: const Duration(seconds: 4),

              );

            },

            child: const Text('保存并验证'),

          ),

        ],

      ),

    );

  }



  /// [xmusic v0.4.469] 外部API地址管理：新增 / 启停 / 删除 / 测试连通。

  void _showExternalApiDialog(BuildContext context) {

    final ctl = TextEditingController();

    final testing = <String, String>{};

    _showAppDialog(

      context: context,

      builder: (ctx) => StatefulBuilder(

        builder: (ctx, setState) {

          final urls = settings.allExternalApiUrls;

          return AlertDialog(

            title: const Text('外部API管理'),

            content: SizedBox(

              width: 520,

              child: SingleChildScrollView(

                child: Column(

                  mainAxisSize: MainAxisSize.min,

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    const Text('搜索时并发汇总所有启用地址；内置 gdstudio 不可删除。',

                        style: TextStyle(fontSize: 12)),

                    const SizedBox(height: 8),

                    ...urls.map((u) {

                      final builtIn = u == ExternalApi.defaultAggregate;

                      final enabled = settings.isExternalApiEnabled(u);

                      final result = testing[u];

                      return ListTile(

                        dense: true,

                        contentPadding: EdgeInsets.zero,

                        leading: Icon(

                            enabled ? Icons.check_circle : Icons.remove_circle_outline,

                            size: 18,

                            color: enabled ? Colors.green : Colors.grey),

                        title: Text(u, style: const TextStyle(fontSize: 13)),

                        subtitle: Text(

                            builtIn

                                ? "内置 · ${result ?? (enabled ? '已启用' : '已停用')}"

                                : "${enabled ? '已启用' : '已停用'}${result == null ? '' : ' · $result'}",

                            style: const TextStyle(fontSize: 11)),

                        trailing: Row(

                          mainAxisSize: MainAxisSize.min,

                          children: [

                            IconButton(

                              icon: const Icon(Icons.wifi_find, size: 18),

                              tooltip: '测试连通',

                              onPressed: () async {

                                setState(() => testing[u] = '测试中…');

                                final r = await ExternalApi.testConnection(u);

                                if (ctx.mounted) setState(() => testing[u] = r);

                              },

                            ),

                            if (!builtIn)

                              IconButton(

                                icon: const Icon(Icons.delete_outline, size: 18),

                                tooltip: '删除',

                                onPressed: () {
                                  settings.removeExternalApi(u);
                                  setState(() {});
                                },

                              ),

                            IconButton(

                              icon: Icon(enabled

                                  ? Icons.pause_circle_outline

                                  : Icons.play_circle_outline, size: 18),

                              tooltip: enabled ? '停用' : '启用',

                              onPressed: () {
                                settings.toggleExternalApi(u, !enabled);
                                setState(() {});
                              },

                            ),

                          ],

                        ),

                      );

                    }),

                    const Divider(),

                    TextField(

                      controller: ctl,

                      decoration: const InputDecoration(

                        hintText: 'https://sr.813999.xyz:8888/proxy',

                        isDense: true,

                      ),

                    ),

                  ],

                ),

              ),

            ),

            actions: [

              TextButton(

                onPressed: () => Navigator.of(ctx).pop(),

                child: const Text('关闭'),

              ),

              FilledButton(

                onPressed: () {

                  final v = ctl.text.trim();

                  if (v.isEmpty) return;

                  settings.addExternalApi(v);

                  ctl.clear();

                  setState(() {});

                },

                child: const Text('新增'),

              ),

            ],

          );

        },

      ),

    );

  }


}



/// 纯 Dart 目录浏览器：无需额外插件，配合“所有文件访问”权限使用。

class _DirectoryPickerSheet extends StatefulWidget {

  const _DirectoryPickerSheet({required this.initialPath});



  final String initialPath;



  @override

  State<_DirectoryPickerSheet> createState() => _DirectoryPickerSheetState();

}



class _DirectoryPickerSheetState extends State<_DirectoryPickerSheet> {

  late String _path = widget.initialPath;

  List<Directory> _dirs = const [];

  bool _loading = true;

  String? _error;



  static const _shortcuts = [

    '/storage/emulated/0',

    '/storage/emulated/0/Music',

    '/storage/emulated/0/Download',

    '/storage/emulated/0/Movies',

  ];



  @override

  void initState() {

    super.initState();

    _enter(_path);

  }



  Future<void> _enter(String p) async {

    setState(() {

      _path = p;

      _loading = true;

      _error = null;

    });

    try {

      final entries = await Directory(p)

          .list(followLinks: false)

          .where((e) => e is Directory)

          .where((e) => !e.path.split('/').last.startsWith('.'))

          .toList();

      final dirs = entries.cast<Directory>().toList()

        ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

      if (!mounted) return;

      setState(() {

        _dirs = dirs;

        _loading = false;

      });

    } catch (e) {

      if (!mounted) return;

      setState(() {

        _loading = false;

        _error = '无法读取目录：$e';

      });

    }

  }



  void _goUp() {

    if (_path == '/' || _path.isEmpty) return;

    final parent = _path.substring(0, _path.lastIndexOf('/'));

    _enter(parent.isEmpty ? '/' : parent);

  }



  Future<void> _createFolder() async {

    final ctl = TextEditingController();

    final name = await _showAppDialog<String>(

      context: context,

      builder: (ctx) => AlertDialog(

        title: const Text('新建文件夹'),

        content: TextField(

          controller: ctl,

          autofocus: true,

          decoration: const InputDecoration(hintText: '文件夹名称'),

          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),

        ),

        actions: [

          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),

          FilledButton(

            onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),

            child: const Text('创建'),

          ),

        ],

      ),

    );

    if (name == null || name.isEmpty) return;

    try {

      await Directory('$_path/$name').create(recursive: false);

      _enter(_path);

    } catch (e) {

      if (!mounted) return;

      ScaffoldMessenger.of(context)

          .showSnackBar(SnackBar(content: Text('创建失败：$e')));

    }

  }



  @override

  Widget build(BuildContext context) {

    final theme = Theme.of(context);

    final canGoUp = _path != '/' && _path.isNotEmpty;

    return SafeArea(

      child: SizedBox(

        height: MediaQuery.of(context).size.height * 0.72,

        child: Column(

          children: [

            Padding(

              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),

              child: Row(

                children: [

                  IconButton(

                    icon: const Icon(Icons.arrow_upward_rounded),

                    tooltip: '上一级',

                    onPressed: canGoUp ? _goUp : null,

                  ),

                  Expanded(

                    child: Text(_path,

                        maxLines: 1,

                        overflow: TextOverflow.ellipsis,

                        style: theme.textTheme.titleSmall),

                  ),

                  IconButton(

                    icon: const Icon(Icons.create_new_folder_outlined),

                    tooltip: '新建文件夹',

                    onPressed: _createFolder,

                  ),

                  FilledButton(

                    onPressed: () => Navigator.of(context).pop(_path),

                    child: const Text('选择此目录'),

                  ),

                ],

              ),

            ),

            SizedBox(

              height: 40,

              child: ListView(

                scrollDirection: Axis.horizontal,

                padding: const EdgeInsets.symmetric(horizontal: 12),

                children: [

                  for (final s in _shortcuts)

                    Padding(

                      padding: const EdgeInsets.only(right: 8),

                      child: ChoiceChip(

                        label: Text(s.split('/').last),

                        selected: _path == s,

                        onSelected: (_) => _enter(s),

                      ),

                    ),

                ],

              ),

            ),

            const Divider(height: 8),

            Expanded(

              child: _loading

                  ? const Center(child: CircularProgressIndicator())

                  : _error != null

                      ? Center(

                          child: Padding(

                            padding: const EdgeInsets.all(24),

                            child: Text(_error!, textAlign: TextAlign.center),

                          ),

                        )

                      : ListView.builder(

                          itemCount: _dirs.length,

                          itemBuilder: (context, i) {

                            final d = _dirs[i];

                            final name = d.path.split('/').last;

                            return ListTile(

                              dense: true,

                              leading: const Icon(Icons.folder_rounded),

                              title: Text(name,

                                  maxLines: 1,

                                  overflow: TextOverflow.ellipsis),

                              trailing: const Icon(Icons.chevron_right),

                              onTap: () => _enter(d.path),

                            );

                          },

                        ),

            ),

          ],

        ),

      ),

    );

  }

}

