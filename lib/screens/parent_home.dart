import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/push.dart';
import '../services/repo.dart';
import '../services/speech.dart';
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
  Timer? _timer;

  String get _fid => widget.user['family_id'] as String;

  @override
  void initState() {
    super.initState();
    Speech.init();
    Push.register().then((e) {
      if (e != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e),
            duration: const Duration(seconds: 15),
            showCloseIcon: true));
      }
    });
    _check();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _check());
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
      final list = await Repo.fetchEvents(_fid, limit: 20);
      final fresh = [for (final e in list) if (!_seen.contains(e['id'])) e];
      for (final e in list) {
        _seen.add(e['id'] as String);
      }
      if (_first) {
        _first = false;
      } else if (mounted) {
        for (final e in fresh.reversed) {
          HapticFeedback.heavyImpact();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            showCloseIcon: true,
            content: Text(eventText(e), style: const TextStyle(fontSize: 16)),
          ));
          await Speech.speak(eventText(e));
        }
      }
    } catch (_) {}
    _checking = false;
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
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('إلغاء الربط')),
        ],
      ),
    );
    if (ok == true) await Repo.unlinkChild(childId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('أهلاً ${widget.user['name']}'),
          actions: [
            IconButton(
              tooltip: 'إعدادات الصوت',
              icon: const Icon(Icons.volume_up),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const SoundSettingsScreen())),
            ),
            IconButton(
              tooltip: 'سجل الوصول والمغادرة',
              icon: const Icon(Icons.history),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => EventsScreen(fid: _fid))),
            ),
            IconButton(
              tooltip: 'المواقع الآمنة',
              icon: const Icon(Icons.place),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => LocationsScreen(fid: _fid))),
            ),
            IconButton(icon: const Icon(Icons.logout), onPressed: Repo.logout),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _addChild,
          icon: const Icon(Icons.person_add),
          label: const Text('إضافة ابن'),
        ),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: Repo.children(_fid),
          builder: (_, snap) {
            final rows = snap.data ?? [];
            if (rows.isEmpty) {
              return const Center(
                  child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('لم تضف أي ابن بعد.\nاضغط «إضافة ابن» للحصول على كود الربط.',
                    textAlign: TextAlign.center),
              ));
            }
            return ListView(children: [
              for (final c in rows)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.child_care)),
                  title: Text(c['name']),
                  subtitle: const Text('مرتبط'),
                  trailing: IconButton(
                    icon: const Icon(Icons.link_off),
                    onPressed: () => _unlink(c['child_id'], c['name']),
                  ),
                ),
            ]);
          },
        ),
      );
}
