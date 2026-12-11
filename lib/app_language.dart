import 'package:flutter/material.dart';

class AppLocaleScope extends InheritedWidget {
  const AppLocaleScope({
    super.key,
    required this.locale,
    required this.onLocaleChanged,
    required super.child,
  });

  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  static AppLocaleScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppLocaleScope>();
    assert(scope != null, 'AppLocaleScope is missing from the widget tree.');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppLocaleScope oldWidget) =>
      locale != oldWidget.locale;
}

extension AppTranslation on BuildContext {
  bool get isEnglish => AppLocaleScope.of(this).locale.languageCode == 'en';

  String tr(String spanish, String english) => isEnglish ? english : spanish;
}

class LanguageToggle extends StatelessWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppLocaleScope.of(context);
    final isEnglish = scope.locale.languageCode == 'en';
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🇪🇸'),
          Semantics(
            label: context.tr('Cambiar idioma', 'Change language'),
            child: Switch(
              value: isEnglish,
              onChanged: (value) => scope.onLocaleChanged(
                value ? const Locale('en', 'GB') : const Locale('es', 'ES'),
              ),
            ),
          ),
          const Text('🇬🇧'),
        ],
      ),
    );
  }
}
