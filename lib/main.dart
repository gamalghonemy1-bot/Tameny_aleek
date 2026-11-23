import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/child_home.dart';
import 'screens/parent_home.dart';
import 'services/repo.dart';

const appVersion = 'v3';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const TammenyApp());
}

class TammenyApp extends StatelessWidget {
  const TammenyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'طمني عليك',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(colorSchemeSeed: const Color(0xFF2E9E8F), useMaterial3: true),
        home: const Gate(),
      );
}

/// يوجّه المستخدم حسب حالة الدخول ودوره (ولي أمر / ابن).
class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: sb.auth.onAuthStateChange,
        builder: (_, __) {
          final s = sb.auth.currentSession;
          if (s == null) return const AuthScreen();
          return StreamBuilder<Map<String, dynamic>?>(
            key: ValueKey(s.user.id),
            stream: Repo.profile(s.user.id),
            builder: (_, snap) {
              if (snap.hasError) return _Loading(info: 'خطأ: ${snap.error}');
              if (snap.connectionState == ConnectionState.waiting) {
                return const _Loading(info: 'جاري تحميل الملف الشخصي...');
              }
              final p = snap.data;
              if (p == null) {
                return _Loading(info: 'لم يُعثر على ملف شخصي لهذا الحساب\nالمعرّف: ${s.user.id}');
              }
              if (p['_error'] != null) return _Loading(info: 'خطأ: ${p['_error']}');
              return p['role'] == 'parent' ? ParentHome(user: p) : ChildHome(user: p);
            },
          );
        },
      );
}

class _Loading extends StatelessWidget {
  final String info;
  const _Loading({required this.info});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              SelectableText(info, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              const Text(appVersion),
              const SizedBox(height: 8),
              TextButton(onPressed: Repo.logout, child: const Text('تسجيل الخروج')),
            ]),
          ),
        ),
      );
}
