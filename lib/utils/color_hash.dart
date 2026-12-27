import '../skin.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/project.dart';

const projectPalette = <String, Color>{
  '琥珀': Color(0xff98510e),
  '松绿': Color(0xff09735c),
  '蓝莓': Color(0xff454ba2),
  '湖蓝': Color(0xff086988),
  '陶红': Color(0xffa94733),
  '青竹': Color(0xff496b22),
  '藤紫': Color(0xff7443aa),
  '蔷薇': Color(0xffa12f61),
  '栗棕': Color(0xff855432),
  '海蓝': Color(0xff245fac),
  '孔雀': Color(0xff007074),
};

Color colorFromString(String value) {
  final key = projectKey(value);
  if (key.isEmpty) return const Color(0xff566575);
  var h = 2166136261;
  for (final r in key.runes) {
    h = ((h ^ r) * 16777619) & 0x7fffffff;
  }
  return projectPalette.values.elementAt(h % projectPalette.length);
}

/// Overrides are per normalized project, not bound to today's position.
class ProjectColors extends ChangeNotifier {
  SharedPreferences? _prefs;
  String _key(String project) => 'projectColor.${projectKey(project)}';
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    if (hasListeners) notifyListeners();
  }

  Color of(String project) {
    final name = _prefs?.getString(_key(project));
    return projectPalette[name] ?? colorFromString(project);
  }

  Future<void> set(String project, String? name) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    if (name == null) {
      await prefs.remove(_key(project));
    } else {
      await prefs.setString(_key(project), name);
    }
    if (hasListeners) notifyListeners();
  }
}

class ProjectTheme extends InheritedNotifier<ProjectColors> {
  const ProjectTheme({
    super.key,
    required ProjectColors colors,
    required super.child,
  }) : super(notifier: colors);
  static ProjectColors read(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProjectTheme>()!.notifier!;
  static Color color(BuildContext context, String name) => context.night
      ? readable(
          Color.lerp(read(context).of(name), Colors.white, .48)!,
          context.card,
        )
      : read(context).of(name);
}
