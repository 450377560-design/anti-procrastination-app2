import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const motifs = [
  Icons.waves_rounded,
  Icons.landscape_rounded,
  Icons.forest_rounded,
  Icons.wb_sunny_rounded,
  Icons.local_florist_rounded,
  Icons.auto_awesome_rounded,
  Icons.nightlight_round,
  Icons.spa_rounded,
  Icons.coffee_rounded,
  Icons.cloud_rounded,
  Icons.water_drop_rounded,
  Icons.sailing_rounded,
];

const skins = <Skin>[
  Skin('山湖晨雾', 0x096657, 0xdceee7, 0),
  Skin('靛蓝远山', 0x3859ac, 0xdbe5ff, 1),
  Skin('松林邮局', 0x49651b, 0xe6efcd, 2, lake: false),
  Skin('琥珀落日', 0x995014, 0xffe2ba, 3),
  Skin('樱花手帐', 0xa53662, 0xffdee9, 4, lake: false),
  Skin('紫藤星轨', 0x6540ae, 0xece0ff, 5, lake: false),
  Skin('深海月光', 0x3e54a6, 0xcedeef, 6),
  Skin('薄荷新芽', 0x087061, 0xc6f4dc, 7, lake: false),
  Skin('燕麦拿铁', 0x775337, 0xf3e6d6, 8, lake: false, radius: 10),
  Skin('云上石墨', 0x455364, 0xe4e8ec, 9, lake: false, radius: 6),
  Skin('雨后青空', 0x007296, 0xcceffc, 10),
  Skin('珊瑚帆影', 0xb44432, 0xffddd0, 11),
];

Color readable(Color color, Color bg) {
  final dark = bg.computeLuminance() < .18;
  final target = dark ? Colors.white : Colors.black;
  final b = bg.computeLuminance() + .05;
  for (int i = 0; i <= 10; i++) {
    final v = Color.lerp(color, target, i / 10)!;
    final a = v.computeLuminance() + .05;
    if (a / b >= 4.5 || b / a >= 4.5) return v;
  }
  return target;
}

class Skin {
  final String name;
  final int primary, base, motif;
  final bool lake;
  final double radius;
  const Skin(
    this.name,
    this.primary,
    this.base,
    this.motif, {
    this.lake = true,
    this.radius = 18,
  });
  Color get seed => Color(0xff000000 | primary);
  Color get wash => Color(0xff000000 | base);
  Map<String, dynamic> toJson() => {
    'name': name,
    'primary': primary,
    'base': base,
    'motif': motif,
    'lake': lake,
    'radius': radius,
  };
  factory Skin.parse(Map<String, dynamic> v) => Skin(
    v['name'] as String,
    v['primary'] as int,
    v['base'] as int,
    (v['motif'] as int).clamp(0, motifs.length - 1),
    lake: v['lake'] as bool,
    radius: (v['radius'] as num).toDouble().clamp(4, 28),
  );

