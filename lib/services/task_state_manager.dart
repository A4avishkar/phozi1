import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The type of long-running task that can be handed off to WorkManager.
enum ActiveTaskType {
  deviceMapping,
  cloudMapping,
  manualBackup,
}

/// Singleton that tracks which heavy background tasks are currently running in
/// the foreground so that [AppLifecycleListener] can automatically hand them
/// off to WorkManager when the user switches away from the app.
class TaskStateManager {
  TaskStateManager._();
  static final TaskStateManager instance = TaskStateManager._();

  /// Reactive set of currently active tasks.
  final ValueNotifier<Set<ActiveTaskType>> activeTasks =
      ValueNotifier(<ActiveTaskType>{});

  // ── Device-mapping specific options ─────────────────────────────────────
  // Stored so the lifecycle observer can pass the right options to WorkManager.
  bool deviceMappingIncludePhotos = true;
  bool deviceMappingIncludeVideos = true;
  bool deviceMappingIncludeDocuments = true;
  bool deviceMappingMapHiddenFiles = false;

  // ── Cancel notifier for foreground device mapping ────────────────────────
  // When the lifecycle observer requests a handoff it sets this to true so the
  // foreground isolate stops gracefully.
  ValueNotifier<bool>? deviceMappingCancelNotifier;

  // ── Cloud-mapping cancel notifier ────────────────────────────────────────
  // Used when manual cloud mapping runs in the foreground so we can hand it
  // off to WorkManager if the app is backgrounded.
  ValueNotifier<bool>? cloudMappingCancelNotifier;

  // ── API ──────────────────────────────────────────────────────────────────

  /// Register that [task] has started running in the foreground.
  void startTask(ActiveTaskType task) {
    final updated = Set<ActiveTaskType>.from(activeTasks.value)..add(task);
    activeTasks.value = updated;
    debugPrint('[TaskStateManager] Started: $task | active: ${activeTasks.value}');
  }

  /// Clear [task] — call on completion, cancellation, or error.
  void endTask(ActiveTaskType task) {
    final updated = Set<ActiveTaskType>.from(activeTasks.value)..remove(task);
    activeTasks.value = updated;
    debugPrint('[TaskStateManager] Ended: $task | active: ${activeTasks.value}');
  }

  /// Returns true if [task] is currently running in the foreground.
  bool hasActiveTask(ActiveTaskType task) =>
      activeTasks.value.contains(task);

  /// Convenience: are ANY tasks active?
  bool get hasAnyActiveTask => activeTasks.value.isNotEmpty;

  /// Store the options the user chose for the current device-mapping run so
  /// the lifecycle observer can forward them to WorkManager.
  ///
  /// Also persists to SharedPreferences so that the native
  /// [DeviceMappingService.onTaskRemoved] can read the same options even after
  /// the Dart foreground isolate has been killed (e.g. app removed from recents).
  void setDeviceMappingOptions({
    required bool includePhotos,
    required bool includeVideos,
    required bool includeDocuments,
    required bool mapHiddenFiles,
    required ValueNotifier<bool> cancelNotifier,
  }) {
    deviceMappingIncludePhotos = includePhotos;
    deviceMappingIncludeVideos = includeVideos;
    deviceMappingIncludeDocuments = includeDocuments;
    deviceMappingMapHiddenFiles = mapHiddenFiles;
    deviceMappingCancelNotifier = cancelNotifier;

    // Persist to SharedPreferences so Kotlin's onTaskRemoved can read them.
    SharedPreferences.getInstance().then((prefs) {
      prefs.setBool('dm_option_include_photos',    includePhotos);
      prefs.setBool('dm_option_include_videos',    includeVideos);
      prefs.setBool('dm_option_include_documents', includeDocuments);
      prefs.setBool('dm_option_map_hidden',        mapHiddenFiles);
    }).catchError((_) {});
  }

  /// Clear device-mapping options after the task finishes.
  void clearDeviceMappingOptions() {
    deviceMappingCancelNotifier = null;
  }

  /// Clear cloud-mapping options after the task finishes.
  void clearCloudMappingOptions() {
    cloudMappingCancelNotifier = null;
  }
}
