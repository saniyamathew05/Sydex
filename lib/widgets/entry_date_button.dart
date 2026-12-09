import 'package:flutter/material.dart';

import '../theme/horizon_tokens.dart';

/// Compact date control shown in the top-right corner of every entry screen
/// and dialog. Reads "Today" by default and turns amber when an earlier day is
/// chosen, so a back-dated entry is never saved by accident.
class EntryDateButton extends StatelessWidget {
  const EntryDateButton({
    super.key,
    required this.date,
    required this.onChanged,
    this.helpText = 'Select date',
    this.enabled = true,
    this.allowFuture = false,
  });

  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final String helpText;
  final bool enabled;
  final bool allowFuture;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// "Today", "Yesterday" or "Wed, 18 Nov" (with the year when it differs).
  static String label(DateTime date) {
    final today = _day(DateTime.now());
    final day = _day(date);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    final base =
        '${_weekdays[day.weekday - 1]}, ${day.day} ${_months[day.month - 1]}';
    return day.year == today.year ? base : '$base ${day.year}';
  }

  Future<void> _pick(BuildContext context) async {
    final today = _day(DateTime.now());
    final last = allowFuture ? DateTime(2100) : today;
    final initial = _day(date).isAfter(last) ? last : _day(date);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: last,
      helpText: helpText,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isToday = _day(date) == _day(DateTime.now());
    final background = isToday
        ? scheme.surfaceContainerHigh
        : (isDark ? const Color(0xFF3A2E17) : HorizonTokens.warningSoft);
    final foreground = isToday
        ? scheme.onSurface
        : (isDark ? const Color(0xFFE9C98A) : const Color(0xFF7A5212));
    final text = label(date);

    return Semantics(
      button: true,
      label: 'Entry date, $text. Tap to change.',
      child: Tooltip(
        message: helpText,
        child: Material(
          color: background,
          shape: StadiumBorder(
            side: BorderSide(
              color: isToday
                  ? scheme.outlineVariant
                  : foreground.withValues(alpha: .35),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? () => _pick(context) : null,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: foreground,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      text,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 20,
                      color: foreground,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog title with the entry date in its top-right corner.
class EntryDialogTitle extends StatelessWidget {
  const EntryDialogTitle({
    super.key,
    required this.title,
    required this.date,
    required this.onChanged,
    this.helpText = 'Select date',
    this.allowFuture = false,
  });

  final String title;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final String helpText;
  final bool allowFuture;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(child: Text(title)),
      const SizedBox(width: 12),
      EntryDateButton(
        date: date,
        onChanged: onChanged,
        helpText: helpText,
        allowFuture: allowFuture,
      ),
    ],
  );
}
