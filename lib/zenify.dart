// lib/zenify.dart

/// Zenify - Modern Flutter state management
///
/// Clean, simple, powerful.
library;

// ===== CORE DI SYSTEM =====
export 'di/zen_di.dart' show Zen;
// ZenLifecycleManager is internal — not part of the public API.
export 'di/zen_lifecycle.dart' hide ZenLifecycleManager;

// ===== CONTROLLERS & SERVICES =====
export 'controllers/zen_controller.dart';
export 'controllers/zen_service.dart';

// ===== SCOPES, CONTAINERS & MODULES =====
export 'core/zen_container.dart' hide ZenContainerInternal;
export 'core/zen_container_observer.dart';
export 'core/zen_override.dart' hide ZenOverrideInternal;
export 'core/zen_scope.dart' hide ZenScopeInternal;
export 'core/zen_module.dart';

// ===== REACTIVE SYSTEM =====
export 'reactive/reactive.dart';

// ===== WIDGETS =====
export 'widgets/builders/zen_updater.dart';
export 'widgets/builders/zen_query_builder.dart';
export 'widgets/builders/zen_query_consumer.dart';
export 'widgets/builders/zen_query_when.dart';
export 'widgets/builders/zen_infinite_query_when.dart';
export 'widgets/builders/zen_mutation_when.dart';
export 'widgets/components/zen_route.dart';
export 'widgets/components/zen_loading_indicator.dart';
export 'widgets/components/zen_listener.dart';
export 'widgets/components/zen_selector.dart';
export 'widgets/scope/zen_provider.dart' hide ZenScopeProvider;
export 'widgets/scope/zen_root_scope.dart' hide ZenContainerProvider;
export 'widgets/scope/zen_consumer.dart';
export 'widgets/components/zen_view.dart';
export 'widgets/builders/zen_effect_builder.dart';
export 'widgets/components/rx_widgets.dart';

// ===== WORKERS & EFFECTS =====
export 'workers/zen_workers.dart';
export 'effects/zen_effects.dart';

// ===== QUERY SYSTEM =====
export 'query/query.dart';

// ===== STORAGE ADAPTERS =====
// InMemoryStorage is the only built-in adapter (zero-dep).
// For SharedPreferences, Hive, sqflite etc — implement ZenStorage yourself.
// See: example/lib/demos/06_offline_and_sync/storage.dart for a reference implementation.
export 'storage/zen_in_memory_storage.dart';

// ===== CONFIGURATION =====
export 'core/zen_config.dart';
export 'core/zen_environment.dart';
export 'core/zen_log_level.dart';
export 'core/zen_logger.dart';
export 'core/zen_exception.dart';
export 'core/zen_metrics.dart';

// ===== UTILITIES =====
export 'utils/zen_scope_inspector.dart';

// ===== TESTING =====
export 'testing/testing.dart';

// ===== MIXINS =====
export 'mixins/zen_ticker_provider.dart';

// ===== EXTENSIONS =====
export 'query/extensions/zen_scope_query_extension.dart';
export 'query/extensions/zen_controller_query_extension.dart';

// ===== DEBUG UTILITIES =====
// Separate namespace - not part of main API
export 'debug/zen_debug.dart' show ZenDebug;

// ===== DEVTOOLS =====
// Service extensions for DevTools integration
// Use zenify_devtools_extension package for visual DevTools UI
export 'devtools/devtools.dart';
