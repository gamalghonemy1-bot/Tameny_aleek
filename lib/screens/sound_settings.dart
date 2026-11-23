import 'package:flutter/material.dart';
import '../services/speech.dart';

class SoundSettingsScreen extends StatefulWidget {
  const SoundSettingsScreen({super.key});
  @override
  State<SoundSettingsScreen> createState() => _SoundSettingsScreenState();
}

class _SoundSettingsScreenState extends State<SoundSettingsScreen> {
  String? _msg;

  Future<void> _test() async {
    setState(() => _msg = null);
    final err = await Speech.speak('وصل أحمد إلى المدرسة بحمد الله', force: true);
    if (mounted) setState(() => _msg = err);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إعدادات الصوت')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SwitchListTile(
            title: const Text('نطق التنبيهات بالعربية'),
            subtitle: const Text('ينطق التطبيق وصول ومغادرة الأبناء عند وصول حدث جديد'),
            value: Speech.enabled,
            onChanged: (v) async {
              await Speech.setEnabled(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _test,
            icon: const Icon(Icons.record_voice_over),
            label: const Text('تجربة الصوت'),
          ),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_msg!, style: const TextStyle(color: Colors.red)),
            ),
          const SizedBox(height: 24),
          const Text('ملاحظات مهمة', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              '• مستوى الصوت يُضبط من أزرار الصوت في الجهاز (صوت الوسائط).\n'
              '• لن يُسمع الصوت إذا كان الجهاز على الصامت أو التطبيق مغلقاً.\n'
              '• النطق يعمل والتطبيق مفتوح. الإشعار مع التطبيق المغلق يحتاج خطوة لاحقة (Firebase).'),
        ]),
      );
}
