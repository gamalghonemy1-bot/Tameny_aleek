import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/repo.dart';
import '../widgets.dart';

class SosView extends StatefulWidget {
  final String fid;
  const SosView({super.key, required this.fid});
  @override
  State<SosView> createState() => _SosViewState();
}

class _SosViewState extends State<SosView> {
  List<Map<String, dynamic>> _rows = [];
  final Map<String, String> _urls = {};
  final Map<String, String> _errs = {};
  bool _loaded = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Repo.fetchSos(widget.fid);
      for (final a in r) {
        for (final p in List<String>.from(a['photos'] ?? [])) {
          if (_urls.containsKey(p)) continue;
          try {
            _urls[p] = await sb.storage.from('sos-photos').createSignedUrl(p, 3600);
            _errs.remove(p);
          } catch (e) {
            _errs[p] = e.toString();
          }
        }
      }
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

  Future<void> _delete(Map<String, dynamic> a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف هذه الاستغاثة؟'),
        content: const Text('سيتم حذف الرسالة والموقع والصور نهائياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تراجع')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Repo.deleteSos(a);
      if (mounted) setState(() => _rows = [for (final r in _rows) if (r['id'] != a['id']) r]);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Repo.error(e))));
      }
    }
  }

  Future<void> _deleteAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف كل الاستغاثات؟'),
        content: const Text('سيتم حذف كل الاستغاثات القديمة وصورها نهائياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تراجع')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف الكل')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Repo.deleteAllSos(widget.fid);
      if (mounted) setState(() => _rows = []);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Repo.error(e))));
      }
    }
  }

  Future<void> _openMap(double lat, double lng) async {
    try {
      await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _zoom(String url) => showDialog(
        context: context,
        builder: (_) => Dialog(child: InteractiveViewer(child: Image.network(url))),
      );

  Widget _thumb(String p) {
    final url = _urls[p];
    final box = Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
          color: Colors.grey.shade200, borderRadius: BorderRadius.circular(12)),
      child: Icon(Icons.broken_image_outlined, color: Colors.grey.shade500),
    );
    if (url == null) return box;
    return GestureDetector(
      onTap: () => _zoom(url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(url,
            width: 96, height: 96, fit: BoxFit.cover, errorBuilder: (_, __, ___) => box),
      ),
    );
  }

  Widget _card(Map<String, dynamic> a) {
    final created = DateTime.parse(a['created_at'] as String).toLocal();
    final updated = DateTime.parse(a['updated_at'] as String).toLocal();
    final name = (a['child_name'] as String?)?.isNotEmpty == true ? a['child_name'] : 'الابن';
    final photos = List<String>.from(a['photos'] ?? []);
    final lat = (a['lat'] as num?)?.toDouble();
    final lng = (a['lng'] as num?)?.toDouble();
    final acc = (a['accuracy'] as num?)?.round();
    final waiting = photos.isEmpty && DateTime.now().difference(created).inMinutes < 3;
    final errs = [for (final p in photos) if (_errs[p] != null) _errs[p]!];
    return Card(
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.red.shade300, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: Colors.red.shade700,
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.emergency, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
                child: Text('استغاثة من $name',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
            Text('${fmtDate(created)} • ${fmtTime(created)}',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            IconButton(
              tooltip: 'حذف',
              visualDensity: VisualDensity.compact,
              onPressed: () => _delete(a),
              icon: const Icon(Icons.delete_outline, color: Colors.white),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.red.shade50, borderRadius: BorderRadius.circular(14)),
              child: Text('«${a['message']}»', style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(height: 12),
            if (lat != null && lng != null) ...[
              Row(children: [
                Icon(Icons.place, color: Colors.red.shade700, size: 20),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(
                        'آخر تحديث للموقع: ${fmtTime(updated)}${acc != null ? ' • الدقة ±$acc م' : ''}',
                        style: const TextStyle(fontSize: 13))),
              ]),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                onPressed: () => _openMap(lat, lng),
                icon: const Icon(Icons.map),
                label: const Text('فتح الموقع على الخريطة'),
              ),
            ] else
              const Text('الموقع غير متاح بعد', style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            if (photos.isNotEmpty) ...[
              Text('الصور (${photos.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 6),
              SizedBox(
                height: 96,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final p in photos)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: _thumb(p),
                    ),
                ]),
              ),
              if (errs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      'تعذر فتح الصور. السبب:\n${errs.first.length > 200 ? errs.first.substring(0, 200) : errs.first}',
                      style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
                ),
            ] else
              Text(waiting ? 'الصور في الطريق...' : 'لم تصل صور',
                  style: const TextStyle(color: Colors.grey)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    if (_rows.isEmpty) {
      return const EmptyState(
          icon: Icons.verified_user_outlined,
          text: 'لا توجد استغاثات.\nإذا ضغط أحد أبنائك زر الاستغاثة ستظهر رسالته وموقعه وصوره هنا فوراً.');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: _deleteAll,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('حذف كل الاستغاثات'),
          ),
        ),
        for (final a in _rows) _card(a),
      ]),
    );
  }
}
