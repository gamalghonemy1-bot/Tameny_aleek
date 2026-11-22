import 'package:flutter/material.dart';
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
  Widget build(BuildContext context) {
    final linked = widget.user['family_id'] != null;
    return Scaffold(
      appBar: AppBar(
        title: Text('أهلاً ${widget.user['name']}'),
        actions: [IconButton(icon: const Icon(Icons.logout), onPressed: Repo.logout)],
      ),
      body: linked ? _linkedView() : _joinView(),
    );
  }

  Widget _linkedView() => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.verified_user, size: 64, color: Colors.green),
            SizedBox(height: 12),
            Text('جهازك مرتبط بولي أمرك', style: TextStyle(fontSize: 18)),
            SizedBox(height: 8),
            Text('المواقع والمتابعة تُضاف في المرحلة التالية', textAlign: TextAlign.center),
          ]),
        ),
      );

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
