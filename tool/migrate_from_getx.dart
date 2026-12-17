#!/usr/bin/env dart
// tool/migrate_from_getx.dart
// GetX to Zenify migration script
// ignore_for_file: avoid_print

import 'dart:io';

void main(List<String> args) {
  if (args.isEmpty) {
    print(
      'Usage: dart tool/migrate_from_getx.dart <project_path> [--dry-run | --audit-v3]',
    );
    print('');
    print('Options:');
    print(
        '  --dry-run    Preview GetX → Zenify v3 changes without modifying files');
    print(
      '  --audit-v3   Read-only Zenify v2 → v3 audit (catches zero-warning ?.find<T>(),',
    );
    print(
      '               non-global .find<T>() sites, and removed v2.6-deprecated APIs)',
    );
    print('');
    print('Examples:');
    print('  dart tool/migrate_from_getx.dart /path/to/my_app --dry-run');
    print('  dart tool/migrate_from_getx.dart /path/to/my_app --audit-v3');
    exit(1);
  }

  final projectPath = args[0];
  final auditV3 = args.contains('--audit-v3');
  final dryRun = args.contains('--dry-run');

  if (auditV3) {
    print('Zenify v2 → v3 Upgrade Audit');
    print('═' * 50);
    print('Project: $projectPath');
    print('');
    final auditor = ZenV3Auditor(projectPath);
    exit(auditor.audit());
  }

  print('GetX → Zenify v3 Migration Tool');
  print('═' * 50);
  print('Project: $projectPath');
  print(
      'Mode: ${dryRun ? 'DRY RUN (preview only)' : 'LIVE (will modify files)'}');
  print('');

  final migrator = GetXMigrator(projectPath, dryRun: dryRun);
  migrator.migrate();
}

class GetXMigrator {
  final String projectPath;
  final bool dryRun;

  int filesScanned = 0;
  int filesModified = 0;
  int replacementsMade = 0;
  final List<String> manualReviewNeeded = [];
  final Map<String, int> replacementCounts = {};

  GetXMigrator(this.projectPath, {this.dryRun = false});

  void migrate() {
    final libDir = Directory('$projectPath/lib');

    if (!libDir.existsSync()) {
      print('Error: lib directory not found at $projectPath/lib');
      exit(1);
    }

    print('Scanning Dart files...\n');

    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    for (final file in dartFiles) {
      processFile(file);
    }

    printSummary();
  }

