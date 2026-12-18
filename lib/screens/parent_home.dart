import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/push.dart';
import '../services/repo.dart';
import '../services/speech.dart';
import '../widgets.dart';
import 'activation_screen.dart';
import 'events_screen.dart';
import 'locations_screen.dart';
import 'sos_view.dart';
import 'sound_settings.dart';

class ParentHome extends StatefulWidget {
  final Map<String, dynamic> user;
  const ParentHome({super.key, required this.user});
  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome> {
  final _seen = <String>{};
  final _seenSos = <String>{};
  bool _first = true;
  bool _checking = false;
  int _tab = 0;
  int _recentSos = 0;
  List<Map<String, dynamic>> _events = [];
  List<Map<String, dynamic>> _places = [];
  Map<String, Map<String, dynamic>> _locs = {};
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

  bool _warnedVoice = false;

  /// Speaks the alert; if the device has no Arabic voice, plays the system alert sound and explains why (once).
  Future<void> _speakAlert(String text) async {
    final err = await Speech.speak(text);
    if (err != null) {
      SystemSound.play(SystemSoundType.alert);
      if (!_warnedVoice && mounted) {
        _warnedVoice = true;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err), duration: const Duration(seconds: 20), showCloseIcon: true));
      }
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final list = await Repo.fetchEvents(_fid, limit: 100);
      var places = _places;
      try {
        places = await Repo.fetchLocations(_fid);
      } catch (_) {}
      List<Map<String, dynamic>> sos = [];
      try {
        sos = await Repo.fetchSos(_fid, limit: 10);
      } catch (_) {}
      var locs = _locs;
      try {
        locs = await Repo.fetchChildLocations(_fid);
      } catch (_) {}

      final fresh = [for (final e in list) if (!_seen.contains(e['id'])) e];
      for (final e in list) {
        _seen.add(e['id'] as String);
      }
      final freshSos = [for (final s in sos) if (!_seenSos.contains(s['id'])) s];
      for (final s in sos) {
        _seenSos.add(s['id'] as String);
      }
      final cutoff = DateTime.now().subtract(const Duration(minutes: 30));
      final recent = sos
          .where((s) => DateTime.parse(s['created_at'] as String).toLocal().isAfter(cutoff))
          .length;

      if (!mounted) return;
      setState(() {
        _events = list;
        _places = places;
        _locs = locs;
        _recentSos = recent;
      });

      if (_first) {
        _first = false;
        return;
      }

