import 'workout.dart';

class AppSettings {
  const AppSettings({
    this.serverUrl = 'https://runsom.terminalka.org',
    this.apiToken = '',
    this.isAuthorized = false,
    this.vibrationEnabled = true,
  });

  final String serverUrl;
  final String apiToken;
  final bool isAuthorized;
  final bool vibrationEnabled;

  bool get isConfigured =>
      isAuthorized && serverUrl.trim().isNotEmpty && apiToken.trim().isNotEmpty;

  AppSettings copyWith({
    String? serverUrl,
    String? apiToken,
    bool? isAuthorized,
    bool? vibrationEnabled,
  }) => AppSettings(
    serverUrl: serverUrl ?? this.serverUrl,
    apiToken: apiToken ?? this.apiToken,
    isAuthorized: isAuthorized ?? this.isAuthorized,
    vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
  );

  Map<String, Object?> toJson() => {
    'server_url': serverUrl,
    'api_token': apiToken,
    'is_authorized': isAuthorized,
    'vibration_enabled': vibrationEnabled,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) => AppSettings(
    serverUrl:
        (json['server_url'] ?? json['serverUrl']) as String? ??
        'https://runsom.terminalka.org',
    apiToken: (json['api_token'] ?? json['apiToken']) as String? ?? '',
    // Missing on builds that accepted credentials without checking them.
    // Those credentials must pass /auth/check once after the update.
    isAuthorized:
        (json['is_authorized'] ?? json['isAuthorized']) as bool? ?? false,
    vibrationEnabled:
        (json['vibration_enabled'] ?? json['vibrationEnabled']) as bool? ??
        true,
  );
}

class AppData {
  const AppData({required this.activities, required this.settings});

  factory AppData.initial() =>
      const AppData(activities: [], settings: AppSettings());

  final List<Workout> activities;
  final AppSettings settings;

  AppData copyWith({List<Workout>? activities, AppSettings? settings}) =>
      AppData(
        activities: activities ?? this.activities,
        settings: settings ?? this.settings,
      );

  Map<String, Object?> toJson() => {
    'schema_version': 2,
    'settings': settings.toJson(),
    'activities': activities.map((item) => item.toJson()).toList(),
  };

  factory AppData.fromJson(Map<String, Object?> json) {
    final rawVersion = json['schema_version'] ?? json['schemaVersion'];
    final schemaVersion = (rawVersion as num?)?.toInt() ?? 1;
    if (schemaVersion < 2) {
      // Version 1 contained the removed server simulator. Its activities must
      // never be delivered to the production backend.
      return AppData.initial();
    }
    return AppData(
      activities: ((json['activities'] as List?) ?? const [])
          .map(
            (item) => Workout.fromJson(Map<String, Object?>.from(item as Map)),
          )
          .toList(growable: false),
      settings: AppSettings.fromJson(
        Map<String, Object?>.from((json['settings'] as Map?) ?? const {}),
      ),
    );
  }
}