  void processFile(File file) {
    filesScanned++;

    final originalContent = file.readAsStringSync();
    var content = originalContent;

    // Apply all mechanical migrations in order
    final migrations = [
      // ── Imports ──────────────────────────────────────────────────────────
      Migration(
        'Import statement',
        RegExp(r"import 'package:get/get\.dart';"),
        "import 'package:zenify/zenify.dart';",
      ),

      // ── Controllers & Services ───────────────────────────────────────────
      Migration(
        'GetxController → ZenController',
        RegExp(r'\bGetxController\b'),
        'ZenController',
      ),
      Migration(
        'GetxService → ZenService',
        RegExp(r'\bGetxService\b'),
        'ZenService',
      ),

      // ── Reactive values ──────────────────────────────────────────────────
      // Must run BEFORE any other .obs replacement to avoid double-converting.
      // Matches .obs NOT already followed by ( — safe for .obscure, .observe etc.
      Migration(
        '.obs → .obs()',
        RegExp(r'\.obs\b(?!\()'),
        '.obs()',
      ),

      // ── Dependency injection ─────────────────────────────────────────────
      Migration(
        'Get.put → Zen.put',
        RegExp(r'\bGet\.put\b'),
        'Zen.put',
      ),
      Migration(
        'Get.lazyPut → Zen.putLazy',
        RegExp(r'\bGet\.lazyPut\b'),
        'Zen.putLazy',
      ),
      Migration(
        'Get.find → Zen.find',
        RegExp(r'\bGet\.find\b'),
        'Zen.find',
      ),
      Migration(
        'Get.delete → Zen.delete',
        RegExp(r'\bGet\.delete\b'),
        'Zen.delete',
      ),
      Migration(
        'Get.isRegistered → Zen.exists',
        RegExp(r'\bGet\.isRegistered\b'),
        'Zen.exists',
      ),

      // ── Widgets ──────────────────────────────────────────────────────────
      Migration(
        'Obx → ZenObserver',
        RegExp(r'\bObx\b'),
        'ZenObserver',
      ),
      Migration(
        'GetBuilder → ZenUpdater',
        RegExp(r'\bGetBuilder\b'),
        'ZenUpdater',
      ),
      Migration(
        'GetView → ZenView',
        RegExp(r'\bGetView\b'),
        'ZenView',
      ),
      // GetX<T> reactive widget — maps to ZenUpdater<T>
      // Note: only matches the widget usage, not the package name
      Migration(
        'GetX widget → ZenUpdater',
        RegExp(r'\bGetX<'),
        'ZenUpdater<',
      ),

      // ── Parameter renames ────────────────────────────────────────────────
      // permanent: → isPermanent: (parameter name changed in Zenify)
      Migration(
        'permanent: → isPermanent:',
        RegExp(r'\bpermanent:'),
        'isPermanent:',
      ),
    ];

    for (final migration in migrations) {
      final matches = migration.pattern.allMatches(content);
      if (matches.isNotEmpty) {
        content = content.replaceAll(migration.pattern, migration.replacement);
        replacementsMade += matches.length;
        replacementCounts[migration.name] =
            (replacementCounts[migration.name] ?? 0) + matches.length;
      }
    }

    // ── Flag patterns requiring manual rewrite ────────────────────────────
    // Uses RegExp for all patterns — avoids false positives from substring
    // matches (e.g. '.tr' matching '.trim', 'ever(' matching 'whatever(').
    final manualPatterns = [
      _Manual(RegExp(r'\bGet\.to\('), 'Get.to(',
          'Navigation: use Navigator.push() or GoRouter'),
      _Manual(RegExp(r'\bGet\.back\('), 'Get.back(',
          'Navigation: use Navigator.pop()'),
      _Manual(RegExp(r'\bGet\.off\('), 'Get.off(',
          'Navigation: use Navigator.pushReplacement()'),
      _Manual(RegExp(r'\bGet\.offAll\('), 'Get.offAll(',
          'Navigation: use Navigator.pushAndRemoveUntil()'),
      _Manual(RegExp(r'\bGetMaterialApp\b'), 'GetMaterialApp',
          'Replace with MaterialApp wrapped in ZenRootScope(modules: [...], child: MyApp())'),
      _Manual(RegExp(r'\bextends Bindings\b'), 'extends Bindings',
          'Convert to ZenModule with register(ZenScope scope) and pass to ZenRootScope or ZenRoute'),
      _Manual(RegExp(r'\bGet\.putAsync\b'), 'Get.putAsync',
          'Use scope.put() with await in ZenModule.onInit(scope) or ZenRootScope(loading: ...)'),
      _Manual(RegExp(r'\bGet\.defaultDialog\b'), 'Get.defaultDialog',
          'Use showDialog() from Flutter'),
      _Manual(RegExp(r'\bGet\.snackbar\b'), 'Get.snackbar',
          'Use ScaffoldMessenger.of(context).showSnackBar()'),
      _Manual(RegExp(r'\bGet\.bottomSheet\b'), 'Get.bottomSheet',
          'Use showModalBottomSheet() from Flutter'),
      _Manual(RegExp(r'\bGet\.context\b'), 'Get.context',
          'No global context in Zenify — pass BuildContext explicitly'),
      _Manual(RegExp(r'\bGetStorage\b'), 'GetStorage',
          'Implement ZenStorage interface — see doc/migration_guide.md'),
      // Word-boundary match: .tr property access only — avoids .trim, .transform, .track etc.
      _Manual(RegExp(r'\.tr\b'), '.tr',
          'GetX i18n not available in Zenify — use flutter_localizations'),
      // Top-level GetX worker functions — word boundary avoids matching e.g. 'forever(' or 'interval_ms'
      _Manual(RegExp(r'\bever\('), 'ever(',
          'Worker: use ZenWorkers.ever() inside onInit()'),
      _Manual(RegExp(r'\bonce\('), 'once(',
          'Worker: use ZenWorkers.once() inside onInit()'),
      _Manual(RegExp(r'\bdebounce\('), 'debounce(',
          'Worker: use ZenWorkers.debounce() inside onInit()'),
      _Manual(RegExp(r'\binterval\('), 'interval(',
          'Worker: use ZenWorkers.interval() inside onInit()'),
      // V3: ZenView build() signature must be updated manually — script cannot
      // safely transform method signatures without an AST parser.
      _Manual(
        RegExp(r'\bextends ZenView\b'),
        'extends ZenView',
        'V3 REQUIRED: update build() signature to build(BuildContext context, T controller) — run: dart analyze to find all instances',
      ),
    ];

    final flaggedReasons = <String>[];
    for (final manual in manualPatterns) {
      if (manual.pattern.hasMatch(content)) {
        if (!manualReviewNeeded.contains(file.path)) {
          manualReviewNeeded.add(file.path);
        }
        flaggedReasons.add('  → ${manual.label}: ${manual.message}');
      }
    }

    if (content != originalContent) {
      filesModified++;
      if (!dryRun) {
        file.writeAsStringSync(content);
      }
      final relativePath = file.path.replaceFirst(projectPath, '.');
      print('  ${dryRun ? '[preview]' : '[updated]'} $relativePath');
    }

    if (flaggedReasons.isNotEmpty) {
      final relativePath = file.path.replaceFirst(projectPath, '.');
      print('  [manual]  $relativePath');
      for (final reason in flaggedReasons) {
        print('            $reason');
      }
    }
  }

