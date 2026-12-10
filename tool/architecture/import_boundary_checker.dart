import 'dart:io';

/// 一条架构违规。
class ArchitectureViolation {
  const ArchitectureViolation({
    required this.ruleId,
    required this.sourcePath,
    required this.line,
    required this.importUri,
    required this.resolvedTarget,
    required this.message,
  });

  final String ruleId;
  final String sourcePath;

  /// 1-based 行号。
  final int line;
  final String importUri;
  final String? resolvedTarget;
  final String message;
}

typedef _FeatureEdge = ({String source, int line, String uri, String target});

/// 扫描 lib/**/*.dart 的 import/export 依赖方向，判定分层违规。
class ImportBoundaryChecker {
  /// 最近一次扫描的文件数。
  int fileCount = 0;

  static const _frameworkPackages = {
    'flutter',
    'flutter_riverpod',
    'riverpod',
    'riverpod_annotation',
    'sqlite3',
    'material_ui',
    'http',
    'shared_preferences',
    'flutter_secure_storage',
  };

  // 不要求首行就带分号：conditional import 常把 `if (...)` 续行放到下一行，
  // 分号在最后一行的末尾，单行正则会漏掉整个语句（见下方扫描循环的续行合并）。
  static final _directivePattern = RegExp(r'^(import|export)\s+(.+)$');
  // 不用 raw string：raw 字符串里 `\"` 是字面反斜杠+引号，双引号会提前终止字符串；
  // 普通字符串中 `\"` 才是转义引号，正则值即为 `'([^']+)'|"([^"]+)"`。
  static final _uriPattern = RegExp("'([^']+)'|\"([^\"]+)\"");

