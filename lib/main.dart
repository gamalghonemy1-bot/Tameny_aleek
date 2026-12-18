import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'branding.dart';
import 'config.dart';
import 'screens/activation_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/child_home.dart';
import 'screens/parent_home.dart';
import 'services/repo.dart';
import 'widgets.dart';

const appVersion = kVersion;

/// Latest errors that happened in the app (shown in a red bar at the bottom of the screen)
final appErrors = ValueNotifier<String>('');

void _log(Object e) {
  var t = '$e\n${appErrors.value}';
  if (t.length > 700) t = t.substring(0, 700);
  appErrors.value = t;
}

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => _log(d.exception);
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    runApp(const TammenyApp());
  }, (e, s) => _log(e));
}

class TammenyApp extends StatelessWidget {
  const TammenyApp({super.key});

  ThemeData _theme() {
    final r14 = BorderRadius.circular(14);
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: kTeal),
      scaffoldBackgroundColor: const Color(0xFFF4F8F8),
      appBarTheme: const AppBarTheme(
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: Color(0xFF123B3C),
        titleTextStyle:
            TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF123B3C)),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFE2EBEB))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF1F6F6),
        border: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide.none),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(borderRadius: r14)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: kTeal.withValues(alpha: .15),
      ),
    );
  }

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
        theme: _theme(),
        scaffoldMessengerKey: messengerKey,
        builder: (context, child) => Stack(children: [
          Positioned.fill(
            child: Column(children: [
              const BrandBar(),
              Expanded(
                child: MediaQuery.removePadding(
                    context: context, removeTop: true, child: child!),
              ),
            ]),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ValueListenableBuilder<String>(
              valueListenable: appErrors,
              builder: (_, v, __) => v.isEmpty
                  ? const SizedBox.shrink()
                  : Material(
                      color: Colors.red.shade900,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(children: [
                          Expanded(
                              child: SelectableText(v,
                                  style: const TextStyle(color: Colors.white, fontSize: 11))),
                          IconButton(
                              icon: const Icon(Icons.close, color: Colors.white),
                              onPressed: () => appErrors.value = ''),
                        ]),
                      ),
                    ),
            ),
          ),
        ]),
        home: const Welcome(next: Gate()),
      );
}

/// Routes the user by sign-in state and role (parent / child).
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
                return const _Loading(info: 'جاري التحميل...');
              }
              final p = snap.data;
              if (p == null) {
                return _Loading(info: 'لم يُعثر على ملف شخصي لهذا الحساب\nالمعرّف: ${s.user.id}');
              }
              if (p['_error'] != null) return _Loading(info: 'خطأ: ${p['_error']}');
              return p['role'] == 'parent'
                  ? LicenseGate(fid: p['family_id'] as String, child: ParentHome(user: p))
                  : ChildHome(user: p);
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
