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
  String _status = 'لم تُفعَّل المتابعة بعد';
  bool _ok = false;
  int _places = 0;
  List<Map<String, Object?>> _events = [];
  Timer? _timer;

  String? get _fid => widget.user['family_id'] as String?;

  @override
  void initState() {
    super.initState();
    _loadEvents();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _loadEvents());
    if (_fid != null) _start();
  }

  @override
  void didUpdateWidget(ChildHome old) {
    super.didUpdateWidget(old);
    if (old.user['family_id'] == null && _fid != null) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    final e = await LocalDb.events();
    if (mounted) setState(() => _events = e);
  }

  Future<void> _start() async {
    final fid = _fid;
    if (fid == null) return;
    setState(() => _status = 'جاري تفعيل المتابعة...');
    List<Map<String, dynamic>> places;
    try {
      places = await Repo.fetchLocations(fid);
    } catch (_) {
      if (mounted) {
        setState(() {
          _ok = false;
          _status = 'تعذر جلب المواقع، تأكد من الإنترنت ثم اضغط تحديث';
        });
      }
      return;
    }
    final err = await GeoService.start(places);
    if (!mounted) return;
    setState(() {
      _places = places.length;
      _ok = err == null;
      _status = err ??
          (places.isEmpty
              ? 'المتابعة مفعّلة، لكن ولي الأمر لم يضف مواقع بعد'
              : 'المتابعة مفعّلة على ${places.length} موقع');
    });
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

  Widget _linkedView() => ListView(padding: const EdgeInsets.all(16), children: [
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
              const Text(
                  'ولي أمرك يتابع وصولك ومغادرتك للأماكن المحددة فقط، ولا يرى موقعك في أي وقت آخر.',
                  style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                FilledButton.tonal(onPressed: _start, child: const Text('تحديث المواقع')),
                if (!_ok) OutlinedButton(onPressed: openAppSettings, child: const Text('فتح الإعدادات')),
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
            trailing: const Text('محفوظ محلياً', style: TextStyle(fontSize: 11)),
          ),
      ]);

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