  ThemeData theme(bool dark) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    final bg = Color.lerp(
      dark ? const Color(0xff101116) : Colors.white,
      wash,
      dark ? .035 : .24,
    )!;
    final surface = Color.lerp(
      dark ? const Color(0xff202127) : Colors.white,
      wash,
      dark ? .05 : .02,
    )!;
    final tint = Color.lerp(surface, dark ? seed : wash, dark ? .28 : .72)!;
    final accent = readable(
      dark ? Color.lerp(seed, Colors.white, .53)! : seed,
      tint,
    );
    final onAccent = accent.computeLuminance() > .18
        ? Colors.black
        : Colors.white;
    final ink = readable(
      Color.lerp(dark ? Colors.white : const Color(0xff142124), seed, .23)!,
      bg,
    );
    final colors = scheme.copyWith(
      primary: accent,
      onPrimary: onAccent,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: readable(Color.lerp(ink, surface, .30)!, bg),
      primaryContainer: tint,
      onPrimaryContainer: ink,
      secondaryContainer: tint,
      onSecondaryContainer: ink,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarThemeData(
        backgroundColor: bg,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 23,
          fontWeight: FontWeight.bold,
          color: ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: shape,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: tint,
        height: 70,
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: bg),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: shape,
          minimumSize: const Size(64, 54),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class Wardrobe extends ChangeNotifier {
  String selected = skins.first.name;
  ThemeMode mode = ThemeMode.system;
  List<Skin> custom = [];
  List<Skin> get all => [...skins, ...custom];
  Skin get current =>
      all.where((s) => s.name == selected).firstOrNull ?? skins.first;
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    selected = sp.getString('skin.name') ?? skins.first.name;
    mode = ThemeMode.values[(sp.getInt('skin.mode') ?? 0).clamp(0, 2)];
    try {
      custom = (jsonDecode(sp.getString('skin.list') ?? '[]') as List)
          .map((e) => Skin.parse(e))
          .toList();
    } catch (_) {
      custom = [];
    }
    if (hasListeners) notifyListeners();
  }

  Future<void> apply({
    Skin? choose,
    Skin? save,
    ThemeMode? brightness,
    String? remove,
  }) async {
    if (save != null) {
      custom.removeWhere((s) => s.name == save.name);
      custom.add(save);
    }
    if (remove != null) {
      custom.removeWhere((s) => s.name == remove);
    }
    selected =
        save?.name ??
        choose?.name ??
        (selected == remove ? skins.first.name : selected);
    mode = brightness ?? mode;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    await sp.setString('skin.name', selected);
    await sp.setInt('skin.mode', mode.index);
    await sp.setString('skin.list', jsonEncode(custom));
  }
}

class StyleScope extends InheritedNotifier<Wardrobe> {
  const StyleScope({super.key, required Wardrobe styles, required super.child})
    : super(notifier: styles);
}

extension AppPalette on BuildContext {
  Wardrobe get styles =>
      dependOnInheritedWidgetOfExactType<StyleScope>()!.notifier!;
  ColorScheme get palette => Theme.of(this).colorScheme;
  Color get ink => palette.onSurface;
  Color get muted => palette.onSurfaceVariant;
  Color get teal => palette.primary;
  Color get paper => Theme.of(this).scaffoldBackgroundColor;
  Color get card => palette.surface;
  Color get tint => palette.primaryContainer;
  bool get night => palette.brightness == Brightness.dark;
}

class SkinBanner extends StatelessWidget {
  final bool clock;
  final Skin? preview;
  const SkinBanner({super.key, this.clock = false, this.preview});
  @override
  Widget build(BuildContext context) {
    final s = preview ?? context.styles.current;
    final base = context.tint;
    final glow = Color.lerp(base, context.teal, .19)!;
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [base, glow],
              ),
            ),
          ),
          if (s.lake)
            Image(
              image: const AssetImage('assets/lake.png'),
              fit: BoxFit.cover,
              alignment: const Alignment(0, .65),
              color: s.motif == 0 && !context.night
                  ? null
                  : Color.lerp(context.teal, base, .43),
              colorBlendMode: BlendMode.color,
            ),
          if (s.lake)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: clock ? Alignment.topCenter : Alignment.centerLeft,
                  end: clock ? Alignment.bottomCenter : Alignment.centerRight,
                  colors: [
                    base,
                    base.withValues(alpha: .96),
                    base.withValues(alpha: context.night ? .57 : .08),
                  ],
                  stops: [0, clock ? .59 : .47, 1],
                ),
              ),
            ),
          if (s.motif != 0)
            Align(
              alignment: clock
                  ? const Alignment(0, .91)
                  : const Alignment(.9, .88),
              child: Icon(
                motifs[s.motif],
                size: clock ? 64 : 48,
                color: (s.lake ? Colors.white : context.teal).withValues(
                  alpha: s.lake ? .87 : .35,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SkinsPage extends StatelessWidget {
  const SkinsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final w = context.styles;
    return Scaffold(
      appBar: AppBar(title: const Text('皮肤与外观')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
              ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
              ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
            ],
            showSelectedIcon: false,
            selected: {w.mode},
            onSelectionChanged: (s) => w.apply(brightness: s.first),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.palette_outlined),
            label: const Text('自定义皮肤'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => _SkinEditor(initial: w.current),
              ),
            ),
          ),
          if (w.custom.contains(w.current))
            TextButton(
              onPressed: () => w.apply(remove: w.selected),
              child: const Text('移除当前自定义皮肤'),
            ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (c, size) {
              final n = size.maxWidth > 500 ? 3 : 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final s in [...w.custom, ...skins])
                    SizedBox(
                      width: (size.maxWidth - 12 * (n - 1)) / n,
                      child: Theme(
                        data: s.theme(context.night),
                        child: Builder(
                          builder: (cc) => Semantics(
                            selected: w.selected == s.name,
                            button: true,
                            child: Material(
                              color: cc.card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(s.radius),
                                side: BorderSide(
                                  width: 2,
                                  color: w.selected == s.name
                                      ? cc.teal
                                      : Colors.transparent,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => w.apply(choose: s),
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: 74,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          SkinBanner(preview: s),
                                          Align(
                                            alignment: Alignment.topLeft,
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Icon(
                                                motifs[s.motif],
                                                color: cc.teal,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              s.name,
                                              style: TextStyle(
                                                color: cc.ink,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            w.selected == s.name
                                                ? Icons.check_circle
                                                : Icons.circle,
                                            size: 19,
                                            color: cc.teal,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SkinEditor extends StatefulWidget {
  final Skin initial;
  const _SkinEditor({required this.initial});
  @override
  State<_SkinEditor> createState() => _SkinEditorState();
}

class _SkinEditorState extends State<_SkinEditor> {
  final primaryField = GlobalKey<FormFieldState<String>>(),
      baseField = GlobalKey<FormFieldState<String>>();
  late String name = skins.contains(widget.initial) ? '' : widget.initial.name;
  late String primary = hex(widget.initial.primary),
      base = hex(widget.initial.base);
  late int motif = widget.initial.motif;
  late double radius = widget.initial.radius;
  late bool lake = widget.initial.lake;
  String hex(int v) => v.toRadixString(16).padLeft(6, '0').toUpperCase();
  int? parse(String v) => RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(v.trim())
      ? int.parse(v.trim().replaceAll('#', ''), radix: 16)
      : null;
  @override
  Widget build(BuildContext context) {
    final w = context.styles;
    final skin = Skin(
      name.trim(),
      parse(primary) ?? widget.initial.primary,
      parse(base) ?? widget.initial.base,
      motif,
      lake: lake,
      radius: radius,
    );
    final duplicate = w.all.any(
      (s) =>
          s.name == skin.name &&
          (!identical(s, widget.initial) || skins.contains(s)),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('自定义皮肤')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Theme(
            data: skin.theme(context.night),
            child: Builder(
              builder: (c) => ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Stack(
                  children: [
                    Positioned.fill(child: SkinBanner(preview: skin)),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            skin.name.isEmpty ? '我的计划' : skin.name,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: c.ink,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Chip(
                            label: Text(
                              '效果预览',
                              style: TextStyle(color: c.palette.onPrimary),
                            ),
                            backgroundColor: c.teal,
                            side: BorderSide.none,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          TextFormField(
            initialValue: name,
            maxLength: 20,
            decoration: InputDecoration(
              labelText: '皮肤名称',
              errorText: duplicate ? '请换个名称' : null,
            ),
            onChanged: (v) => setState(() => name = v),
          ),
          for (final a in [true, false]) ...[
            Text(
              a ? '主色 · 按钮与强调' : '底色 · 背景与卡片',
              style: TextStyle(color: context.muted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 3,
              runSpacing: 3,
              children: [
                for (final sample in skins)
                  InkWell(
                    onTap: () => setState(() {
                      if (a) {
                        primary = hex(sample.primary);
                        primaryField.currentState?.didChange(primary);
                      } else {
                        base = hex(sample.base);
                        baseField.currentState?.didChange(base);
                      }
                    }),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: a ? sample.seed : sample.wash,
                        child:
                            parse(a ? primary : base) ==
                                (a ? sample.primary : sample.base)
                            ? Icon(
                                Icons.check,
                                size: 17,
                                color: a ? Colors.white : Colors.black,
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 12),
              child: TextFormField(
                key: a ? primaryField : baseField,
                initialValue: a ? primary : base,
                onChanged: (v) => setState(() {
                  if (a) {
                    primary = v;
                  } else {
                    base = v;
                  }
                }),
                decoration: InputDecoration(
                  labelText: a ? '主色 · HEX' : '底色 · HEX',
                  hintText: '例如 697DBF',
                  prefixIcon: Icon(
                    Icons.circle,
                    color: a ? skin.seed : skin.wash,
                  ),
                  errorText: parse(a ? primary : base) == null
                      ? '请输入六位颜色值'
                      : null,
                ),
              ),
            ),
          ],
          SwitchListTile(
            title: const Text('叠加湖景'),
            value: lake,
            onChanged: (v) => setState(() => lake = v),
          ),
          Wrap(
            children: [
              for (int i = 0; i < motifs.length; i++)
                IconButton(
                  isSelected: motif == i,
                  style: IconButton.styleFrom(
                    backgroundColor: motif == i ? context.tint : null,
                  ),
                  icon: Icon(motifs[i]),
                  onPressed: () => setState(() => motif = i),
                ),
            ],
          ),
          Text('卡片圆角 · ${radius.round()}'),
          Slider(
            min: 4,
            max: 28,
            value: radius,
            onChanged: (v) => setState(() => radius = v),
          ),
          FilledButton(
            onPressed:
                duplicate ||
                    skin.name.isEmpty ||
                    parse(primary) == null ||
                    parse(base) == null
                ? null
                : () async {
                    await w.apply(save: skin);
                    if (context.mounted) Navigator.pop(context);
                  },
            child: const Text('保存并应用'),
          ),
        ],
      ),
    );
  }
}
