// 微信式「选择发送日期」日期选择器：年/月下拉 + 周一开头日历 + 确定/取消
import 'package:flutter/material.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';

class YuzhanDatePicker extends StatefulWidget {
  const YuzhanDatePicker({
    super.key,
    required this.activeDates,
    this.initial,
  });

  final Set<DateTime> activeDates;
  final DateTime? initial;

  static Future<DateTime?> show(
    BuildContext context, {
    required Set<DateTime> activeDates,
    DateTime? initial,
  }) {
    return yzShowDialog<DateTime?>(
      context: context,
      barrierColor: context.yz.overlay,
      builder: (_) => YuzhanDatePicker(
        activeDates: activeDates,
        initial: initial,
      ),
    );
  }

  @override
  State<YuzhanDatePicker> createState() => _YuzhanDatePickerState();
}

class _YuzhanDatePickerState extends State<YuzhanDatePicker> {
  late int _year;
  late int _month;
  DateTime? _picked;

  @override
  void initState() {
    super.initState();
    final active = widget.activeDates.toList()..sort((a, b) => b.compareTo(a));
    final base = widget.initial ?? (active.isNotEmpty ? active.first : DateTime.now());
    _year = base.year;
    _month = base.month;
    _picked = widget.initial;
  }

  bool _hasRecord(int day) =>
      widget.activeDates.any((d) => d.year == _year && d.month == _month && d.day == day);

  DateTime _day(int day) => DateTime(_year, _month, day);

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final years = {
      DateTime.now().year,
      ...widget.activeDates.map((d) => d.year),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final firstWeekday = (DateTime(_year, _month, 1).weekday + 6) % 7; // 周一开头
    final daysInMonth = DateTime(_year, _month + 1, 0).day;
    final weekdays = ['一', '二', '三', '四', '五', '六', '日'];

    return Dialog(
      backgroundColor: p.bg2,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radiusLg)),
      child: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 20),
            const Text(
              '选择发送日期',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _dropdown(
                  context,
                  value: _year,
                  items: years,
                  label: (v) => '$v年',
                  onChanged: (v) => setState(() {
                    _year = v;
                    _picked = null;
                  }),
                ),
                const SizedBox(width: 12),
                _dropdown(
                  context,
                  value: _month,
                  items: List.generate(12, (i) => i + 1),
                  label: (v) => '$v月',
                  onChanged: (v) => setState(() {
                    _month = v;
                    _picked = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  for (final w in weekdays)
                    Expanded(
                      child: Center(
                        child: SizedBox(
                          height: 30,
                          child: Center(
                            child: Text(w,
                                style: TextStyle(fontSize: 12, color: p.fg2)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: firstWeekday + daysInMonth,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: 38,
                ),
                itemBuilder: (context, index) {
                  if (index < firstWeekday) return const SizedBox.shrink();
                  final day = index - firstWeekday + 1;
                  final has = _hasRecord(day);
                  final selected = _picked == _day(day);
                  return Center(
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Material(
                        color: selected
                            ? p.brandSafe
                            : has
                                ? p.brand10
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(p.radiusSm),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(p.radiusSm),
                          onTap: has
                              ? () => setState(() => _picked = _day(day))
                              : null,
                          child: Center(
                            child: Text(
                              '$day',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: has || selected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: selected
                                    ? p.onPrimary
                                    : has
                                        ? p.fg0
                                        : p.fg2.withValues(alpha: .5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Expanded(
                    child: YzButton('确定',
                        fullWidth: true,
                        onPressed: () => Navigator.of(context).pop(_picked)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: YzButton('取消',
                        variant: YzButtonVariant.outline,
                        fullWidth: true,
                        onPressed: () => Navigator.of(context).pop()),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }

  Widget _dropdown<T>(
    BuildContext context, {
    required T value,
    required List<T> items,
    required String Function(T) label,
    required ValueChanged<T> onChanged,
  }) {
    final p = context.yz;
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusSm),
        border: Border.all(color: p.brandFunc),
      ),
      child: DropdownButton<T>(
        value: value,
        underline: const SizedBox.shrink(),
        iconEnabledColor: p.brandFunc,
        style: TextStyle(fontSize: 14, color: p.fg0),
        items: [
          for (final item in items)
            DropdownMenuItem<T>(value: item, child: Text(label(item))),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}
