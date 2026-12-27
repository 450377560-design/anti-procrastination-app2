import 'package:material_ui/material_ui.dart';

import 'focus_bridge.dart';

const paper = Color(0xfff7f9f6);
const teal = Color(0xff096657);
const ink = Color(0xff153d38);
const muted = Color(0xff506e67);
const tint = Color(0xffdceee7);

class LandscapeTimer extends StatelessWidget {
  final FocusState state;
  final int seconds;
  final bool done;
  final DateTime now;
  final VoidCallback? onEdit;
  const LandscapeTimer({
    super.key,
    required this.state,
    required this.seconds,
    required this.done,
    required this.now,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final end = now.add(Duration(seconds: seconds));
    final time = hhmm(TimeOfDay.fromDateTime(end));
    final label = state.running
        ? '专注中'
        : state.paused
        ? '已暂停'
        : done
        ? '本轮已完成'
        : '专注时长';
    final hint = state.paused
        ? '本轮共 ${state.minutes} 分钟'
        : done
        ? '休息一下吧'
        : '预计${end.day == now.day ? '' : '明天'} $time 结束';
    return Material(
      color: const Color(0xffe3f4ee),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          const Positioned.fill(
            child: Image(
              image: AssetImage('assets/lake.png'),
              fit: BoxFit.fitWidth,
              alignment: Alignment.bottomCenter,
              excludeFromSemantics: true,
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: width * .07),
                  Text(
                    label,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 2,
                    ),
                  ),
                  Semantics(
                    label: done
                        ? '已完成 ${state.minutes} 分钟'
                        : '${seconds ~/ 60} 分 ${seconds % 60} 秒',
                    hint: state.idle ? '点按修改专注时长' : null,
                    button: state.idle,
                    child: InkWell(
                      onTap: onEdit,
                      borderRadius: BorderRadius.circular(18),
                      child: ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              clockText(done ? 0 : seconds),
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                color: ink,
                                fontSize: width * .217,
                                height: 1.16,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                fontWeight: FontWeight.w600,
                                letterSpacing: -2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: muted, fontSize: 14),
                  ),
                  SizedBox(height: width * .48),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class Presets extends StatelessWidget {
  final int minutes;
  final bool disabled;
  final ValueChanged<int> onChoose;
  final VoidCallback onCustom;
  const Presets({
    super.key,
    required this.minutes,
    required this.disabled,
    required this.onChoose,
    required this.onCustom,
  });
  static const choices = [5, 25, 45];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final count = box.maxWidth < MediaQuery.textScalerOf(context).scale(302)
            ? 2
            : 4;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in [...choices, null])
              Builder(
                builder: (context) {
                  final selected =
                      m == minutes || (m == null && !choices.contains(minutes));
                  return SizedBox(
                    width: (box.maxWidth - (count - 1) * 8) / count,
                    child: Semantics(
                      selected: selected,
                      child: OutlinedButton(
                        onPressed: disabled
                            ? null
                            : m == null
                            ? onCustom
                            : () => onChoose(m),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: selected ? teal : muted,
                          backgroundColor: selected ? tint : Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 10,
                          ),
                          minimumSize: const Size(0, 48),
                          side: BorderSide(
                            width: selected ? 1.6 : 1,
                            color: selected ? teal : const Color(0xffd6e1db),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.bold
                                : FontWeight.w500,
                          ),
                        ),
                        child: Text(
                          m == null ? '自定义' : '$m 分钟',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class FocusOptions extends StatelessWidget {
  final FocusState data;
  final bool busy;
  final ValueChanged<bool> onLock, onPlanner;
  final VoidCallback onTime;
  const FocusOptions({
    super.key,
    required this.data,
    required this.busy,
    required this.onLock,
    required this.onPlanner,
    required this.onTime,
  });

  @override
  Widget build(BuildContext context) {
    final blocked = data.plannerOn && !data.notifications;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (data.idle) ...[
            _option(
              Icons.lock_outline_rounded,
              '锁屏显示',
              '开始时打开简洁计时页',
              data.lock,
              onLock,
            ),
            const Divider(
              height: 1,
              indent: 60,
              endIndent: 16,
              color: Color(0xffe6ece8),
            ),
          ],
          _option(
            Icons.bedtime_outlined,
            '晚间计划',
            blocked ? '通知被关闭，请检查权限' : '每天 ${hhmm(data.reminder)}  ·  提醒我规划明天',
            data.plannerOn,
            onPlanner,
            edit: onTime,
          ),
        ],
      ),
    );
  }

  Widget _option(
    IconData icon,
    String title,
    String description,
    bool value,
    ValueChanged<bool> change, {
    VoidCallback? edit,
  }) {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: busy ? null : edit ?? () => change(!value),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
              child: Row(
                children: [
                  Icon(icon, color: teal, size: 23),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            color: ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: edit != null ? teal : muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (edit != null)
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: muted,
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10, left: 4),
          child: Semantics(
            label: title,
            child: Switch(value: value, onChanged: busy ? null : change),
          ),
        ),
      ],
    );
  }
}
