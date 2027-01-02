import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'screens/splash_screen.dart';
import 'services/local_notification_backend.dart';
import 'services/visit_reminders.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (LocalNotificationBackend.isSupported) VisitReminders.install(LocalNotificationBackend());
  runApp(const RicoApp());
}

class RicoApp extends StatelessWidget {
  const RicoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MIVO',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      // العربية هي لغة التطبيق الوحيدة: تثبيتها هنا مع مُفوّضات الترجمة يجعل
      // الاتجاه RTL وكل نصوص ودجتس Material (قوائم النسخ/اللصق، التواريخ)
      // عربية تلقائياً، بدل تغليف كل شاشة بـ Directionality يدوياً.
      locale: const Locale('ar', 'SA'),
      supportedLocales: const [Locale('ar', 'SA'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const SplashScreen(),
    );
  }
}
