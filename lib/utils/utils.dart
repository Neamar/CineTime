import 'dart:async';
import 'dart:io';
import 'package:cinetime/main.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:sleek_http_client/sleek_http_client.dart';

import '_utils.dart';
import 'exceptions/displayable_exception.dart';
import 'exceptions/operation_canceled_exception.dart';
import 'exceptions/permission_exception.dart';
import 'exceptions/unreported_exception.dart';
import 'package:geolocator/geolocator.dart' as geo;

export 'package:sleek_http_client/src/types.dart';

typedef AsyncTask<R> = Future<R> Function();
typedef ParameterizedAsyncTask<T, R> = Future<R> Function(T? param);
typedef AsyncValueChanged<T> = Future<void> Function(T value);
typedef SubtreeBuilder = Widget Function(BuildContext context, Widget child);

/// Navigate to a new page.
/// Push a new page built with [builder] on the navigation stack.
///
/// if [returnAfterPageTransition] is true, the Future will return as soon as the page transition (animation) is over.
/// This is useful when you need an animation to keep running while the push transition is running, but to stop after the transition is over
/// (so that the animation is stopped during pop transition).
/// If null, will be set to true if [T] is not set.
///
/// if [animate] is false, the transition animation will be skipped.
Future<T?> navigateTo<T>(BuildContext context, WidgetBuilder builder, {     // TODO remove context from builder
    bool removePreviousRoutesButFirst = false,
    int? removePreviousRoutesAmount,
    bool clearHistory = false,
    bool? returnAfterPageTransition,
    bool animate = true,
  }) async {
  // Check arguments
  if ([removePreviousRoutesButFirst, removePreviousRoutesAmount, clearHistory]
          .where((a) => (a is bool ? a == true : a != null))
          .length > 1) {
    throw ArgumentError('only one of removePreviousRoutesUntilNamed, removePreviousRoutesButFirst, removePreviousRoutesAmount and clearHistory parameters can be set');
  }

  // Build route
  final route = MaterialPageRoute<T>(
    builder: builder,
  );

  // Navigate
  Future<T?> navigationFuture;
  if (removePreviousRoutesButFirst != true &&
      removePreviousRoutesAmount == null &&
      clearHistory != true) {
    navigationFuture = Navigator.of(context).push(route);
  } else {
    int removedCount = 0;
    navigationFuture = Navigator.of(context).pushAndRemoveUntil(
      route,
      (r) =>
          (removePreviousRoutesButFirst != true || r.isFirst) &&
          (removePreviousRoutesAmount == null || removedCount++ >= removePreviousRoutesAmount) &&
          clearHistory != true,
    );
  }

  // Await
  returnAfterPageTransition ??= isTypeUndefined<T>();
  if (returnAfterPageTransition) {
    return await navigationFuture.timeout(route.transitionDuration * 2, onTimeout: () => null);
  } else {
    return await navigationFuture;
  }
}

void popToRoot(BuildContext context) => Navigator.of(context).popUntil((route) => route.isFirst);


/// Open a confirmation pop-up.
/// Return true if the user confirmed, false otherwise.
/// If [onConfirmation] is provided, it will be called if the user confirms.
Future<bool> askConfirmation({
  required BuildContext context,
  required String title,
  required String caption,
  String? confirmText,
  String? cancelText,
  VoidCallback? onConfirmation,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(caption),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelText ?? 'Annuler'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmText ?? 'Continuer'),
        ),
      ],
    ),
  );

  if (confirmed == true) onConfirmation?.call();
  return confirmed ?? false;
}

/// Display an error to the user
Future<void> showError(BuildContext context, Object error) async {
  final message = () {
    // Cancellation
    if (error is OperationCanceledException) {
      if (!error.silent) {
        return 'Opération annulée';
      }
    }

    // Permission
    else if (error is PermissionDeniedException) {
      return 'Permission requise';
    }

    // Device offline
    else if (error is NoInternetException) {
      return 'Vérifiez votre connexion internet';
    }

    // Server unreachable or too slow
    else if (error is NetworkException) {
      return 'Service momentanément indisponible';
    }

    // Displayable exception
    else if (error is DisplayableException) {
      return error.message;
    }

    // Other
    else {
      return 'Une erreur est survenue';
    }
  } ();

  if (message != null) {
    showMessage(context, message, isError: true);
  }
}

