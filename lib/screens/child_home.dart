import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../signal_bar.dart';
import '../services/bg_sync.dart';
import '../services/geo_service.dart';
import '../services/local_db.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'sos_screen.dart';

class _Ready {
  final String label;
  final bool ok;
  const _Ready(this.label, this.ok);
}

class ChildHome extends StatefulWidget {
  final Map<String, dynamic> user;
  const ChildHome({super.key, required this.user});
  @override
  State<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends State<ChildHome> {
  final _code = TextEditingController();
  bool _busy = false, _syncing = false, _ok = false, _starting = false, _recBusy = false;
  String _status = 'جاري تجهيز المتابعة...';
  String _sig = '';
  String? _syncError;
  String? _bg;
  int _tick = 0;
  DateTime? _lastSos;
  List<Map<String, Object?>> _events = [];
  List<Map<String, Object?>> _states = [];
  List<_Ready> _ready = [];
  Timer? _timer;
  Timer? _recTimer;

  String? get _fid => widget.user['family_id'] as String?;

  @override
  void initState() {
    super.initState();
    _work();
    _checkReady();
    if (_fid != null) _start();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _work());
    _recTimer = Timer.periodic(const Duration(seconds: 20), (_) => _reconcile());
  }

  @override
  void didUpdateWidget(ChildHome old) {
    super.didUpdateWidget(old);
    if (old.user['family_id'] == null && _fid != null) _start(force: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recTimer?.cancel();
    super.dispose();
  }

  Future<void> _work() async {
    _tick++;
    await _sync();
    await _loadStates();
    if (_tick % 4 == 0) await _checkReady();
    if (_fid != null && _ok && _tick % 8 == 0) _start();
  }

  /// While the app is open, re-check every place against a fresh GPS reading every 20 seconds.
  Future<void> _reconcile() async {
    if (_fid == null || !_ok || _recBusy) return;
    _recBusy = true;
    await GeoService.reconcileNow();
    await GeoService.pushLastLocation();
    _recBusy = false;
    await _loadStates();
    await _sync();
  }

  Future<void> _loadEvents() async {
    try {
      final e = await LocalDb.events(Repo.uid);
      if (mounted) setState(() => _events = e);
    } catch (_) {}
  }

  Future<void> _loadStates() async {
    try {
      final s = await LocalDb.placeStates();
      final b = await LocalDb.getMeta('bg_sync');
      if (mounted) {
        setState(() {
          _states = s;
          _bg = b;
        });
      }
    } catch (_) {}
  }

  Future<void> _checkReady() async {
    try {
      final items = <_Ready>[
        _Ready('إذن الموقع «السماح طوال الوقت»', await Permission.locationAlways.isGranted),
        _Ready('تشغيل GPS', await Geolocator.isLocationServiceEnabled()),
        _Ready('البطارية غير مقيّدة للتطبيق', await Permission.ignoreBatteryOptimizations.isGranted),
        _Ready('إذن الكاميرا (للاستغاثة)', await Permission.camera.isGranted),
      ];
      if (mounted) setState(() => _ready = items);
    } catch (_) {}
  }

  Future<void> _fixPermissions() async {
    await Permission.location.request();
    await Permission.locationAlways.request();
    await Permission.ignoreBatteryOptimizations.request();
    await Permission.camera.request();
    await _checkReady();
    await _start(force: true);
  }

  /// Uploads this child's unsynced events; offline they stay stored and are retried.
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
      await Permission.camera.request();
      final places = await Repo.fetchLocations(fid);
      final sig =
          places.map((p) => '${p['id']}|${p['lat']}|${p['lng']}|${p['radius_m']}').join(',');
      if (!force && _ok && sig == _sig) return;
      if (mounted) setState(() => _status = 'جاري تفعيل المتابعة...');
      final err = await GeoService.start(places, Repo.uid);
      if (err == null) await BgSync.start();
      if (!mounted) return;
      setState(() {
        _ok = err == null;
        if (_ok) _sig = sig;
        _status = err ??
            (places.isEmpty
                ? 'المتابعة مفعّلة، لكن ولي الأمر لم يضف مواقع بعد'
                : 'المتابعة مفعّلة على ${places.length} موقع');
      });
      await _loadStates();
      await _checkReady();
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
    await BgSync.stop();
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

  String _bgText() {
    final b = _bg;
    if (b == null || !b.contains('|')) return 'لم يحدث رفع في الخلفية بعد';
    final i = b.indexOf('|');
    final t = DateTime.tryParse(b.substring(0, i));
    final st = b.substring(i + 1);
    final when = t == null ? '' : '${fmtDate(t)} ${fmtTime(t)} - ';
    return 'آخر رفع في الخلفية: $when${st == 'ok' ? 'نجح ✓' : 'فشل: $st'}';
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

  Widget _readyCard() {
    final allOk = _ready.isNotEmpty && _ready.every((r) => r.ok);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(allOk ? 'جاهزية الجهاز: كل شيء تمام ✓' : 'جاهزية الجهاز: يلزم ضبط بعض الإعدادات',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: allOk ? Colors.green.shade700 : Colors.orange.shade800)),
          const SizedBox(height: 8),
          for (final r in _ready)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Icon(r.ok ? Icons.check_circle : Icons.cancel,
                    size: 18, color: r.ok ? Colors.green : Colors.red.shade400),
                const SizedBox(width: 8),
                Expanded(child: Text(r.label, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          if (!allOk)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, children: [
                FilledButton.tonal(onPressed: _fixPermissions, child: const Text('ضبط تلقائي')),
                OutlinedButton(onPressed: openAppSettings, child: const Text('فتح الإعدادات')),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _stateRow(Map<String, Object?> s) {
    final inside = s['inside'];
    final dist = (s['dist'] as num?)?.round();
    final acc = (s['acc'] as num?)?.round();
    final radius = (s['radius'] as num?)?.round();
    String label;
    Color color;
    if (inside == null) {
      label = 'غير معروف';
      color = Colors.grey;
    } else if (inside == 1) {
      label = 'داخل';
      color = Colors.green.shade700;
    } else {
      label = 'خارج';
      color = Colors.orange.shade800;
    }
    final detail = dist == null
        ? 'لم يُقَس بعد'
        : 'البعد عن المركز: $dist م • الدقة ±${acc ?? '؟'} م • نصف القطر ${radius ?? '؟'} م';
    return ListTile(
      dense: true,
      leading: Icon(Icons.place, color: color),
      title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(detail, style: const TextStyle(fontSize: 11)),
        FutureBuilder<bool>(
          future: GeoService.hasWifi('${s['id']}'),
          builder: (ctx, snap) {
            final bound = snap.data == true;
            return TextButton.icon(
              style: TextButton.styleFrom(
                  padding: EdgeInsets.zero, minimumSize: const Size(0, 28), alignment: Alignment.centerRight),
              icon: Icon(bound ? Icons.wifi : Icons.wifi_find, size: 16),
              label: Text(bound ? 'الواي فاي مربوط (اضغط للإلغاء)' : 'اربط واي فاي هذا المكان',
                  style: const TextStyle(fontSize: 11)),
              onPressed: () async {
                final id = '${s['id']}';
                final msg = bound ? 'تم إلغاء الربط' : await GeoService.bindWifi(id);
                if (bound) await GeoService.unbindWifi(id);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                setState(() {});
              },
            );
          },
        ),
      ]),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration:
            BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
      ),
    );
  }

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
          Text(_bgText(), style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 6),
          const SignalBar(),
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
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      _readyCard(),
      const SizedBox(height: 18),
      const Text('أين أنا الآن؟', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Card(
        clipBehavior: Clip.antiAlias,
        child: _states.isEmpty
            ? const EmptyState(
                icon: Icons.location_searching,
                text: 'لا توجد أماكن بعد. يضيفها ولي الأمر من تطبيقه.')
            : Column(children: [for (final s in _states) _stateRow(s)]),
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
