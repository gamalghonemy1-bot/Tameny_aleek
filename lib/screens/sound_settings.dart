import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/speech.dart';

class SoundSettingsScreen extends StatefulWidget {
  const SoundSettingsScreen({super.key});
  @override
  State<SoundSettingsScreen> createState() => _SoundSettingsScreenState();
}

class _SoundSettingsScreenState extends State<SoundSettingsScreen> {
  String? _msg;
  String? _diag;
  String? _bgLog;

  @override
  void initState() {
    super.initState();
    _loadLog();
  }

  /// What the background handler wrote the last time a spoken alert arrived while the app was closed.
  Future<void> _loadLog() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final v = p.getString('bg_speak_log');
    if (mounted) setState(() => _bgLog = v);
  }

  Future<void> _test(String text) async {
    setState(() => _msg = null);
    final err = await Speech.speak(text, force: true);
    if (mounted) setState(() => _msg = err);
  }

  Future<void> _diagnose() async {
    setState(() => _diag = 'جاري الفحص...');
    final d = await Speech.diagnose();
    if (mounted) setState(() => _diag = d);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إعدادات الصوت')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: SwitchListTile(
              title: const Text('نطق التنبيهات بالعربية'),
              subtitle: const Text('ينطق التطبيق وصول ومغادرة الأبناء عند وصول حدث جديد'),
              value: Speech.enabled,
              onChanged: (v) async {
                await Speech.setEnabled(v);
                if (mounted) setState(() {});
              },
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _test('وصل أحمد إلى المدرسة بحمد الله'),
            icon: const Icon(Icons.record_voice_over),
            label: const Text('تجربة صوت الوصول'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => _test('غادر أحمد المدرسة، راجع إن شاء الله'),
            icon: const Icon(Icons.record_voice_over_outlined),
            label: const Text('تجربة صوت المغادرة'),
          ),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SelectableText(_msg!, style: const TextStyle(color: Colors.red, height: 1.6)),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('آخر نطق وصل والتطبيق مغلق', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                SelectableText(_bgLog ?? 'لم تصل أي رسالة صوتية في الخلفية بعد',
                    style: const TextStyle(height: 1.6)),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                      onPressed: _loadLog,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('تحديث')),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _diagnose,
            icon: const Icon(Icons.search),
            label: const Text('فحص أصوات الجهاز'),
          ),
          if (_diag != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SelectableText(_diag!, style: const TextStyle(height: 1.6)),
            ),
          const SizedBox(height: 24),
          const Text('ملاحظات مهمة', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              '• لو ما سمعت صوتاً: ثبّت الصوت العربي من إعدادات الجهاز ← الإدارة العامة ← اللغة ← '
              'تحويل النص إلى كلام ← محرك Google ← ⚙ ← تثبيت بيانات الصوت ← العربية.\n'
              '• مستوى الصوت من أزرار الجهاز (صوت الوسائط)، ولن يُسمع إذا كان الجهاز على الصامت.\n'
              '• النطق والتطبيق مفتوح يعمل مباشرة. أما والتطبيق مغلق فهو محاولة يسمح بها أندرويد أحياناً فقط، '
              'فاجعل بطارية التطبيق «غير مقيّدة». والإشعار المكتوب يصلك في كل الأحوال.',
              style: TextStyle(height: 1.7)),
        ]),
      );
}
