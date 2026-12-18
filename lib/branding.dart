import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'widgets.dart';

const kCompany = 'ملاذ للبرمجيات';
const kEngineer = 'م. جمال غنيمي';
const kPhoneLocal = '01027488896';
const kWhatsApp = '201027488896';
const kGold = Color(0xFFE6B85C);
const kVersion = 'v19';

/// Lets the branding bar (which sits above the app Navigator) show snack bars.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Opens a WhatsApp chat with the developer.
Future<void> contactDeveloper() async {
  final msg = Uri.encodeComponent('السلام عليكم، بخصوص تطبيق طمني عليك');
  final uri = Uri.parse('https://wa.me/$kWhatsApp?text=$msg');
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok) {
    await Clipboard.setData(const ClipboardData(text: kPhoneLocal));
    messengerKey.currentState?.showSnackBar(const SnackBar(
        content: Text('تعذّر فتح واتساب، تم نسخ الرقم: $kPhoneLocal')));
  }
}

/// Slim bar shown at the top of every screen.
class BrandBar extends StatelessWidget {
  const BrandBar({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Material(
      color: kDark,
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: SizedBox(
          height: 38,
          child: Row(children: [
            const SizedBox(width: 12),
            const Icon(Icons.code_rounded, size: 16, color: kGold),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'ملاذ للبرمجيات  |  م. جمال غنيمي',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            InkWell(
              onTap: contactDeveloper,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: const Color(0xFF25D366), borderRadius: BorderRadius.circular(14)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.chat_rounded, size: 14, color: Colors.white),
                  SizedBox(width: 4),
                  Text('تواصل',
                      style: TextStyle(
                          color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Welcome screen shown at launch, then hands over to [next].
class Welcome extends StatefulWidget {
  final Widget next;
  const Welcome({super.key, required this.next});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  bool _go = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 6), _next);
  }

  void _next() {
    _timer?.cancel();
    if (mounted && !_go) setState(() => _go = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_go) return widget.next;
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              colors: [kDark, kTeal], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 140,
                    height: 140,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: kGold,
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: .25),
                            blurRadius: 20,
                            offset: const Offset(0, 8))
                      ],
                    ),
                    child: ClipOval(
                      child: Container(
                        color: Colors.white,
                        child: Image.asset(
                          'assets/developer.jpg',
                          fit: BoxFit.cover,
                          width: 132,
                          height: 132,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.person_rounded, size: 80, color: kTeal),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(kCompany,
                      style: TextStyle(
                          color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Container(width: 64, height: 3, color: kGold),
                  const SizedBox(height: 14),
                  const Text('تقدّم لكم تطبيق «طمني عليك»',
                      style: TextStyle(color: Colors.white70, fontSize: 15)),
                  const SizedBox(height: 26),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(children: [
                      const Text(kEngineer,
                          style: TextStyle(
                              color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      const Text('مهندس برمجيات',
                          style: TextStyle(color: kGold, fontSize: 14)),
                      const SizedBox(height: 14),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.phone_rounded, size: 18, color: Colors.white70),
                        const SizedBox(width: 8),
                        const Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(kPhoneLocal,
                              style: TextStyle(
                                  color: Colors.white, fontSize: 18, letterSpacing: 1.2)),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                          onPressed: () {
                            _timer?.cancel();
                            contactDeveloper();
                          },
                          icon: const Icon(Icons.chat_rounded),
                          label: const Text('تواصل عبر واتساب'),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.white, foregroundColor: kDark),
                      onPressed: _next,
                      child: const Text('ابدأ الاستخدام'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('الإصدار $kVersion',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
