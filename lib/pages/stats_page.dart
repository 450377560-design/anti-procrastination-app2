import '../skin.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/plan_calendar.dart';
import '../widgets/project_summary.dart';
import '../models/project.dart';

import 'package:material_ui/material_ui.dart';
import 'package:fl_chart/fl_chart.dart';

import 'settings_equivalents_page.dart';

import '../db/dao_focus.dart';
import '../db/dao_task.dart';
import '../widgets/equivalents_card.dart';

class StatsPage extends StatefulWidget {
  final ValueChanged<DateTime> onDate;
  const StatsPage({super.key, required this.onDate});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    // 今日、本周时间范围
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = todayStart
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
    final weekStart = todayStart.subtract(
      Duration(days: todayStart.weekday - 1),
    );
    final weekEnd = weekStart
        .add(const Duration(days: 7))
        .subtract(const Duration(milliseconds: 1));

    // 今日/本周 专注分钟 & 会话
    int _sumMinutes(List<Map<String, Object?>> rows) {
      int total = 0;
      for (final r in rows) {
        final m = (r['seconds'] as int?) ?? 0;
        total += m;
      }
      return total ~/ 60;
    }

    final todaySessions = await FocusDao.loadSessionsBetween(
      todayStart,
      todayEnd,
    );
    final weekSessions = await FocusDao.loadSessionsBetween(weekStart, weekEnd);
    final focusTodayMin = _sumMinutes(todaySessions);
    final focusWeekMin = _sumMinutes(weekSessions);

    // 今日中断次数
    final todayInter = await FocusDao.loadInterruptionsBetween(
      todayStart,
      todayEnd,
    );
    final interruptToday = todayInter.length;

    // 今日休息时长（秒）
    final restSecToday = await FocusDao.restSecondsBetween(
      todayStart,
      todayEnd,
    );

    // 近 7 天打断分布
    final interAll = await FocusDao.loadInterruptionsBetween(
      todayStart.subtract(const Duration(days: 6)),
      todayEnd,
    );
    final interMap7 = <String, int>{};
    for (final it in interAll) {
      final reason = (it['reason'] as String?)?.trim();
      final key = (reason == null || reason.isEmpty) ? '未填写原因' : reason;
      interMap7[key] = (interMap7[key] ?? 0) + 1;
    }

