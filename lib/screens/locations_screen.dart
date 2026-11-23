import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../services/repo.dart';

const placeTypes = {
  'home': 'المنزل',
  'school': 'المدرسة',
  'university': 'الجامعة',
  'lessons': 'مركز دروس',
  'club': 'النادي',
  'training': 'مكان تدريب',
  'other': 'آخر',
};

class LocationsScreen extends StatelessWidget {
  final String fid;
  const LocationsScreen({super.key, required this.fid});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المواقع الآمنة')),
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
              return const Center(
                  child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                    'لا توجد مواقع بعد.\nقف في المكان المطلوب (مثل المدرسة) واضغط «إضافة موقع» ثم «استخدم موقعي الحالي».',
                    textAlign: TextAlign.center),
              ));
            }
            return ListView(children: [
              for (final l in rows)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.place)),
                  title: Text(l['name']),
                  subtitle: Text('${placeTypes[l['type']] ?? 'آخر'} • نصف القطر ${l['radius_m']} م'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => Repo.deleteLocation(l['id']),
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
      final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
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
      await Repo.addLocation(
          widget.fid, _name.text.trim(), _type, lat, lng, _radius.round());
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() {
        _msg = Repo.error(e);
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('موقع جديد'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم المكان')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _type,
              decoration: const InputDecoration(labelText: 'النوع'),
              items: [
                for (final e in placeTypes.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 8),
            Text('نصف القطر: ${_radius.round()} متر'),
            Slider(
                value: _radius,
                min: 100,
                max: 500,
                divisions: 8,
                onChanged: (v) => setState(() => _radius = v)),
            OutlinedButton.icon(
              onPressed: _busy ? null : _useMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('استخدم موقعي الحالي'),
            ),
            TextField(
                controller: _lat,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'خط العرض')),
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
