import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../services/sos_service.dart';

class _Step {
  final String text;
  final bool? ok; // null = in progress
  const _Step(this.text, [this.ok]);
}

class SosScreen extends StatefulWidget {
  const SosScreen({super.key});
  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  final Map<String, _Step> _steps = {
    'msg': const _Step('جاري إرسال رسالتك...'),
    'loc': const _Step('جاري تحديد موقعك...'),
    'cam': const _Step('جاري تشغيل الكاميرا...'),
    'up': const _Step('الصور: بانتظار الالتقاط'),
  };
  CameraController? _cam;

  @override
  void initState() {
    super.initState();
    SosService.trigger(
      onStep: (k, t, ok) {
        if (mounted) setState(() => _steps[k] = _Step(t, ok));
      },
      onCamera: (c) {
        if (mounted) setState(() => _cam = c);
      },
    );
  }

  Widget _row(_Step s) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(
            width: 26,
            height: 26,
            child: s.ok == null
                ? const CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)
                : Icon(s.ok! ? Icons.check_circle : Icons.error,
                    color: s.ok! ? Colors.greenAccent : Colors.orangeAccent),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(s.text, style: const TextStyle(color: Colors.white, fontSize: 15))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [Color(0xFF7A1010), Color(0xFFC62828)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(children: [
                    const Icon(Icons.emergency, size: 64, color: Colors.white),
                    const SizedBox(height: 8),
                    const Text('تم تفعيل الاستغاثة',
                        style: TextStyle(
                            color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(16)),
                      child: Column(children: [
                        for (final k in ['msg', 'loc', 'cam', 'up']) _row(_steps[k]!),
                      ]),
                    ),
                    if (_cam != null && _cam!.value.isInitialized)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox(height: 180, width: double.infinity, child: CameraPreview(_cam!)),
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Text(
                        'هذه الميزة لا تغني عن الاتصال بالطوارئ. في الخطر الشديد اتصل بالإسعاف أو الشرطة فوراً.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.white, foregroundColor: const Color(0xFF7A1010)),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('إغلاق'),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
