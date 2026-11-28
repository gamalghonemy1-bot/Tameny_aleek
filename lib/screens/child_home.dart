import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/geo_service.dart';
import '../services/local_db.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'sos_screen.dart';

class ChildHome extends StatefulWidget {
  final Map<String, dynamic> user;
  const ChildHome({super.key, required this.user});
  @override
  State<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends State<ChildHome> {
  final _code = TextEditingController();
  bool _busy = false, _syncing = false, _ok = false, _starting = false;
  String _status = 'جاري تجهيز المتابعة...';
  String _sig = '';
  String? _syncError;
  int _tick = 0;
  DateTime? _lastSos;
  List<Map<String, Object?>> _events = [];
  Timer? _timer;

  String? get _fid => widget.user['family_id'] as String?;

  @override
  void initState() {
    super.initState();
    _work();
    if (_fid != null) _start();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _work());
  }

  @override
  void didUpdateWidget(ChildHome old) {
    super.didUpdateWidget(old);
    if (old.user['family_id'] == null && _fid != null) _start(force: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _work() async {
    _tick++;
    await _sync();
    if (_fid != null && _ok && _tick % 8 == 0) _start();
  }

  Future<void> _loadEvents() async {
    try {
      final e = await LocalDb.events(Repo.uid);
      if (mounted) setState(() => _events = e);
    } catch (_) {}
  }

  Future<void> _sync({bool manual = false}) async {
    if (_syncing) return;
    _syncing = true;
    String? err;
    try {
      if (_fid != null) {
        final pending = await LocalDb.unsynced(Repo.uid);
        if (pending.isNotEmpty) {
          final done = await Repo.syncEvents(pending);
          await LocalDb.markSynced(done);
        }
      }
    } catch (e) {
      err = Repo.error(e);
    }
    _syncing = false;
    if (mounted) setState(() => _syncError = err);
    await _loadEvents();
    if (manual && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(err == null ? 'تمت المزامنة ✓' : 'فشلت المزامنة، تأكد من الإنترنت')));
    }
  }

  Future<void> _start({bool force = false}) async {
    final fid = _fid;
    if (fid == null || _starting) return;
    _starting = true;
    try {
      // إذن الكاميرا مسبقاً حتى لا يعطّل الاستغاثة وقت الحاجة
      await Permission.camera.request();
      final places = await Repo.fetchLocations(fid);
      final sig =
          places.map((p) => '${p['id']}|${p['lat']}|${p['lng']}|${p['radius_m']}').join(',');
      if (!force && _ok && sig == _sig) return;
      if (mounted) setState(() => _status = 'جاري تفعيل المتابعة...');
      final err = await GeoService.start(places, Repo.uid);
      if (!mounted) return;
      setState(() {
        _ok = err == null;
        if (_ok) _sig = sig;
        _status = err ??
            (places.isEmpty
                ? 'المتابعة مفعّلة، لكن ولي الأمر لم يضف مواقع بعد'
                : 'المتابعة مفعّلة على ${places.length} موقع');
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _ok = false;
          _status = 'تعذر التفعيل، تأكد من الإنترنت ثم اضغط «تحديث المواقع»';
        });
      }
    } finally {
      _starting = false;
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

  Future<void> _logout() async {
    await GeoService.stop();
    await Repo.logout();
  }

  void _sos() {
    final now = DateTime.now();
    if (_lastSos != null && now.difference(_lastSos!).inSeconds < 15) return;
    _lastSos = now;
    HapticFeedback.heavyImpact();
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SosScreen()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('أهلاً ${widget.user['name']}'),
          actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _logout)],
        ),
        body: _fid == null ? _joinView() : _linkedView(),
      );

  Widget _sosCard() => Card(
        color: const Color(0xFFFFEBEE),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.red.shade700, minimumSize: const Size(0, 56)),
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('اضغط مطولاً على الزر لإرسال الاستغاثة'))),
                onLongPress: _sos,
                icon: const Icon(Icons.emergency),
                label: const Text('استغاثة (اضغط مطولاً)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
                'يرسل لولي أمرك رسالة «أنا بخير، محتاج التواصل معكم» مع موقعك وثلاث صور من الكاميرا.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, height: 1.5)),
          ]),
        ),
      );

  Widget _linkedView() {
    final pending = _events.where((e) => e['synced'] == 0).length;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      _sosCard(),
      const SizedBox(height: 12),
      GradientCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_ok ? Icons.verified_user : Icons.warning_amber_rounded,
                color: Colors.white, size: 28),
            const SizedBox(width: 10),
            Expanded(
                child: Text(_status,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
          ]),
          const SizedBox(height: 12),
          Text(
              pending == 0
                  ? 'المزامنة: كل الأحداث وصلت لولي الأمر ✓'
                  : 'المزامنة: $pending حدث بانتظار الإرسال',
              style: const TextStyle(color: Colors.white70)),
          if (_syncError != null && pending > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  'تعذر الإرسال الآن وسيُعاد تلقائياً.\n'
                  '${_syncError!.length > 120 ? _syncError!.substring(0, 120) : _syncError!}',
                  style: const TextStyle(color: Colors.white60, fontSize: 11)),
            ),
          const SizedBox(height: 4),
          const Text(
              'ولي أمرك يتابع وصولك ومغادرتك للأماكن المحددة فقط، ولا يرى موقعك في أي وقت آخر.',
              style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(
                onPressed: () => _sync(manual: true), child: const Text('مزامنة الآن')),
            FilledButton.tonal(
                onPressed: () => _start(force: true), child: const Text('تحديث المواقع')),
            OutlinedButton(
              onPressed: openAppSettings,
              style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
              child: const Text('فتح الإعدادات'),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 18),
      const Text('سجل حركتي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Card(
        clipBehavior: Clip.antiAlias,
        child: _events.isEmpty
            ? const EmptyState(
                icon: Icons.swap_vert_circle_outlined,
                text: 'لا توجد أحداث بعد.\nتظهر هنا عند دخولك أو خروجك من مكان محدد.')
            : EventsTable(rows: [
                for (final e in _events)
                  EvRow(e['type'] as String, e['place_name'] as String,
                      DateTime.parse(e['at'] as String)),
              ]),
      ),
    ]);
  }

  Widget _joinView() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.link_rounded, size: 56, color: kTeal.withValues(alpha: .6)),
                const SizedBox(height: 12),
                const Text('اطلب من ولي أمرك كود الربط وأدخله هنا',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  textAlign: TextAlign.center,
                  maxLength: 8,
                  style: const TextStyle(fontSize: 24, letterSpacing: 4),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: _busy ? null : _join, child: const Text('ربط')),
                ),
              ]),
            ),
          ),
        ),
      );
}
