import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../branding.dart';
import '../services/license.dart';
import '../services/repo.dart';
import 'sos_view.dart';

/// Shows the parent screen only while the license is valid. Emergencies stay open.
class LicenseGate extends StatefulWidget {
  final String fid;
  final Widget child;
  const LicenseGate({super.key, required this.fid, required this.child});
  @override
  State<LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends State<LicenseGate> with WidgetsBindingObserver {
  LicenseState? _s;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    LicenseState s;
    try {
      s = await License.state();
    } catch (e) {
      s = LicenseState(false, 'خطأ: $e');
    }
    if (mounted) setState(() => _s = s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return s.allowed ? widget.child : ActivationScreen(fid: widget.fid, onActivated: _load);
  }
}

/// License status and activation. [onActivated] is set when this is the lock screen.
class ActivationScreen extends StatefulWidget {
  final String? fid;
  final VoidCallback? onActivated;
  const ActivationScreen({super.key, this.fid, this.onActivated});
  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  String _status = '...', _device = '...';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await License.deviceCode();
      final s = await License.state();
      if (!mounted) return;
      setState(() {
        _device = d;
        _status = s.text;
      });
      if (s.allowed) widget.onActivated?.call();
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الاشتراك والتفعيل')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(_status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 20),
          const Text('رقم الجهاز', textAlign: TextAlign.center),
          SelectableText(_device,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 22, letterSpacing: 2)),
          TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: _device)),
              icon: const Icon(Icons.copy),
              label: const Text('نسخ رقم الجهاز')),
          FilledButton(onPressed: _load, child: const Text('تحديث حالة الاشتراك')),
          TextButton(onPressed: contactDeveloper, child: const Text('تواصل مع المطوّر للتجديد')),
          if (widget.onActivated != null) ...[
            OutlinedButton.icon(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('الطوارئ')),
                            body: SosView(fid: widget.fid!)))),
                icon: const Icon(Icons.emergency),
                label: const Text('عرض الاستغاثات')),
            const TextButton(onPressed: Repo.logout, child: Text('تسجيل الخروج')),
          ],
        ]),
      );
}
