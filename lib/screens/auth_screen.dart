import 'package:flutter/material.dart';
import '../services/repo.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _register = false, _busy = false;
  String _role = 'parent';

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      if (_register) {
        if (_name.text.trim().isEmpty) throw 'اكتب الاسم';
        await Repo.register(_name.text, _email.text, _pass.text, _role);
      } else {
        await Repo.login(_email.text, _pass.text);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 30),
            showCloseIcon: true,
            content: Text(Repo.error(e)),
          ),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Icon(Icons.shield_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 8),
                Text('طمني عليك', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 24),
                if (_register) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'parent', label: Text('ولي أمر'), icon: Icon(Icons.family_restroom)),
                      ButtonSegment(value: 'child', label: Text('ابن'), icon: Icon(Icons.child_care)),
                    ],
                    selected: {_role},
                    onSelectionChanged: (s) => setState(() => _role = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: _name, decoration: const InputDecoration(labelText: 'الاسم', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                ],
                TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'البريد الإلكتروني', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: _pass, obscureText: true,
                    decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_register ? 'إنشاء حساب' : 'دخول'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _register = !_register),
                  child: Text(_register ? 'لدي حساب، تسجيل الدخول' : 'إنشاء حساب جديد'),
                ),
              ]),
            ),
          ),
        ),
      );
}