  void printSummary() {
    print('\n${'═' * 50}');
    print('Migration Summary');
    print('═' * 50);
    print('Files scanned:    $filesScanned');
    print('Files modified:   $filesModified');
    print('Total replacements: $replacementsMade');
    print('Manual review:    ${manualReviewNeeded.length} files');

    if (replacementCounts.isNotEmpty) {
      print('\nReplacements made:');
      replacementCounts.forEach((name, count) {
        print('  $count × $name');
      });
    }

    if (manualReviewNeeded.isNotEmpty) {
      print('\nFiles needing manual changes:');
      for (final file in manualReviewNeeded) {
        print('  • ${file.replaceFirst(projectPath, '.')}');
      }
      print('\nSee doc/migration_guide.md for guidance on each pattern.');
    }

    print('');
    if (dryRun) {
      print('DRY RUN — no files were modified.');
      print('Remove --dry-run to apply changes.');
    } else {
      print('Next steps:');
      print('  1. Update pubspec.yaml: remove "get:", add "zenify: ^3.0.0"');
      print('  2. Run: flutter pub get');
      print(
          '  3. Wrap your app root in ZenRootScope(modules: [...], child: const MyApp()) for isolated DI & testing');
      print(
          '  4. Move route controllers into ZenProvider.scoped<T>() / ZenProvider.create<T>() or ZenRoute');
      print(
          '  5. Run: dart analyze   (find remaining issues, including ZenView.build() signature errors)');
      print(
          '  6. Fix every ZenView subclass: build(BuildContext context) → build(BuildContext context, T controller)');
      print('  7. Fix files marked [manual] above');
      print('  8. Run: flutter test');
      print('');
      print('Migration complete. See doc/migration_guide.md for manual steps.');
    }
  }
}

class ZenV3Auditor {
  final String projectPath;

  int filesScanned = 0;
  final List<String> highRiskFindings = [];
  final List<String> reviewFindings = [];

  static final RegExp _nullAwareFind = RegExp(r'\?\.find<');
  static final RegExp _nonGlobalFind = RegExp(r'(?<!\?)\.find<');
  static final RegExp _zenGlobalFind = RegExp(r'\bZen\.find<');
  static final RegExp _nullCheckSuffix =
      RegExp(r'\.find<[^>]+>\([^)]*\)\s*(\?\.|\?\?|==\s*null|!=\s*null)');
  static final List<_Manual> _removedV26Patterns = [
    _Manual(
      RegExp(
        r'\bZenConfig\.strictMode\b|\bZenConfig\.configure\s*\([^)]*\bstrict\s*:',
      ),
      'ZenConfig.strictMode / ZenConfig.configure(strict: ...)',
      'Removed in v3.0.0 (was a no-op setting) — delete this setting',
    ),
    _Manual(
      RegExp(r'\bapplyEnvironment\s*\(\s*[' "'" r'"]'),
      'ZenConfig.applyEnvironment(String)',
      'Pass ZenEnvironment enum (e.g. ZenEnvironment.production)',
    ),
    _Manual(
      RegExp(r'\bZenSubscription\b'),
      'ZenSubscription',
      'Removed in v3.0.0 — use ZenWorker or controller.addDisposer()',
    ),
    _Manual(
      RegExp(
        r'\b(RxResult|RxSuccess|RxFailure|RxErrorConfig|RxErrorHandling|RxAsyncErrorHandling|RxErrorUtils|RxCircuitBreaker|RxLogger)\b',
      ),
      'Deprecated RxResult / RxLogger API',
      'Removed in v3.0.0 — use standard try/catch and ZenLogger',
    ),
    _Manual(
      RegExp(
        r'\.(tryAdd|tryRemove|tryInsert|trySetData|tryUpdate|tryRefresh|tryIncrement|tryDecrement)\s*\(',
      ),
      'Rx try* extension method',
      'Removed in v3.0.0 — use the primary method (or updateKey / setData) with try/catch',
    ),
  ];

