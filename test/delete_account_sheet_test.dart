import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rico_app/theme/app_theme.dart';
import 'package:rico_app/widgets/auth/delete_account_sheet.dart';

// بوابة تأكيد حذف الحساب، بلا شبكة: كل ما يُختبر هنا يحدث قبل أول نداء
// للخادم.
//
// الاختبار الأهم فيها هو الأول: الزر معطّل حتى تُكتب الكلمة. الحذف فوري
// وما له تراجع، فزر يُضغط بالغلط من جيب يمسح حساباً كاملاً. ومعه اختبار
// مقابل: البوابة خطوة واحدة لا سلسلة — مراجع آبل يرفض التطبيق إذا صار
// الحذف متاهة، فكتابة الكلمة وحدها لازم تكفي لتفعيل الزر.
void main() {
  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'SA'),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showDeleteAccountSheet(context),
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
  }

  FilledButton deleteButton(WidgetTester tester) {
    return tester.widget<FilledButton>(
      find.ancestor(of: find.text('احذف حسابي نهائياً'), matching: find.byType(FilledButton)),
    );
  }

  testWidgets('زر الحذف معطّل قبل كتابة كلمة التأكيد', (tester) async {
    await openSheet(tester);

    expect(deleteButton(tester).onPressed, isNull);
  });

  testWidgets('كتابة الكلمة الصحيحة وحدها تفعّل الزر', (tester) async {
    await openSheet(tester);

    await tester.enterText(find.byType(TextField), 'حذف');
    await tester.pump();

    expect(deleteButton(tester).onPressed, isNotNull);
  });

  testWidgets('كلمة غير الكلمة تبقي الزر معطّلاً', (tester) async {
    await openSheet(tester);

    await tester.enterText(find.byType(TextField), 'احذف');
    await tester.pump();

    expect(deleteButton(tester).onPressed, isNull);
  });

  // ما ينحذف وما يبقى مكتوبان في الورقة نفسها، لا في صفحة مساعدة: من يضغط
  // لازم يعرف أن طلباته تبقى عند المحل بلا اسمه قبل أن يضغط لا بعده.
  testWidgets('تقول بالضبط وش ينحذف ووش يبقى', (tester) async {
    await openSheet(tester);

    expect(find.text('ينحذف نهائياً'), findsOneWidget);
    expect(find.text('يبقى'), findsOneWidget);
    expect(find.textContaining('بطاقتك المهنية'), findsOneWidget);
    expect(find.textContaining('بلا اسمك'), findsOneWidget);
  });

  testWidgets('الرجوع يغلق الورقة بلا حذف', (tester) async {
    await openSheet(tester);

    // الورقة أطول من نافذة الاختبار (٨٠٠×٦٠٠)، فزر "رجوع" آخرها يحتاج
    // تمريراً إليه قبل الضغط — بدونه تقع الضغطة على ما تحته.
    await tester.ensureVisible(find.text('رجوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رجوع'));
    await tester.pumpAndSettle();

    expect(find.text('حذف الحساب'), findsNothing);
  });
}
