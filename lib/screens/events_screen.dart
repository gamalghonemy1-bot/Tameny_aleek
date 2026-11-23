import 'package:flutter/material.dart';
import '../services/repo.dart';

/// نص الإشعار بالعربية
String eventText(Map<String, dynamic> e) {
  final child = (e['child_name'] as String?)?.isNotEmpty == true ? e['child_name'] : 'الابن';
  final place = e['place_name'];
  return e['type'] == 'ENTER' ? 'وصل $child إلى $place بحمد الله' : 'غادر $child $place';
}

class EventsScreen extends StatelessWidget {
  final String fid;
  const EventsScreen({super.key, required this.fid});

  String _time(String iso) {
    final t = DateTime.parse(iso).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}  ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('سجل الوصول والمغادرة')),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: Repo.events(fid),
          builder: (_, snap) {
            final rows = snap.data ?? [];
            if (rows.isEmpty) {
              return const Center(
                  child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('لا توجد أحداث بعد.', textAlign: TextAlign.center),
              ));
            }
            return ListView(children: [
              for (final e in rows)
                ListTile(
                  leading: Icon(e['type'] == 'ENTER' ? Icons.login : Icons.logout,
                      color: e['type'] == 'ENTER' ? Colors.green : Colors.red),
                  title: Text(eventText(e)),
                  subtitle: Text(_time(e['occurred_at'] as String)),
                ),
            ]);
          },
        ),
      );
}
