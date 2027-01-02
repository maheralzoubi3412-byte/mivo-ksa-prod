# إعداد البناء

`saudi.json` فيه رايتا البناء: `RICO_BRAND` (المعرّف المرسل للخادم مع كل نداء)
و`RICO_API` (عنوان الخادم). القيمتان هما الافتراضي في `lib/brand.dart` أيضاً.

```bash
flutter build appbundle --dart-define-from-file=config/markets/saudi.json
```

## التجربة المحلية

```bash
flutter run --dart-define-from-file=config/markets/saudi.json \
            --dart-define=RICO_API=http://localhost:3000
```

`--dart-define` تتقدّم على الملف، فتبدّل الخادم وحده.
