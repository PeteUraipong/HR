import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'state/app_state.dart';
import 'ui/auth_page.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  runApp(const LeadboonApp());
}

class LeadboonApp extends StatefulWidget {
  const LeadboonApp({super.key});
  @override
  State<LeadboonApp> createState() => _LeadboonAppState();
}

class _LeadboonAppState extends State<LeadboonApp> {
  final state = AppState();

  @override
  void initState() {
    super.initState();
    state.start();
  }

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      notifier: state,
      child: MaterialApp(
        title: 'หรีดบุญ HR',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('th'),
        supportedLocales: const [Locale('th'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const RootGate(),
      ),
    );
  }
}

/// เลือกหน้าที่จะแสดงตามสถานะการล็อกอิน
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!AppConfig.isConfigured) return const _NotConfigured();
    if (!s.ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!s.signedIn) return const AuthPage();
    if (s.myEmployeeId == null) return const PendingPage();
    return const Shell();
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'ยังไม่ได้ตั้งค่า Supabase\nรันด้วย --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...\n(ดูวิธีใน README)',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}
