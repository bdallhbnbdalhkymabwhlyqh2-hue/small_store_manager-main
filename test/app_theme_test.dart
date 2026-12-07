import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/theme/app_semantic_colors.dart';
import 'package:small_store_manager/core/theme/app_theme.dart';

void main() {
  group('AppTheme', () {
    test('provides a navy and teal light theme with semantic colors', () {
      final theme = AppTheme.light;
      final semantic = theme.extension<AppSemanticColors>();

      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, const Color(0xFF17324D));
      expect(theme.colorScheme.secondary, const Color(0xFF0F8B8D));
      expect(semantic, isNotNull);
      expect(semantic!.lowStock, semantic.warning);
      expect(semantic.outOfStock, semantic.error);
    });

    test('provides a readable dark theme and dark semantic colors', () {
      final theme = AppTheme.dark;
      final semantic = theme.extension<AppSemanticColors>();

      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF111820));
      expect(theme.colorScheme.surface, const Color(0xFF111820));
      expect(semantic, isNotNull);
      expect(semantic!.debt, semantic.error);
      expect(semantic.syncPending, semantic.info);
    });

    testWidgets('semantic colors are available through Theme.of', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (BuildContext context) {
              expect(AppSemanticColors.of(context).paid, isNotNull);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
    });
  });
}