    // 近 7 天专注分钟（柱状）
    final last7 = <int>[];
    for (int i = 6; i >= 0; i--) {
      final d0 = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: i));
      final d1 = d0
          .add(const Duration(days: 1))
          .subtract(const Duration(milliseconds: 1));
      final rows = await FocusDao.loadSessionsBetween(d0, d1);
      last7.add(_sumMinutes(rows));
    }

    // 连续达成 & 积分
    final streak = await FocusDao.streakDays();
    final points = await FocusDao.pointsTotal();

    // 本月任务日历 + 完成率
    String fmt(DateTime x) =>
        '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    final weekPlans = await TaskDao.projectCounts(fmt(weekStart), fmt(weekEnd));

    // 今日/近 7 日完成率
    final sevenStart = DateTime(now.year, now.month, now.day - 6);
    final first = DateTime(now.year, now.month);
    final counts = await TaskDao.countsByDateRange(
      fmt(sevenStart.isBefore(first) ? sevenStart : first),
      fmt(DateTime(now.year, now.month + 1, 0)),
    );
    final todayKey = fmt(todayStart);
    final todayTotal = counts[todayKey]?['total'] ?? 0;
    final todayDone = counts[todayKey]?['done'] ?? 0;
    int total7 = 0, done7 = 0;
    for (final entry in counts.entries) {
      if (entry.key.compareTo(fmt(sevenStart)) < 0 ||
          entry.key.compareTo(todayKey) > 0)
        continue;
      final v = entry.value;
      total7 += (v['total']) ?? 0;
      done7 += (v['done']) ?? 0;
    }
    final monthMin = await FocusDao.minutesThisMonth();
    final allMin = await FocusDao.minutesAll();

    return {
      'weekKey': fmt(weekStart),
      'focusTodayMin': focusTodayMin,
      'focusWeekMin': focusWeekMin,
      'sessionsToday': todaySessions.where((r) => r['completed'] == 1).length,
      'sessionsWeek': weekSessions.where((r) => r['completed'] == 1).length,
      'interruptToday': interruptToday,

      'restToday': restSecToday,
      'inter': interMap7,
      'last7': last7,

      'streak': streak,
      'points': points,

      'today': todayStart,
      'calendar': DayCounts.from(counts)
        ..removeWhere((key, _) => key.compareTo(fmt(first)) < 0),
      'projects': ProjectWeek.summarize(weekPlans, weekSessions),

      'todayTotal': todayTotal,
      'todayDone': todayDone,
      'total7': total7,
      'done7': done7,

      'focusMonthMin': monthMin,
      'focusAllMin': allMin,
    };
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError)
          return Center(
            child: FilledButton(
              onPressed: () => setState(() {
                _future = _load();
              }),
              child: const Text('统计加载失败，重试'),
            ),
          );
        final m = snap.requireData;
        return SafeArea(
          // ← 避免被 AppBar/刘海遮住
          child: RefreshIndicator(
            onRefresh: () async {
              setState(() {
                _future = _load();
              });
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '统计',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.tune),
                      label: const Text('时间换算设置'),
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SettingsEquivalentsPage(),
                          ),
                        );
                        if (mounted)
                          setState(() {
                            _future = _load();
                          });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _focusCard(
                        '今日专注',
                        m['focusTodayMin'] ?? 0,
                        m['sessionsToday'] ?? 0,
                        m['interruptToday'] ?? 0,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _focusCard(
                        '本周专注',
                        m['focusWeekMin'] ?? 0,
                        m['sessionsWeek'] ?? 0,
                        null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 今日/近7日完成率
                Row(
                  children: [
                    Expanded(
                      child: _rateCard(
                        '今日任务完成率',
                        m['todayDone'] ?? 0,
                        m['todayTotal'] ?? 0,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _rateCard(
                        '近 7 日完成率',
                        m['done7'] ?? 0,
                        m['total7'] ?? 0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: PlanCalendar(
                      initialDate: m['today'] as DateTime,
                      initialCounts: m['calendar'] as DayCounts,
                      onDate: widget.onDate,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if ((m['projects'] as List<ProjectWeek>).isNotEmpty) ...[
                  ProjectSummary(items: m['projects']),
                  const SizedBox(height: 12),
                ],
                WeeklyReview(week: m['weekKey'] as String),
                const SizedBox(height: 12),
                _streakCard(
                  (m['streak'] as int?) ?? 0,
                  (m['points'] as int?) ?? 0,
                ),
                const SizedBox(height: 12),
                _restCard((m['restToday'] as int?) ?? 0),
                const SizedBox(height: 12),

                // 近 7 天专注分钟柱状图
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '近 7 天专注时长（分钟）',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 12),
                        _bar7Days((m['last7'] as List<int>?) ?? const []),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 近 7 天打断分布（多色饼图 + 图例）
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '近 7 天打断分布',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 12),
                        _pieChart(
                          (m['inter'] as Map<String, int>?) ?? const {},
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                EquivalentsCard(
                  todayMinutes: m['focusTodayMin'],
                  weekMinutes: m['focusWeekMin'],
                  monthMinutes: m['focusMonthMin'],
                  allMinutes: m['focusAllMin'],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _focusCard(String title, int minutes, int sessions, int? interrupt) {
    return Container(
      decoration: BoxDecoration(
        color: interrupt == null ? context.tint : context.teal,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(15),
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: 'Roboto',
          color: interrupt == null ? context.ink : context.palette.onPrimary,
          fontSize: 14,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 8),
            Text(
              '$minutes 分钟',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('完成 $sessions 轮'),
            Text(interrupt == null ? '周一至今' : '中断 $interrupt 次'),
          ],
        ),
      ),
    );
  }

  Widget _rateCard(String title, int done, int total) {
    final pct = total == 0 ? 0.0 : (done / total);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: pct),
            const SizedBox(height: 6),
            Text('$done / $total（${(pct * 100).toStringAsFixed(0)}%）'),
          ],
        ),
      ),
    );
  }

  Widget _streakCard(int streak, int points) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.local_fire_department_outlined),
        title: Text('连续达成：$streak 天'),
        subtitle: Text('总积分：$points'),
      ),
    );
  }

  Widget _restCard(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final txt = h == 0 ? '$m 分 ${seconds % 60} 秒' : '$h 小时 $m 分钟';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.self_improvement_outlined),
        title: const Text('今日休息时长'),
        subtitle: Text(txt),
      ),
    );
  }

  Widget _bar7Days(List<int> mins) {
    final data = mins.length == 7 ? mins : List<int>.filled(7, 0);
    final maxV = (data.isEmpty ? 0 : data.reduce((a, b) => a > b ? a : b));
    return AspectRatio(
      aspectRatio: 1.6,
      child: BarChart(
        BarChartData(
          gridData: FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (value, meta) {
                  final labels = [
                    for (int i = 6; i > 0; i--)
                      '一二三四五六日'[DateTime.now()
                              .subtract(Duration(days: i))
                              .weekday -
                          1],
                    '今',
                  ];
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(labels[value.toInt().clamp(0, 6)]),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (int i = 0; i < 7; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: data[i].toDouble(),
                    width: 16,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
          ],
          maxY: (maxV == 0 ? 60 : (maxV * 1.2)).toDouble(),
        ),
      ),
    );
  }

  // 颜色盘（用于饼图和图例）
  static const _palette = <Color>[
    Color(0xFF26C6DA), // 青
    Color(0xFF66BB6A), // 绿
    Color(0xFFFFCA28), // 黄
    Color(0xFFEF5350), // 红
    Color(0xFFAB47BC), // 紫
    Color(0xFF8D6E63), // 褐
    Color(0xFF42A5F5), // 蓝
    Color(0xFFFFA726), // 橙
  ];

  Widget _pieChart(Map<String, int> inter) {
    if (inter.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('暂无打断数据')),
      );
    }
    final total = inter.values.fold<int>(0, (a, b) => a + b);
    final entries = inter.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(
      children: [
        SizedBox(
          height: 212,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 36,
              sections: [
                for (int i = 0; i < entries.length; i++)
                  PieChartSectionData(
                    value: entries[i].value.toDouble(),
                    color: _palette[i % _palette.length], // ← 不同颜色
                    title: '${((entries[i].value * 100) / total).round()}%',
                    radius: 56,
                    showTitle: false,
                    titleStyle: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // 图例
        ...entries.map((e) {
          final pct = ((e.value * 100) / total).toStringAsFixed(0);
          return ListTile(
            dense: true,
            leading: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: _palette[entries.indexOf(e) % _palette.length],
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            title: Text(e.key),
            trailing: Text('${e.value} · $pct%'),
          );
        }),
      ],
    );
  }
}

class WeeklyReview extends StatefulWidget {
  const WeeklyReview({super.key, required this.week});
  final String week;
  @override
  State<WeeklyReview> createState() => _ReviewState();
}

class _ReviewState extends State<WeeklyReview> {
  String key = '';
  final notes = TextEditingController();
  bool busy = true;
  @override
  void initState() {
    super.initState();
    load(widget.week);
  }

  Future<void> load(String week) async {
    final sp = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      key = week;
      notes.text = sp.getString('review.$week') ?? '';
      busy = false;
    });
  }

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('每周复盘', style: Theme.of(context).textTheme.titleMedium),
          if (!busy) ...[
            DropdownButton<String>(
              value: key,
              isExpanded: true,
              items: List.generate(52, (i) {
                final d = DateTime.parse(widget.week);
                final date = DateTime(
                  d.year,
                  d.month,
                  d.day - i * 7,
                ).toIso8601String().split('T').first;
                return DropdownMenuItem(
                  value: date,
                  child: Text('${i == 0 ? "本周 · " : ""}$date 起'),
                );
              }),
              onChanged: (s) {
                if (s != null) load(s);
              },
            ),
            TextField(
              controller: notes,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                filled: true,
                fillColor: context.paper,
                hintText: '有什么进展？卡在哪里？下周先做哪一步？',
              ),
              onChanged: (v) async {
                final week = key;
                await (await SharedPreferences.getInstance()).setString(
                  'review.$week',
                  v,
                );
              },
            ),
            Text(
              '修改自动保存',
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    ),
  );
}
