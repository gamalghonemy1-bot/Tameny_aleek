import 'package:flutter/material.dart';

const kTeal = Color(0xFF0F8B8D);
const kDark = Color(0xFF0B5F61);

class EvRow {
  final String type; // ENTER / EXIT
  final String place;
  final DateTime time;
  const EvRow(this.type, this.place, this.time);
}

String two(int n) => n.toString().padLeft(2, '0');

String fmtTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${two(t.minute)} ${t.hour < 12 ? 'ص' : 'م'}';
}

String fmtDate(DateTime t) {
  final now = DateTime.now();
  final diff = DateTime(now.year, now.month, now.day)
      .difference(DateTime(t.year, t.month, t.day))
      .inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  return '${two(t.day)}/${two(t.month)}/${t.year}';
}

/// بطاقة بتدرج لوني للترويسات
class GradientCard extends StatelessWidget {
  final Widget child;
  const GradientCard({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [kDark, kTeal], begin: Alignment.topRight, end: Alignment.bottomLeft),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(color: kTeal.withValues(alpha: .25), blurRadius: 16, offset: const Offset(0, 6))
          ],
        ),
        child: child,
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState({super.key, required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 64, color: kTeal.withValues(alpha: .4)),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, height: 1.6)),
          ]),
        ),
      );
}

/// جدول الأحداث: المكان | الحدث | الساعة | التاريخ
class EventsTable extends StatelessWidget {
  final List<EvRow> rows;
  const EventsTable({super.key, required this.rows});

  Widget _c(Widget w) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11), child: w);

  Widget _chip(bool enter) {
    final c = enter ? Colors.green.shade700 : Colors.red.shade700;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(enter ? Icons.login : Icons.logout, size: 14, color: c),
          const SizedBox(width: 4),
          Text(enter ? 'وصل' : 'غادر',
              style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final head = TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: cs.onSurfaceVariant);
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.4),
        1: FlexColumnWidth(1.6),
        2: FlexColumnWidth(1.5),
        3: FlexColumnWidth(1.6),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
          horizontalInside: BorderSide(color: cs.outlineVariant.withValues(alpha: .6))),
      children: [
        TableRow(
          decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: .6)),
          children: [
            _c(Text('المكان', style: head)),
            _c(Text('الحدث', style: head)),
            _c(Text('الساعة', style: head)),
            _c(Text('التاريخ', style: head)),
          ],
        ),
        for (final r in rows)
          TableRow(children: [
            _c(Text(r.place,
                style: const TextStyle(fontWeight: FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis)),
            _c(_chip(r.type == 'ENTER')),
            _c(Text(fmtTime(r.time), style: const TextStyle(fontSize: 13))),
            _c(Text(fmtDate(r.time), style: const TextStyle(fontSize: 13))),
          ]),
      ],
    );
  }
}
