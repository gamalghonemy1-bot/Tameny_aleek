import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../services/repo.dart';
import '../widgets.dart';

const placeTypes = {
  'home': 'المنزل',
  'school': 'المدرسة',
  'university': 'الجامعة',
  'lessons': 'مركز دروس',
  'club': 'النادي',
  'training': 'مكان تدريب',
  'other': 'آخر',
};

const placeIcons = {
  'home': Icons.home_rounded,
  'school': Icons.school_rounded,
  'university': Icons.account_balance_rounded,
  'lessons': Icons.menu_book_rounded,
  'club': Icons.sports_soccer_rounded,
  'training': Icons.fitness_center_rounded,
  'other': Icons.place_rounded,
};

class LocationsView extends StatelessWidget {
  final String fid;
  const LocationsView({super.key, required this.fid});

  Future<void> _delete(BuildContext context, Map<String, dynamic> l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('حذف «${l['name']}»؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('تراجع')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) await Repo.deleteLocation(l['id']);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => showDialog(context: context, builder: (_) => _AddDialog(fid: fid)),
          icon: const Icon(Icons.add_location_alt),
          label: const Text('إضافة موقع'),
        ),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: Repo.locations(fid),
          builder: (_, snap) {
            final rows = snap.data ?? [];
            if (rows.isEmpty) {
              return const EmptyState(
                  icon: Icons.location_off_outlined,
                  text:
                      'لا توجد مواقع بعد.\nقف في المكان المطلوب (مثل المدرسة) واضغط «إضافة موقع» ثم «استخدم موقعي الحالي».');
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
              for (final l in rows)
                Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: kTeal.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(14)),
                      child: Icon(placeIcons[l['type']] ?? Icons.place_rounded, color: kDark),
                    ),
                    title: Text(l['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${placeTypes[l['type']] ?? 'آخر'} • نصف القطر ${l['radius_m']} متر'),
                    trailing: IconButton(
                      icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
                      onPressed: () => _delete(context, l),
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}

class _AddDialog extends StatefulWidget {
  final String fid;
  const _AddDialog({required this.fid});
  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _name = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  String _type = 'school';
  double _radius = 150;
  bool _busy = false;
  String? _msg;

  Future<void> _useMyLocation() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw 'اسمح للتطبيق بالوصول إلى الموقع';
      }
      try {
        if (await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced) {
          await Geolocator.openAppSettings();
          throw 'فعّل «استخدام الموقع الدقيق» من إعدادات التطبيق ← الأذونات ← الموقع ثم ارجع';
        }
      } on String {
        rethrow;
      } catch (_) {}
      final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.best));
      _lat.text = pos.latitude.toStringAsFixed(6);
      _lng.text = pos.longitude.toStringAsFixed(6);
    } catch (e) {
      _msg = e is String ? e : 'تعذر تحديد الموقع، تأكد من تشغيل GPS';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    final lat = double.tryParse(_lat.text.trim());
    final lng = double.tryParse(_lng.text.trim());
    if (_name.text.trim().isEmpty || lat == null || lng == null) {
      setState(() => _msg = 'اكتب الاسم وحدد الإحداثيات');
      return;
    }
    setState(() => _busy = true);
    try {
      await Repo.addLocation(widget.fid, _name.text.trim(), _type, lat, lng, _radius.round());
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _msg = Repo.error(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('موقع جديد'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: _name, decoration: const InputDecoration(labelText: 'اسم المكان')),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _type,
              decoration: const InputDecoration(labelText: 'النوع'),
              items: [
                for (final e in placeTypes.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 10),
            Text('نصف القطر: ${_radius.round()} متر'),
            Slider(
                value: _radius,
                min: 20,
                max: 500,
                divisions: 48,
                onChanged: (v) => setState(() => _radius = v)),
            const Text('20 إلى 50 م أدق لكن قد يتذبذب أو يتأخر داخل المباني. الأفضل 100 م أو أكثر. وباعد بين الأماكن أكثر من ضعف نصف القطر.',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _busy ? null : _useMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('استخدم موقعي الحالي'),
            ),
            const SizedBox(height: 10),
            TextField(
                controller: _lat,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'خط العرض')),
            const SizedBox(height: 10),
            TextField(
                controller: _lng,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'خط الطول')),
            if (_msg != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_msg!, style: const TextStyle(color: Colors.red))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('حفظ')),
        ],
      );
}
