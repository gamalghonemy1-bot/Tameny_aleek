import 'dart:async';
import 'package:flutter/material.dart';
import 'services/geo_service.dart';
import 'services/local_db.dart';
import 'services/repo.dart';

/// Small status strip: internet, accuracy of the last position, how old it is,
/// and how many events still wait to be uploaded. Meant for a dark (gradient) background.
class SignalBar extends StatefulWidget {
  const SignalBar({super.key});
  @override
  State<SignalBar> createState() => _SignalBarState();
}

class _SignalBarState extends State<SignalBar> {
  bool? _online;
  double? _acc; // metres, null = unknown
  int? _ageSec;
  String _src = '';
  int _pending = 0;
  String _log = '';
  bool _showLog = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _refresh();
    _t = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final online = await GeoService.isOnline();
      final raw = await LocalDb.getMeta('fix_info');
      double? acc;
      int? age;
      var src = '';
      final p = (raw ?? '').split('|');
      if (p.length >= 3) {
        final ts = int.tryParse(p[0]);
        final a = double.tryParse(p[1]);
        if (ts != null) age = ((DateTime.now().millisecondsSinceEpoch - ts) / 1000).round();
        if (a != null && a >= 0) acc = a;
        src = p[2];
      }
      final dlog = (await LocalDb.getMeta('dlog')) ?? '';
      var pending = 0;
      try {
        pending = (await LocalDb.unsynced(Repo.uid)).length;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _online = online;
        _acc = acc;
        _ageSec = age;
        _src = src;
        _pending = pending;
        _log = dlog;
      });
    } catch (_) {}
  }

  String _ago(int s) {
    if (s < 60) return 'الآن';
    if (s < 3600) return 'منذ ${s ~/ 60} د';
    return 'منذ ${s ~/ 3600} ساعة';
  }

  @override
  Widget build(BuildContext context) {
    final online = _online;
    final acc = _acc;
    final stale = _ageSec != null && _ageSec! > 180;
    final accText = acc == null
        ? 'غير متاحة'
        : (acc <= 30 ? 'جيدة' : (acc <= 100 ? 'متوسطة' : 'ضعيفة')) + ' (±${acc.round()} م)';
    final accWarn = acc == null || acc > 100;
    Widget row(IconData i, String t, {bool warn = false}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(children: [
            Icon(i, size: 14, color: warn ? Colors.amberAccent : Colors.white70),
            const SizedBox(width: 6),
            Expanded(
                child: Text(t,
                    style: TextStyle(
                        fontSize: 11, color: warn ? Colors.amberAccent : Colors.white70))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row(online == false ? Icons.signal_wifi_off : Icons.network_check,
          online == null ? 'جاري فحص الاتصال...' : (online ? 'الإنترنت: متصل' : 'الإنترنت: غير متصل — الأحداث تُحفظ وتُرسل لاحقاً'),
          warn: online == false),
      row(accWarn ? Icons.gps_not_fixed : Icons.gps_fixed,
          'دقة الموقع: $accText${_src == 'last' ? ' • من آخر قراءة' : ''}${_src == 'hint' ? ' • من النظام' : ''}',
          warn: accWarn),
      if (_ageSec != null)
        row(Icons.update, 'آخر تحديث للموقع: ${_ago(_ageSec!)}${stale ? ' — قد لا يكون محدّثاً' : ''}',
            warn: stale),
      if (_pending > 0) row(Icons.cloud_upload_outlined, '$_pending حدث بانتظار الإرسال', warn: true),
      TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 26)),
        onPressed: () => setState(() => _showLog = !_showLog),
        child: Text(_showLog ? 'إخفاء سجل القرارات' : 'عرض سجل القرارات (للتشخيص)',
            style: const TextStyle(fontSize: 11, color: Colors.white60)),
      ),
      if (_showLog)
        Text(_log.isEmpty ? 'لا توجد قرارات مسجلة بعد' : _log.split('\n').reversed.take(12).join('\n'),
            style: const TextStyle(fontSize: 10, color: Colors.white60, height: 1.5)),
    ]);
  }
}
