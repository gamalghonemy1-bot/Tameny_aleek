import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/push.dart';
import '../services/repo.dart';
import '../services/speech.dart';
import '../widgets.dart';
import 'events_screen.dart';
import 'locations_screen.dart';
import 'sound_settings.dart';

class ParentHome extends StatefulWidget {
  final Map<String, dynamic> user;
  const ParentHome({super.key, required this.user});
  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome> {
  final _seen = <String>{};
  bool _first = true;
  bool _checking = false;
  int _tab = 0;
  List<Map<String, dynamic>> _events = [];
  List<Map<String, dynamic>> _places = [];
  Timer? _timer;

  String get _fid => widget.user['family_id'] as String;

  @override
  void initState() {
    super.initState();
    Speech.init();
    Push.register().then((e) {
      if (e != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e), duration: const Duration(seconds: 15), showCloseIcon: true));
      }
    });
    _check();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// يفحص الأحداث الجديدة: تنبيه على الشاشة + نطق عربي (مرة واحدة لكل حدث)
  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final list = await Repo.fetchEvents(_fid, limit: 100);
      var places = _places;
      try {
        places = await Repo.fetchLocations(_fid);
      } catch (_) {}
      final fresh = [for (final e in list) if (!_seen.contains(e['id'])) e];
      for (final e in list) {
        _seen.add(e['id'] as String);
      }
      if (!mounted) return;
      setState(() {
        _events = list;
        _places = places;
      });
      if (_first) {
        _first = false;
      } else {
        final items = fresh.reversed.toList();
        for (var i = 0; i < items.length; i++) {
          if (!mounted) break;
          HapticFeedback.heavyImpact();
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(SnackBar(
              duration: const Duration(seconds: 8),
              showCloseIcon: true,
              content: Text(eventText(items[i]), style: const TextStyle(fontSize: 16)),
            ));
          if (i >= items.length - 3) await Speech.speak(eventText(items[i]));
        }
      }
    } catch (_) {
    } finally {
      _checking = false;
    }
  }

  Future<void> _addChild() async {
    String code;
    try {
      code = await Repo.createPairingCode();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Repo.error(e))));
      }
      return;
    }
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('كود ربط الابن'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('أدخل هذا الكود في تطبيق الابن خلال 15 دقيقة (يُستخدم مرة واحدة):'),
          const SizedBox(height: 16),
          SelectableText(code,
              style: const TextStyle(fontSize: 32, letterSpacing: 4, fontWeight: FontWeight.bold)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const Text('نسخ'),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('تم')),
        ],
      ),
    );
  }

  Future<void> _unlink(String childId, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('إلغاء ربط $name؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('تراجع')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إلغاء الربط')),
        ],
      ),
    );
    if (ok == true) await Repo.unlinkChild(childId);
  }

  Widget _stat(IconData i, String v, String l) => Expanded(
        child: Column(children: [
          Icon(i, color: Colors.white70, size: 22),
          const SizedBox(height: 4),
          Text(v,
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          Text(l, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      );

  Widget _childCard(Map<String, dynamic> c) {
    Map<String, dynamic>? last;
    for (final e in _events) {
      if (e['child_id'] == c['child_id']) {
        last = e;
        break;
      }
    }
    final name = (c['name'] as String?) ?? '';
    String label = 'لا توجد أحداث بعد';
    Color color = Colors.grey;
    DateTime? t;
    if (last != null) {
      final enter = last['type'] == 'ENTER';
      label = enter ? 'داخل ${last['place_name']}' : 'غادر ${last['place_name']}';
      color = enter ? Colors.green.shade700 : Colors.orange.shade800;
      t = DateTime.parse(last['occurred_at'] as String).toLocal();
    }
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: kTeal.withValues(alpha: .12),
            child: Text(name.isNotEmpty ? name[0] : '؟',
                style: const TextStyle(color: kDark, fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Row(children: [
                Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Flexible(child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
              ]),
              if (t != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('${fmtDate(t)} • ${fmtTime(t)}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ),
            ]),
          ),
          PopupMenuButton<String>(
            onSelected: (_) => _unlink(c['child_id'], name),
            itemBuilder: (_) => const [PopupMenuItem(value: 'unlink', child: Text('إلغاء الربط'))],
          ),
        ]),
      ),
    );
  }

  Widget _dashboard() {
    final now = DateTime.now();
    final todayCount = _events.where((e) {
      final t = DateTime.parse(e['occurred_at'] as String).toLocal();
      return t.year == now.year && t.month == now.month && t.day == now.day;
    }).length;
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: Repo.children(_fid),
      builder: (_, snap) {
        final kids = snap.data ?? [];
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
          GradientCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('أهلاً ${widget.user['name']}',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('اطمئن على أبنائك لحظة بلحظة', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 18),
              Row(children: [
                _stat(Icons.child_care, '${kids.length}', 'الأبناء'),
                _stat(Icons.place, '${_places.length}', 'المواقع'),
                _stat(Icons.bolt, '$todayCount', 'أحداث اليوم'),
              ]),
            ]),
          ),
          const SizedBox(height: 18),
          const Text('أبنائي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (kids.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Card(
                child: EmptyState(
                    icon: Icons.person_add_alt_1,
                    text: 'لم تضف أي ابن بعد.\nاضغط «إضافة ابن» للحصول على كود الربط.'),
              ),
            )
          else
            for (final c in kids) _childCard(c),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['طمني عليك', 'سجل التحركات', 'المواقع الآمنة'];
    final body = switch (_tab) {
      0 => _dashboard(),
      1 => EventsView(key: const ValueKey('events'), fid: _fid),
      _ => LocationsView(key: const ValueKey('places'), fid: _fid),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          IconButton(
            tooltip: 'إعدادات الصوت',
            icon: const Icon(Icons.volume_up_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SoundSettingsScreen())),
          ),
          IconButton(
              tooltip: 'تسجيل الخروج',
              icon: const Icon(Icons.logout),
              onPressed: Repo.logout),
        ],
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: _addChild,
              icon: const Icon(Icons.person_add),
              label: const Text('إضافة ابن'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(
              icon: Icon(Icons.swap_vert), selectedIcon: Icon(Icons.swap_vert_circle), label: 'التحركات'),
          NavigationDestination(
              icon: Icon(Icons.place_outlined), selectedIcon: Icon(Icons.place), label: 'المواقع'),
        ],
      ),
      body: body,
    );
  }
}
