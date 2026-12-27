import 'utils/color_hash.dart';
import 'focus_page.dart';
import 'pages/tasks_page.dart';
import 'pages/stats_page.dart';
import 'models/task.dart';

import 'package:material_ui/material_ui.dart';

import 'skin.dart';
import 'pages/projects.dart';
import 'pages/preferences.dart';

void main() => runApp(const MyApp());

class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _styles = Wardrobe()..load();
  final _colors = ProjectColors()..load();
  @override
  void dispose() {
    _colors.dispose();
    _styles.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _styles,
      builder: (_, child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: '计划与专注',
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _styles.current.theme(false),
        darkTheme: _styles.current.theme(true),
        themeMode: _styles.mode,
        builder: (_, child) => StyleScope(
          styles: _styles,
          child: ProjectTheme(colors: _colors, child: child!),
        ),
        home: const HomePage(),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _plans = GlobalKey<TasksPageState>();
  final _focus = GlobalKey<FocusPageState>();
  int _page = 0;
  bool _active = false;
  int _revision = 0;

  void _open(int index) {
    if (index == 0) _plans.currentState?.refresh();
    setState(() => _page = index);
  }

  void _navigate(String destination) {
    if (destination == 'focus') return _open(1);
    final now = DateTime.now();
    final date = destination == 'tomorrow'
        ? DateTime(now.year, now.month, now.day + 1)
        : DateTime.tryParse(destination);
    if (date != null) {
      _open(0);
      _plans.currentState?.selectDate(date);
    }
  }

  void _select(Task task, {bool quick = false}) {
    _open(1);
    _focus.currentState?.selectTask(task, quick: quick);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: IndexedStack(
              index: _page,
              children: [
                TasksPage(
                  key: _plans,
                  onFocus: _select,
                  onQuick: (t) => _select(t, quick: true),
                ),
                FocusPage(
                  key: _focus,
                  onNavigate: _navigate,
                  onPick: () => _open(0),
                  onChanged: (active, changed) {
                    if (active != _active || changed)
                      setState(() {
                        _active = active;
                        if (changed) _revision++;
                      });
                    if (changed) _plans.currentState?.refresh();
                  },
                ),
                if (_page == 2)
                  StatsPage(
                    key: ValueKey(_revision),
                    onDate: (date) => _navigate(date.toIso8601String()),
                  )
                else
                  const SizedBox.shrink(),
                if (_page == 3)
                  ProjectsPage(onDay: (d) => _navigate(d.toIso8601String()))
                else
                  const SizedBox.shrink(),
                if (_page == 4)
                  PreferencesPage(
                    active: _active,
                    onRestore: () {
                      setState(() {
                        _page = 0;
                        _revision++;
                      });
                      _plans.currentState?.restored();
                      _focus.currentState?.afterRestore();
                    },
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _page,
        onDestinationSelected: _open,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.event_note_rounded),
            label: '计划',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _active,
              backgroundColor: context.teal,
              child: const Icon(Icons.timer_outlined),
            ),
            label: _active ? '计时中' : '专注',
          ),
          const NavigationDestination(
            icon: Icon(Icons.insights_rounded),
            label: '统计',
          ),
          const NavigationDestination(
            icon: Icon(Icons.folder_copy_outlined),
            label: '项目库',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
