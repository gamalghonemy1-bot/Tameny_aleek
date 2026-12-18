import 'package:flutter/material.dart';
import '../branding.dart';
import '../services/license.dart';
import '../services/repo.dart';
import '../widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _invite = TextEditingController();
  final _phone = TextEditingController();
  String _device = '';
  bool _register = false, _busy = false;
  String _role = 'parent';

  @override
  void initState() {
    super.initState();
    License.deviceCode().then((d) {
      if (mounted) setState(() => _device = d);
    });
  }

  void _forgot() {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('نسيت كلمة المرور'),
        content: const Text(
            'تواصل مع ملاذ للبرمجيات من رقم تليفونك المسجل، وسنعطيك كلمة مرور جديدة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
          const FilledButton(onPressed: contactDeveloper, child: Text('تواصل معنا')),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      if (_register) {
        if (_name.text.trim().isEmpty) throw 'اكتب الاسم';
        if (_role == 'parent' && _invite.text.trim().isEmpty) {
          throw 'اكتب كود التفعيل (احصل عليه من ملاذ للبرمجيات)';
        }
        if (_role == 'parent' &&
            Repo.mobile(_email.text) == null &&
            _phone.text.trim().isEmpty) throw 'اكتب رقم التليفون';
        await Repo.register(_name.text, _email.text, _pass.text, _role,
            invite: _invite.text, phone: Repo.mobile(_email.text) ?? _phone.text, device: _device);
      } else {
        await Repo.login(_email.text, _pass.text);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 20),
          showCloseIcon: true,
          content: Text(Repo.error(e)),
        ));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [kDark, kTeal], begin: Alignment.topCenter, end: Alignment.bottomCenter),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .15), shape: BoxShape.circle),
                      child: const Icon(Icons.shield_rounded, size: 56, color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    const Text('طمني عليك',
                        style: TextStyle(
                            color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text('اطمئن على أبنائك أينما كانوا',
                        style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 24),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(children: [
                          if (_register) ...[
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                segments: const [
                                  ButtonSegment(
                                      value: 'parent',
                                      label: Text('ولي أمر'),
                                      icon: Icon(Icons.family_restroom)),
                                  ButtonSegment(
                                      value: 'child',
                                      label: Text('ابن'),
                                      icon: Icon(Icons.child_care)),
                                ],
                                selected: {_role},
                                onSelectionChanged: (s) => setState(() => _role = s.first),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                                controller: _name,
                                decoration: const InputDecoration(
                                    labelText: 'الاسم', prefixIcon: Icon(Icons.person_outline))),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                              controller: _email,
                              onChanged: (_) => setState(() {}),
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                  labelText: 'رقم التليفون أو البريد الإلكتروني',
                                  prefixIcon: Icon(Icons.person_pin_outlined))),
                          const SizedBox(height: 12),
                          TextField(
                              controller: _pass,
                              obscureText: true,
                              decoration: const InputDecoration(
                                  labelText: 'كلمة المرور',
                                  prefixIcon: Icon(Icons.lock_outline))),
                          if (_register && _role == 'parent') ...[
                            const SizedBox(height: 12),
                            if (Repo.mobile(_email.text) == null) ...[
                            TextField(
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                    labelText: 'رقم تليفون ولي الأمر',
                                    prefixIcon: Icon(Icons.phone_outlined))),
                            const SizedBox(height: 12),
                            ],
                            const Text('رقم الجهاز (ابعته للمطوّر)'),
                            SelectableText(_device,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(fontSize: 20, letterSpacing: 2)),
                            const SizedBox(height: 12),
                            TextField(
                                controller: _invite,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                    labelText: 'كود التفعيل',
                                    prefixIcon: Icon(Icons.vpn_key_outlined))),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                  onPressed: contactDeveloper,
                                  child: const Text('لا تملك كوداً؟ تواصل معنا')),
                            ),
                          ],
                          if (!_register)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                  onPressed: _forgot, child: const Text('نسيت كلمة المرور؟')),
                            ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _busy ? null : _submit,
                              child: _busy
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2))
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
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
