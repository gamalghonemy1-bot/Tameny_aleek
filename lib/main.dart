import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/child_home.dart';
import 'screens/parent_home.dart';
import 'services/repo.dart';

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
              final p = snap.data;
              if (p == null) return const _Loading();
              return p['role'] == 'parent' ? ParentHome(user: p) : ChildHome(user: p);
            },
          );
        },
      );
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
