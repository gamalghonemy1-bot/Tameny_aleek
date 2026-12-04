import 'dart:async';
import 'package:flutter/material.dart';
import '../services/repo.dart';
import '../widgets.dart';

/// Arabic alert text (also what is spoken aloud)
String eventText(Map<String, dynamic> e) {
  final child = (e['child_name'] as String?)?.isNotEmpty == true ? e['child_name'] : 'الابن';
  final place = e['place_name'];
  return e['type'] == 'ENTER'
      ? 'وصل $child إلى $place بحمد الله'
      : 'غادر $child $place، راجع إن شاء الله';
}

/// " (قبل 12 دقيقة)" for events that arrived late; empty for fresh ones
String ageText(DateTime t) {
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 2) return '';
  if (m < 60) return ' (قبل $m دقيقة)';
  return ' (قبل ${m ~/ 60} ساعة)';
}

/// A table of movements for each child: place, event, time, date
class EventsView extends StatefulWidget {
  final String fid;
  const EventsView({super.key, required this.fid});
  @override
  State<EventsView> createState() => _EventsViewState();
}

class _EventsViewState extends State<EventsView> {
  List<Map<String, dynamic>> _rows = [];
  bool _loaded = false;
  String? _filter;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Repo.fetchEvents(widget.fid, limit: 300);
      if (mounted) {
        setState(() {
          _rows = r;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Widget _filterChip(String label, String? id) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
            label: Text(label),
            selected: _filter == id,
            onSelected: (_) => setState(() => _filter = id)),
      );

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final groups = <String, List<Map<String, dynamic>>>{};
    final names = <String, String>{};
    for (final e in _rows) {
      final id = e['child_id'] as String;
      groups.putIfAbsent(id, () => []).add(e);
      final n = e['child_name'] as String?;
      names[id] = (n != null && n.isNotEmpty) ? n : 'الابن';
    }
    if (groups.isEmpty) {
      return const EmptyState(
          icon: Icons.swap_vert_circle_outlined,
          text: 'لا توجد تحركات بعد.\nتظهر هنا عند وصول أبنائك للأماكن المحددة أو مغادرتها.');
    }
    final ids = groups.keys.where((id) => _filter == null || id == _filter).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (groups.length > 1)
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              _filterChip('الكل', null),
              for (final id in groups.keys) _filterChip(names[id]!, id),
            ]),
          ),
        for (final id in ids)
          Card(
            margin: const EdgeInsets.only(top: 12),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  CircleAvatar(
                    backgroundColor: kTeal.withValues(alpha: .12),
                    child: Text(names[id]![0],
                        style: const TextStyle(color: kDark, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(names[id]!,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: kTeal.withValues(alpha: .1), borderRadius: BorderRadius.circular(20)),
                    child: Text('${groups[id]!.length} حدث',
                        style: const TextStyle(color: kDark, fontSize: 12)),
                  ),
                ]),
              ),
              EventsTable(rows: [
                for (final e in groups[id]!.take(40))
                  EvRow(e['type'] as String, e['place_name'] as String,
                      DateTime.parse(e['occurred_at'] as String).toLocal()),
              ]),
              if (groups[id]!.length > 40)
                const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text('يظهر آخر 40 حدثاً',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey))),
            ]),
          ),
      ]),
    );
  }
}