      // SOS first: it has priority over any other alert
      for (final s in freshSos.reversed) {
        if (!mounted) break;
        final name = (s['child_name'] as String?)?.isNotEmpty == true ? s['child_name'] : 'الابن';
        HapticFeedback.heavyImpact();
        _speakAlert('استغاثة من $name. ${s['message']}');
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: Icon(Icons.emergency, color: Colors.red.shade700, size: 40),
            title: Text('استغاثة من $name!', style: TextStyle(color: Colors.red.shade700)),
            content: Text('«${s['message']}»', style: const TextStyle(fontSize: 17)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                onPressed: () {
                  Navigator.pop(ctx);
                  setState(() => _tab = 3);
                },
                child: const Text('عرض الموقع والصور'),
              ),
            ],
          ),
        );
      }

      // Arrival and departure events (only the last 3 are spoken)
      final items = fresh.reversed.toList();
      for (var i = 0; i < items.length; i++) {
        if (!mounted) break;
        final t = DateTime.parse(items[i]['occurred_at'] as String).toLocal();
        final stale = DateTime.now().difference(t).inMinutes >= 10;
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            showCloseIcon: true,
            content: Text(eventText(items[i]) + ageText(t), style: const TextStyle(fontSize: 16)),
          ));
        if (!stale && i >= items.length - 3) await _speakAlert(eventText(items[i]));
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

  double _distM(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }

  Future<void> _openMap(double lat, double lng) async {
    try {
      await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// "Where is the child now": inside which place, or how far from the nearest one.
  List<Widget> _nowWidgets(Map<String, dynamic> c) {
    final loc = _locs[c['child_id']];
    if (loc == null) {
      return [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('الموقع الحالي: لم يصل بعد',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
        ),
      ];
    }
    final lat = (loc['lat'] as num).toDouble();
    final lng = (loc['lng'] as num).toDouble();
    final acc = (loc['accuracy'] as num?)?.round();
    final upd = DateTime.parse(loc['updated_at'] as String).toLocal();
    final mins = DateTime.now().difference(upd).inMinutes;
    final stale = mins >= 15;
    String where = 'خارج الأماكن المحفوظة';
    String? nearest;
    var best = double.infinity;
    var bestInside = double.infinity;
    String? insideName;
    for (final p in _places) {
      final d = _distM(lat, lng, (p['lat'] as num).toDouble(), (p['lng'] as num).toDouble());
      if (d < best) {
        best = d;
        nearest = '${p['name']} (${d.round()} م)';
      }
      if (d <= (p['radius_m'] as num).toDouble() && d < bestInside) {
        bestInside = d;
        insideName = '${p['name']}';
      }
    }
    if (insideName != null) where = 'الآن داخل $insideName';
    final ago = mins < 1 ? 'الآن' : (mins < 60 ? 'منذ $mins د' : fmtTime(upd));
    return [
      const Divider(height: 16),
      Row(children: [
        const Icon(Icons.my_location, size: 16, color: kTeal),
        const SizedBox(width: 6),
        Flexible(
            child: Text(where,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
      ]),
      if (insideName == null && nearest != null)
        Text('أقرب مكان: $nearest', style: const TextStyle(fontSize: 12, color: Colors.grey)),
      Text(
        'آخر تحديث: $ago${acc != null ? ' • الدقة ±$acc م' : ''}'
        '${stale ? ' • قد لا يكون محدّثاً' : ''}',
        style: TextStyle(fontSize: 11, color: stale ? Colors.orange.shade800 : Colors.grey),
      ),
      TextButton.icon(
        style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        onPressed: () => _openMap(lat, lng),
        icon: const Icon(Icons.map_outlined, size: 16),
        label: const Text('الموقع على الخريطة', style: TextStyle(fontSize: 12)),
      ),
    ];
  }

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
              ..._nowWidgets(c),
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
          if (_recentSos > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  leading: const Icon(Icons.emergency, color: Colors.white),
                  title: const Text('استغاثة حديثة من أحد أبنائك',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: const Text('اضغط لعرض الموقع والصور',
                      style: TextStyle(color: Colors.white70)),
                  onTap: () => setState(() => _tab = 3),
                ),
              ),
            ),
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
    const titles = ['طمني عليك', 'سجل التحركات', 'المواقع الآمنة', 'الطوارئ'];
    final body = switch (_tab) {
      0 => _dashboard(),
      1 => EventsView(key: const ValueKey('events'), fid: _fid),
      2 => LocationsView(key: const ValueKey('places'), fid: _fid),
      _ => SosView(key: const ValueKey('sos'), fid: _fid),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          IconButton(
            tooltip: 'حالة الترخيص والتفعيل',
            icon: const Icon(Icons.verified_user_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ActivationScreen())),
          ),
          IconButton(
            tooltip: 'إعدادات الصوت',
            icon: const Icon(Icons.volume_up_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SoundSettingsScreen())),
          ),
          IconButton(
              tooltip: 'تسجيل الخروج',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await Push.unregister();
                await Repo.logout();
              }),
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
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          const NavigationDestination(
              icon: Icon(Icons.swap_vert),
              selectedIcon: Icon(Icons.swap_vert_circle),
              label: 'التحركات'),
          const NavigationDestination(
              icon: Icon(Icons.place_outlined), selectedIcon: Icon(Icons.place), label: 'المواقع'),
          NavigationDestination(
              icon: Badge(
                  isLabelVisible: _recentSos > 0,
                  label: Text('$_recentSos'),
                  child: const Icon(Icons.emergency_outlined)),
              selectedIcon: const Icon(Icons.emergency),
              label: 'الطوارئ'),
        ],
      ),
      body: body,
    );
  }
}
