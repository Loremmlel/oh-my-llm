import 'package:flutter_test/flutter_test.dart';

import '../../tool/architecture/import_boundary_checker.dart';

void main() {
  final checker = ImportBoundaryChecker();
  test('同功能依赖默认实现、跨功能引用 domain 或 application 可通过', () {
    expect(
      checker.checkSources({
        'lib/features/a/application/controller.dart': "import '../data/store.dart';\nexport '../../b/application/query.dart';",
        'lib/features/b/application/query.dart':
            "import '../domain/model.dart';",
      }),
      isEmpty,
    );
  });

  test('层间与功能边界同时覆盖 package 和相对路径', () {
    for (final (source, target, rule) in [
      ('features/a/presentation/ui', '../data/store', 'PRESENTATION_TO_DATA'),
      (
        'features/a/presentation/ui',
        'package:oh_my_llm/core/persistence/db',
        'PRESENTATION_TO_CORE_PERSISTENCE',
      ),
      ('core/utils/id', '../../features/a/domain/id', 'CORE_TO_FEATURE'),
      (
        'features/a/application/controller',
        '../../b/data/store',
        'CROSS_FEATURE_DATA',
      ),
      (
        'features/a/presentation/ui',
        '../../b/presentation/ui',
        'CROSS_FEATURE_PRESENTATION',
      ),
      for (final layer in ['application', 'data', 'presentation'])
        ('features/a/domain/model', '../$layer/x', 'REVERSE_LAYER_DEPENDENCY'),
      for (final layer in ['application', 'data'])
        (
          'features/a/$layer/x',
          '../presentation/ui',
          'REVERSE_LAYER_DEPENDENCY',
        ),
      for (final folder in ['composition', 'platform'])
        (
          'features/a/application/controller',
          'package:oh_my_llm/app/$folder/x',
          'FEATURE_TO_APP',
        ),
      (
        'features/a/application/controller',
        'package:oh_my_llm/core/llm/protocols/x',
        'LLM_IMPLEMENTATION_BOUNDARY',
      ),
      ('core/llm/request', '../http/transport', 'LLM_IMPLEMENTATION_BOUNDARY'),
      for (final pkg in [
        'flutter',
        'flutter_riverpod',
        'riverpod',
        'riverpod_annotation',
        'sqlite3',
        'material_ui',
        'http',
        'shared_preferences',
        'flutter_secure_storage',
      ])
        (
          'features/a/domain/model',
          'package:$pkg/api',
          'DOMAIN_FRAMEWORK_DEPENDENCY',
        ),
    ]) {
      final result = checker.checkSources({
        'lib/$source.dart': "import '$target.dart';",
      });
      expect(result.single.ruleId, rule, reason: '$source -> $target');
    }
  });

  test('条件导出的分支也参与跨文件功能环检测，注释不构成边', () {
    final violations = checker.checkSources({
      'lib/features/a/domain/x.dart': "export '../../b/domain/y.dart';",
      'lib/features/b/domain/z.dart':
          "import 'local.dart'\n if (dart.library.io) '../../c/domain/y.dart';",
      'lib/features/c/domain/z.dart':
          "// import '../../b/domain/x.dart';\nimport '../../a/domain/y.dart';",
    });
    expect(violations.single.ruleId, 'FEATURE_CYCLE');
    expect(violations.single.message, contains('a -> b -> c -> a'));
    expect(violations.single.line, 2);
  });
}