/// Report error to Sentry
Future<void> reportError(Object exception, StackTrace stack, {dynamic reason}) async {
  final logMessage = '$exception\n$stack';
  if (shouldReportException(exception)) {
    if (App.enableBugReport) {
      // Report to Sentry
      Sentry.captureException(exception, stackTrace: stack, hint: reason);
    } else {
      // Just log
      debugPrint('Reported error thrown: $logMessage');
    }
  } else {
    // Just log
    debugPrint('Unreported error thrown: $logMessage');
  }
}

/// Indicate whether this exception should be reported
bool shouldReportException(Object? exception) =>
    exception != null &&
    exception is! UnreportedException &&
    exception is! SocketException &&
    exception is! TimeoutException &&
    exception is! http.ClientException &&
    exception is! NetworkException;

/// Get current user location, with low precision.
Future<geo.Position> getCurrentLocation() async {
  // Get geo-position
  try {
    // Request permissions
    // Do nothing if already granted
    await geo.Geolocator.requestPermission();

    // Get localisation
    return await geo.Geolocator.getCurrentPosition(
      locationSettings: const geo.LocationSettings(
        accuracy: geo.LocationAccuracy.low,
        timeLimit: Duration(seconds: 10),
      ),
    );
  } catch(e) {
    if (e is geo.PermissionDeniedException || e is geo.LocationServiceDisabledException)
      throw const PermissionDeniedException();
    rethrow;
  }
}

bool isIterableNullOrEmpty<T>(Iterable<T>? iterable) => iterable == null || iterable.isEmpty;
bool isMapNullOrEmpty<K, V>(Map<K, V>? map) => map == null || map.isEmpty;

/// Return true if string is null or empty
bool isStringNullOrEmpty(String? s) => s == null || s.isEmpty;

/// Returns true if T1 and T2 are identical types.
/// This will be false if one type is a derived type of the other.
bool typesEqual<T1, T2>() => T1 == T2;

/// Returns true if T is not set, Null, void or dynamic.
bool isTypeUndefined<T>() => typesEqual<T, Object?>() || typesEqual<T, Null>() || typesEqual<T, void>() || typesEqual<T, dynamic>();

/// Returns true if T is nullable.
/// Like [isTypeUndefined] but will also return true for nullable types like `<bool?>` or `<Object?>`.
bool isTypeNullable<T>() => null is T;

DateTime? dateFromString(String? dateString) => DateTime.tryParse(dateString ?? '');
String? dateToString(DateTime? date) => date?.toIso8601String();

/// Convert a basic HTML text to plain text, with one line per paragraph.
String convertBasicHtmlTags(String htmlText) {
  // Like in HTML, raw line breaks are just whitespaces (sources often add "\r\n" after tags)
  htmlText = htmlText.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');    // Not "\s", to keep non-breaking spaces

  // Line breaks and ends of paragraphs (e.g. "<br>", "<br />", "</p>", "</div>") become line breaks
  htmlText = htmlText.replaceAll(RegExp(r'<br\s*/?>|</(p|div)>', caseSensitive: false), '\n');

  // Remove other tags
  htmlText = htmlText.replaceAll(RegExp(r'<[^>]*>'), '');

  // Replace HTML entities with their corresponding characters
  const entities = {
    '&quot;': '"',
    '&apos;': "'",
    '&lt;': '<',
    '&gt;': '>',
    '&nbsp;': ' ',
  };
  for (final MapEntry(:key, :value) in entities.entries) {
    htmlText = htmlText.replaceAll(key, value);
  }
  htmlText = htmlText.replaceAllMapped(RegExp(r'&#(\d+);'), (match) => String.fromCharCode(int.parse(match[1]!)));    // e.g. "&#039;"
  // Not in the map above: must be decoded after all other entities, otherwise "&amp;lt;" (escaped "&lt;" text) would become "&lt;" then "<"
  htmlText = htmlText.replaceAll('&amp;', '&');

  // Remove empty lines (e.g. "<br><br>", empty paragraphs), spaces around line breaks and double spaces (e.g. "&nbsp; ")
  return htmlText
      .replaceAll(RegExp(r' *\n\s*'), '\n')
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
}
