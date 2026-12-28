import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/i18n.dart';
import 'state/app_state.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/login_screen.dart';
import 'ui/theme/app_theme.dart';

/// جذر التطبيق: يفتح شاشة الدخول أو الشاشة الرئيسية حسب الحالة.
class GPOSApp extends StatelessWidget {
  const GPOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    L.set(state.appLocale);
    return MaterialApp(
      title: 'GPOS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(palette: state.themePalette),
      locale: Locale(state.appLocale),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => Directionality(
        textDirection: L.isEnglish ? TextDirection.ltr : TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: SplashGate(
        child: state.isLoggedIn ? const HomeShell() : const LoginScreen(),
      ),
    );
  }
}

/// شاشة افتتاح بآية قصيرة قبل الدخول، بدون أي تأخير حقيقي على العمل.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child});

  final Widget child;

  @override
  State<SplashGate> createState() => SplashGateState();
}

class SplashGateState extends State<SplashGate> {
  /// مدة الشاشة الافتتاحية. المؤقت يشتغل مع التحميل بالتوازي، مو بعده.
  static const Duration hold = Duration(seconds: 5);

  bool _timeDone = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(hold, () {
      if (mounted) setState(() => _timeDone = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = context.watch<AppState>().isReady;
    // نطلع من الشاشة الافتتاحية لما يخلص الاثنين: الخمس ثواني والتحميل.
    if (_timeDone && ready) return widget.child;
    return Scaffold(
      backgroundColor: context.gc.bar,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.storefront, size: 56, color: Color(0xFFF3EAD7)),
            const SizedBox(height: 14),
            const Text('GPOS',
                style: TextStyle(
                    color: Color(0xFFF3EAD7),
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2)),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Text(
                'وَأَوْفُوا الْكَيْلَ إِذَا كِلْتُمْ وَزِنُوا بِالْقِسْطَاسِ الْمُسْتَقِيمِ',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: const Color(0xFFF3EAD7).withOpacity(0.85),
                    fontSize: 15,
                    height: 1.9),
              ),
            ),
            const SizedBox(height: 26),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Color(0xFFD4A94E)),
            ),
          ],
        ),
      ),
    );
  }
}
