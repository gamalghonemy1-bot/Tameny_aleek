import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/geo_service.dart';
import '../services/local_db.dart';
import '../services/repo.dart';

class ChildHome extends StatefulWidget {
  final Map<String, dynamic> user;
  const ChildHome({super.key, required this.user});
  @override
  State<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends State<ChildHome> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _syncing = false;
  String _status = 'اضغط «تفعيل المتابعة» لبدء المتابعة';
  bool _ok = false;
  List<Map<String, Object?>> _events = [];
  Timer? _timer;

  String? get _fid => widget.user['family_id'] as String?;

  @override
  void initState() {
    super.initState();
    _sync();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _sync());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    try {
      final e = await LocalDb.events();
      if (mounted) setState(() => _events = e);
    } catch (_) {}
  }

  /// يرسل الأحداث غير المُزامَنة للسيرفر؛ وبدون إنترنت تبقى محفوظة محلياً وتعاد المحاولة لاحقاً.
  Future<void> _sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      if (_fid != null) {
        final pending = await LocalDb.unsynced();
        if (pending.isNotEmpty) {
          final done = await Repo.syncEvents(pending);
          await LocalDb.markSynced(done);
        }
      }
    } catch (_) {
      // لا يوجد اتصال: سنحاول مجدداً
    }
    _syncing = false;
    await _loadEvents();
  }

  Future<void> _start() async {
    final fid = _fid;
    if (fid == null) return;
    setState(() => _status = 'جاري تفعيل المتابعة...');
    try {
      final places = await Repo.fetchLocations(fid);
      final err = await GeoService.start(places);
      if (!mounted) return;
      setState(() {
        _ok = err == null;
        _status = err ??
            (places.isEmpty
                ? 'المتابعة مفعّلة، لكن ولي الأمر لم يضف مواقع بعد'
                : 'المتابعة مفعّلة على ${places.length} موقع');
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _ok = false;
          _status = 'تعذر التفعيل: $e';
        });
      }
    }
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    try {
      await Repo.joinFamily(_code.text);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Repo.error(e))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('أهلاً ${widget.user['name']}'),
          actions: [IconButton(icon: const Icon(Icons.logout), onPressed: Repo.logout)],
        ),
        body: _fid == null ? _joinView() : _linkedView(),
      );

  Widget _linkedView() {
    final pending = _events.where((e) => e['synced'] == 0).length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(_ok ? Icons.verified_user : Icons.warning_amber,
                  color: _ok ? Colors.green : Colors.orange),
              const SizedBox(width: 8),
              Expanded(child: Text(_status)),
            ]),
            const SizedBox(height: 8),
            Text(pending == 0 ? 'المزامنة: كل الأحداث وصلت لولي الأمر' : 'المزامنة: $pending حدث بانتظار الإنترنت',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            const Text(
                'ولي أمرك يتابع وصولك ومغادرتك للأماكن المحددة فقط، ولا يرى موقعك في أي وقت آخر.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: _start, child: const Text('تفعيل المتابعة')),
              OutlinedButton(onPressed: openAppSettings, child: const Text('فتح الإعدادات')),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      const Text('سجل حركتك', style: TextStyle(fontWeight: FontWeight.bold)),
      if (_events.isEmpty)
        const Padding(
            padding: EdgeInsets.all(16),
            child: Text('لا توجد أحداث بعد. تظهر هنا عند دخولك أو خروجك من مكان محدد.')),
      for (final e in _events)
        ListTile(
          leading: Icon(e['type'] == 'ENTER' ? Icons.login : Icons.logout,
              color: e['type'] == 'ENTER' ? Colors.green : Colors.red),
          title: Text('${e['type'] == 'ENTER' ? 'وصلت إلى' : 'غادرت'} ${e['place_name']}'),
          subtitle: Text((e['at'] as String).substring(0, 16).replaceFirst('T', ' ')),
          trailing: Text(e['synced'] == 1 ? 'تمت المزامنة' : 'محفوظ محلياً',
              style: const TextStyle(fontSize: 11)),
        ),
    ]);
  }

  Widget _joinView() => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('اطلب من ولي أمرك كود الربط وأدخله هنا',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            maxLength: 8,
            style: const TextStyle(fontSize: 24, letterSpacing: 4),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: _busy ? null : _join, child: const Text('ربط')),
          ),
        ]),
      );
}