  /// 用内存 source map 检查（fixture 测试用）。key 是 `lib/...` 仓库相对路径。
  List<ArchitectureViolation> checkSources(Map<String, String> sources) {
    fileCount = sources.length;
    final violations = <ArchitectureViolation>[];
    final graph = <String, Map<String, _FeatureEdge>>{};

    final sortedPaths = sources.keys.toList()..sort();
    for (final sourcePath in sortedPaths) {
      // Windows 仓库可能以 CRLF 检出：`\r` 会卡住 `$` 锚点导致整行 directive
      // 失配（Dart RegExp 的 `$` 不认行尾 `\r`），先剥掉再逐行扫描。
      final sourceFeature = _feature(sourcePath);
      final lines = sources[sourcePath]!
          .split('\n')
          .map((l) => l.replaceAll('\r', ''))
          .toList();
      var inBlockComment = false;
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (inBlockComment) {
          if (line.contains('*/')) inBlockComment = false;
          continue;
        }
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) continue;
        if (trimmed.contains('/*')) {
          // import/export 行不会同时携带块注释，含块注释的行保守跳过。
          if (!line.contains('*/')) inBlockComment = true;
          continue;
        }
        final directive = _directivePattern.firstMatch(trimmed);
        if (directive == null) continue;
        var body = directive.group(2)!;
        // 语句未到分号就吞并后续行（conditional import 的 `if (...)` 续行），
        // 保证每个分支的 URI literal 都被 `_uriPattern` 检查到。
        var j = i;
        while (!body.contains(';') && j + 1 < lines.length) {
          j++;
          body += '\n${lines[j].trimLeft()}';
        }
        // show/hide 子句不携带引号字符串，不会产生伪 URI。
        for (final uriMatch in _uriPattern.allMatches(body)) {
          final uri = uriMatch.group(1) ?? uriMatch.group(2)!;
          final resolved = _resolveImport(sourcePath, uri);
          final targetFeature = resolved == null ? null : _feature(resolved);
          if (sourceFeature != null &&
              targetFeature != null &&
              sourceFeature != targetFeature) {
            (graph[sourceFeature] ??= {}).putIfAbsent(
              targetFeature,
              () => (
                source: sourcePath,
                line: i + 1,
                uri: uri,
                target: resolved!,
              ),
            );
          }
          final violation = _checkEdge(
            sourcePath: sourcePath,
            line: i + 1,
            importUri: uri,
            resolvedTarget: resolved,
            sourceFeature: sourceFeature,
            targetFeature: targetFeature,
          );
          if (violation != null) violations.add(violation);
        }
      }
    }

    final visited = <String>{};
    final path = <String>[];
    void visit(String feature) {
      if (!visited.add(feature)) return;
      path.add(feature);
      for (final entry
          in graph[feature]?.entries ??
              const <MapEntry<String, _FeatureEdge>>[]) {
        final cycleStart = path.indexOf(entry.key);
        if (cycleStart >= 0) {
          final edge = entry.value;
          final cycle = [...path.skip(cycleStart), entry.key].join(' -> ');
          violations.add(
            _violation(
              'FEATURE_CYCLE',
              edge.source,
              edge.line,
              edge.uri,
              edge.target,
              '功能循环依赖：$cycle',
            ),
          );
        } else {
          visit(entry.key);
        }
      }
      path.removeLast();
    }

    for (final feature in graph.keys) {
      visit(feature);
    }

    violations.sort(_compareViolations);
    return violations;
  }

  /// 扫描真实 lib 目录（conformance 测试与 CLI 用）。
  List<ArchitectureViolation> checkDirectory(Directory libDirectory) {
    final sources = <String, String>{};
    final libRoot = libDirectory.absolute.path;
    for (final entity in libDirectory.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final relative = entity.absolute.path
            .substring(libRoot.length + 1)
            .replaceAll(Platform.pathSeparator, '/');
        sources['lib/$relative'] = entity.readAsStringSync();
      }
    }
    return checkSources(sources);
  }

  ArchitectureViolation? _checkEdge({
    required String sourcePath,
    required int line,
    required String importUri,
    required String? resolvedTarget,
    required String? sourceFeature,
    required String? targetFeature,
  }) {
    final sourceLayer = _featureLayer(sourcePath);
    final targetLayer = resolvedTarget == null
        ? null
        : _featureLayer(resolvedTarget);

    ArchitectureViolation violation(String id, String message) =>
        _violation(id, sourcePath, line, importUri, resolvedTarget, message);

    final llmImplementation =
        resolvedTarget?.startsWith('lib/core/llm/protocols/') ?? false;
    final llmContract =
        sourcePath.startsWith('lib/core/llm/') &&
        !sourcePath.startsWith('lib/core/llm/protocols/');
    if ((sourcePath.startsWith('lib/features/') && llmImplementation) ||
        (llmContract &&
            (llmImplementation ||
                (resolvedTarget?.startsWith('lib/core/http/') ?? false) ||
                (resolvedTarget?.startsWith('lib/app/') ?? false) ||
                _frameworkPackages.contains(_packageName(importUri))))) {
      return violation(
        'LLM_IMPLEMENTATION_BOUNDARY',
        'LLM 契约保持中立，协议实现由 core/http/llm_client_provider.dart 装配',
      );
    }

    if (sourceLayer == 'presentation' &&
        targetLayer == 'presentation' &&
        sourceFeature != targetFeature) {
      return violation('CROSS_FEATURE_PRESENTATION', '跨 feature 的共享界面应提取为共享组件');
    }
    if (sourceLayer == 'presentation' && targetLayer == 'data') {
      return violation('PRESENTATION_TO_DATA', 'presentation 不得导入 data');
    }
    if (sourceLayer == 'presentation' &&
        resolvedTarget != null &&
        resolvedTarget.startsWith('lib/core/persistence/')) {
      return violation(
        'PRESENTATION_TO_CORE_PERSISTENCE',
        'presentation 不得导入 core/persistence',
      );
    }
    if (sourcePath.startsWith('lib/core/') &&
        resolvedTarget != null &&
        resolvedTarget.startsWith('lib/features/')) {
      return violation('CORE_TO_FEATURE', 'core 不得导入 feature');
    }
    if (sourcePath.contains('/domain/')) {
      final pkg = _packageName(importUri);
      if (pkg != null && _frameworkPackages.contains(pkg)) {
        return violation(
          'DOMAIN_FRAMEWORK_DEPENDENCY',
          'domain 不得依赖框架包 package:$pkg',
        );
      }
    }
    if (sourceFeature != null &&
        targetFeature != null &&
        sourceFeature != targetFeature &&
        targetLayer == 'data') {
      return violation('CROSS_FEATURE_DATA', '跨 feature 只能使用公开的业务边界');
    }
    if ((sourceLayer == 'domain' &&
            const {
              'application',
              'data',
              'presentation',
            }.contains(targetLayer)) ||
        ((sourceLayer == 'application' || sourceLayer == 'data') &&
            targetLayer == 'presentation')) {
      return violation(
        'REVERSE_LAYER_DEPENDENCY',
        '$sourceLayer 不得依赖 $targetLayer',
      );
    }
    if (sourceFeature != null &&
        resolvedTarget != null &&
        (resolvedTarget.startsWith('lib/app/composition/') ||
            resolvedTarget.startsWith('lib/app/platform/'))) {
      return violation('FEATURE_TO_APP', 'feature 不得反向依赖应用装配或平台实现');
    }
    return null;
  }

  /// 解析 import URI：本包 package → `lib/...`；外部 package/dart: 保留 null；
  /// 相对 URI 按 source 目录解析 `.`/`..`。
  String? _resolveImport(String sourcePath, String uri) {
    if (uri.startsWith('package:oh_my_llm/')) {
      return _normalizePath(
        'lib/${uri.substring('package:oh_my_llm/'.length)}',
      );
    }
    if (uri.startsWith('package:') || uri.startsWith('dart:')) {
      return null;
    }
    final sourceDir = sourcePath.substring(0, sourcePath.lastIndexOf('/'));
    return _normalizePath('$sourceDir/$uri');
  }

  String _normalizePath(String path) {
    final out = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (out.isNotEmpty) out.removeLast();
        continue;
      }
      out.add(part);
    }
    return out.join('/');
  }

  String? _feature(String path) =>
      path.startsWith('lib/features/') ? path.split('/')[2] : null;

  String? _featureLayer(String path) {
    final segments = path.split('/');
    final featureIndex = segments.indexOf('features');
    if (featureIndex < 0 || featureIndex + 2 >= segments.length) return null;
    return segments[featureIndex + 2];
  }

  String? _packageName(String uri) {
    if (!uri.startsWith('package:')) return null;
    return uri.substring('package:'.length).split('/').first;
  }

  ArchitectureViolation _violation(
    String ruleId,
    String sourcePath,
    int line,
    String importUri,
    String? resolvedTarget,
    String message,
  ) => ArchitectureViolation(
    ruleId: ruleId,
    sourcePath: sourcePath,
    line: line,
    importUri: importUri,
    resolvedTarget: resolvedTarget,
    message: message,
  );

  /// 结果按 sourcePath → line → ruleId → resolvedTarget 排序，
  /// 保证 Windows/Linux 输出一致。
  int _compareViolations(ArchitectureViolation a, ArchitectureViolation b) {
    final bySource = a.sourcePath.compareTo(b.sourcePath);
    if (bySource != 0) return bySource;
    if (a.line != b.line) return a.line - b.line;
    final byRule = a.ruleId.compareTo(b.ruleId);
    if (byRule != 0) return byRule;
    return (a.resolvedTarget ?? '').compareTo(b.resolvedTarget ?? '');
  }
}