  late final String _normalizedRoot =
      projectPath.replaceAll(RegExp(r'[\\/]+$'), '');

  ZenV3Auditor(this.projectPath);

  /// Scans `lib/` and `test/` and returns `0` if no high-risk findings exist,
  /// or `1` if any high-risk blind spots or removed v2.6 APIs are detected.
  int audit() {
    final sep = Platform.pathSeparator;
    final dirs = [
      Directory('$_normalizedRoot${sep}lib'),
      Directory('$_normalizedRoot${sep}test'),
    ].where((d) => d.existsSync()).toList();

    if (dirs.isEmpty) {
      print('Error: neither lib/ nor test/ found under $_normalizedRoot');
      return 1;
    }

    for (final dir in dirs) {
      final dartFiles = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      for (final file in dartFiles) {
        _scanFile(file);
      }
    }

    _printReport();
    return highRiskFindings.isEmpty ? 0 : 1;
  }

  void _scanFile(File file) {
    filesScanned++;
    final rel = file.path
        .replaceFirst(RegExp('^${RegExp.escape(_normalizedRoot)}[\\\\/]'), '')
        .replaceAll('\\', '/');
    final lines = file.readAsLinesSync();

    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trimLeft();
      if (trimmed.startsWith('//')) continue;

      final lineNo = i + 1;

      if (_nullAwareFind.hasMatch(raw)) {
        highRiskFindings.add(
          '$rel:$lineNo — ZERO-WARNING BLIND SPOT: `?.find<T>()` compiles silently in v3 '
          'and throws if T is missing. Replace with `context.findInScopeOrNull<T>()` '
          '(pass `listen: false` in callbacks/initState), `ZenProvider.findOrNull<T>(context)`, '
          'or `scope?.findOrNull<T>()`.',
        );
      } else if (_nullCheckSuffix.hasMatch(raw) &&
          !_zenGlobalFind.hasMatch(raw)) {
        highRiskFindings.add(
          '$rel:$lineNo — NULL-CHECK ON NON-NULLABLE `.find<T>()`: '
          'switches to throwing at runtime in v3 if missing. Replace with `findOrNull<T>()`.',
        );
      } else if (_nonGlobalFind.hasMatch(raw) &&
          !_zenGlobalFind.hasMatch(raw)) {
        reviewFindings.add(
          '$rel:$lineNo — Verify required vs optional: `${trimmed.length > 90 ? '${trimmed.substring(0, 90)}…' : trimmed}`',
        );
      }

      for (final removed in _removedV26Patterns) {
        if (removed.pattern.hasMatch(raw)) {
          highRiskFindings.add(
            '$rel:$lineNo — ${removed.label}: ${removed.message}',
          );
        }
      }
    }
  }

  void _printReport() {
    print('Files scanned:      $filesScanned');
    print('High-risk findings: ${highRiskFindings.length}');
    print('Manual audit sites: ${reviewFindings.length}');

    if (highRiskFindings.isNotEmpty) {
      print('\n❌ High-Risk v3 Findings (fix before upgrading):');
      for (final finding in highRiskFindings) {
        print('  • $finding');
      }
    }

    if (reviewFindings.isNotEmpty) {
      print(
        '\nℹ️  Non-global `.find<T>()` calls to confirm (use `findOrNull<T>()` if optional):',
      );
      for (final item in reviewFindings) {
        print('  • $item');
      }
    }

    print('\nSee doc/migration_v3_0_0.md for full upgrade guidance.');
  }
}

class Migration {
  final String name;
  final RegExp pattern;
  final String replacement;

  Migration(this.name, this.pattern, this.replacement);
}

class _Manual {
  final RegExp pattern;
  final String label;
  final String message;

  _Manual(this.pattern, this.label, this.message);
}
