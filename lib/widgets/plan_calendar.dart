import '../skin.dart';

import 'package:material_ui/material_ui.dart';

import '../db/dao_task.dart';
import '../pages/plan_editor.dart';

const _amber = Color(0xffa45112);
typedef DayCounts = Map<String, Map<String, int>>;

Future<DateTime?> showPlanCalendar(BuildContext context, DateTime date) =>
    showModalBottomSheet<DateTime>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          child: PlanCalendar(
            initialDate: date,
            onDate: (day) => Navigator.pop(c, day),
          ),
        ),
      ),
    );

class PlanCalendar extends StatefulWidget {
  final DateTime initialDate;
  final DayCounts? initialCounts;
  final ValueChanged<DateTime> onDate;
  const PlanCalendar({
    super.key,
    required this.initialDate,
    this.initialCounts,
    required this.onDate,
  });
  @override
  State<PlanCalendar> createState() => _PlanCalendarState();
}

class _PlanCalendarState extends State<PlanCalendar> {
  bool heat = false;
  late DateTime month;
  late Future<DayCounts> counts;
  @override
  void initState() {
    super.initState();
    _load(widget.initialDate);
  }

  void _load(DateTime day) {
    month = DateTime(day.year, day.month);
    counts =
        widget.initialCounts != null &&
            DateUtils.isSameMonth(month, widget.initialDate)
        ? Future.value(widget.initialCounts!)
        : TaskDao.countsByDateRange(
            dayKey(month),
            dayKey(DateTime(month.year, month.month + 1, 0)),
          );
  }

  void _shift(int delta) =>
      setState(() => _load(DateTime(month.year, month.month + delta)));
  Future<void> _jump() async {
    final d = await showDatePicker(
      context: context,
      initialDate: month,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      helpText: '跳转到指定日期',
    );
    if (mounted && d != null) widget.onDate(d);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final offset = month.weekday - 1;
    final length = DateUtils.getDaysInMonth(month.year, month.month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: _jump,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    '${month.year}年${month.month}月',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => widget.onDate(now),
              child: const Text('今天'),
            ),
            IconButton(
              tooltip: '上个月',
              icon: const Icon(Icons.chevron_left),
              onPressed: month == DateTime(2000) ? null : () => _shift(-1),
            ),
            IconButton(
              tooltip: '下个月',
              icon: const Icon(Icons.chevron_right),
              onPressed: month == DateTime(2100, 12) ? null : () => _shift(1),
            ),
          ],
        ),
        FutureBuilder<DayCounts>(
          future: counts,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done)
              return const SizedBox(
                height: 210,
                child: Center(child: CircularProgressIndicator()),
              );
            if (snap.hasError)
              return TextButton(
                onPressed: () => _shift(0),
                child: const Text('读取失败，点击重试'),
              );
            final data = snap.requireData;
            int done = 0, past = 0, today = 0, future = 0;
            for (final e in data.entries) {
              final d = e.value;
              done += d['done']!;
              final left = d['total']! - d['done']!;
              final cmp = e.key.compareTo(dayKey(now));
              if (cmp < 0) {
                past += left;
              } else if (cmp == 0) {
                today += left;
              } else {
                future += left;
              }
            }
            return Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 10,
                  ),
                  decoration: BoxDecoration(
                    color: context.paper,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceAround,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _metric(true, '已完成 $done'),
                      _metric(false, '逾期 $past', period: -1),
                      _metric(false, '今日待办 $today'),
                      _metric(false, '未来 $future', period: 1),
                    ],
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        heat ? '深浅表示完成率，未来显示数量' : '点日期查看当天计划',
                        style: TextStyle(color: context.muted, fontSize: 13),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => heat = !heat),
                      icon: const Icon(Icons.grid_view_rounded, size: 16),
                      label: Text(heat ? '看数量' : '完成率热图'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    for (final w in '一二三四五六日'.split(''))
                      Expanded(
                        child: Center(
                          child: Text(
                            w,
                            style: TextStyle(
                              color: context.muted,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                for (int i = 0; i < length + offset; i += 7)
                  Row(
                    children: [
                      for (int col = 0; col < 7; col++)
                        Expanded(
                          child: i + col < offset || i + col >= length + offset
                              ? const SizedBox.shrink()
                              : _day(
                                  DateTime(
                                    month.year,
                                    month.month,
                                    i + col - offset + 1,
                                  ),
                                  now,
                                  data,
                                ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _day(DateTime day, DateTime now, DayCounts data) {
    final key = dayKey(day);
    final done = data[key]?['done'] ?? 0;
    final left = (data[key]?['total'] ?? 0) - done;
    final hasData = left + done > 0;
    final period = key.compareTo(dayKey(now)).sign;
    final ratio = hasData ? done / (done + left) : 0.0;
    final selected = DateUtils.isSameDay(day, widget.initialDate);
    final today = DateUtils.isSameDay(day, now);
    return Semantics(
      button: true,
      selected: selected,
      label: '${dateLabel(day)}，已完成 $done 项，未完成 $left 项',
      excludeSemantics: true,
      onTap: () => widget.onDate(day),
      child: InkWell(
        key: ValueKey('calendar-$key'),
        onTap: () => widget.onDate(day),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
          height: MediaQuery.textScalerOf(context).scale(15) > 20 ? 90 : 68,
          decoration: BoxDecoration(
            color: heat && hasData && period <= 0
                ? Color.lerp(context.card, context.teal, .08 + .34 * ratio)
                : selected
                ? context.tint
                : hasData
                ? context.card
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: selected || today
                ? Border.all(color: context.teal, width: today ? 1.6 : 1)
                : null,
          ),
          child: Column(
            children: [
              Expanded(
                flex: 4,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      color: today ? context.teal : context.ink,
                      fontWeight: hasData || today
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
              if (heat && hasData && period <= 0)
                Expanded(
                  flex: 7,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${(ratio * 100).round()}%',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: context.ink,
                        ),
                      ),
                    ),
                  ),
                )
              else if (hasData)
                Expanded(
                  flex: 7,
                  child: LayoutBuilder(
                    builder: (c, size) {
                      final stack =
                          size.maxWidth < 46 ||
                          done > 9 ||
                          left > 9 ||
                          MediaQuery.textScalerOf(c).scale(12) > 15;
                      return Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Flex(
                            mainAxisSize: MainAxisSize.min,
                            direction: stack ? Axis.vertical : Axis.horizontal,
                            children: [
                              _metric(true, '$done', small: true),
                              SizedBox(width: stack ? 0 : 5),
                              _metric(
                                false,
                                '$left',
                                small: true,
                                period: period,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                )
              else
                const Spacer(flex: 7),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metric(
    bool completed,
    String text, {
    bool small = false,
    int period = 0,
  }) {
    final color = readable(
      completed
          ? const Color(0xff107353)
          : period < 0
          ? const Color(0xffbc3936)
          : period > 0
          ? const Color(0xff2365ac)
          : _amber,
      context.card,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          completed
              ? Icons.check_rounded
              : period < 0
              ? Icons.error_outline
              : period > 0
              ? Icons.event_outlined
              : Icons.schedule_rounded,
          size: small ? 12 : 17,
          color: color,
        ),
        SizedBox(width: small ? 1 : 4),
        Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 14,
            height: 1.1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
