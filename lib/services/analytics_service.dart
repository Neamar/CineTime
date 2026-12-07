import 'package:cinetime/main.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Usage analytics, sent as Sentry counter metrics.
class AnalyticsService {
  /// Count one occurrence of [eventName] (snake_case), with [properties] as attributes.
  /// Nothing is sent when Sentry is disabled (debug mode).
  static void countEvent(String eventName, [Map<String, dynamic>? properties]) {
    debugPrint('[AnalyticsService] countEvent: $eventName, properties: $properties');
    if (!App.enableBugReport) return;

    final attributes = <String, SentryAttribute>{};
    properties?.forEach((key, value) {
      if (value != null) attributes[key] = _toAttribute(value);
    });
    Sentry.metrics.count(eventName, 1, attributes: attributes);
  }

  static SentryAttribute _toAttribute(Object value) => switch (value) {
    String() => SentryAttribute.string(value),
    int() => SentryAttribute.int(value),
    double() => SentryAttribute.double(value),
    bool() => SentryAttribute.bool(value),
    _ => SentryAttribute.string(value.toString()),
  };
}
