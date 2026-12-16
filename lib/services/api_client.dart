import 'package:cinetime/models/_models.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:sleek_http_client/sleek_http_client.dart' show ConnectivityInterceptor, LoggingInterceptor, LogLayout;

import 'cache_policies.dart';

enum Country { france, belgium }

abstract class ApiClient {
  /// Decode an [ApiId] previously persisted via [ApiId.encodedId] (e.g. from local storage).
  ApiId decodeStoredId(String encoded);

  /// Whether the source supports searching theaters around a geo-position.
  bool get supportsGeoSearch;

  Future<List<Theater>> searchTheaters(String query);
  Future<List<Theater>> searchTheatersGeo(double latitude, double longitude);

  /// TEMP Get the logo path of [theaters] saved before logos existed, by theater id (null if a theater has no logo).
  /// Throws if a request fails.
  /// To remove with the migration (see [AppService.migrateTheaterLogos]).
  Future<Map<ApiId, String?>> getTheaterLogos(List<Theater> theaters);

  Future<MoviesShowTimes> getMoviesList(List<Theater> theaters, {FetchMode mode = FetchMode.normal});
  Future<MovieInfo> getMovieInfo(ApiId movieId);
  Future<VideoData?> getVideoData(ApiId videoId);
  String? getImageUrl(String? path, {bool isThumbnail = false});
  Future<DateTime?> getShowEndTime(DateTime startAt, Duration? movieDuration, Uri ticketingUri);
  String moviePageUrl(String movieId);
  String movieUsersRatingUrl(String movieId);
  String moviePressRatingUrl(String movieId);

  String showTimeAudioSubtitlesToDisplayString(ShowTimeSpec spec);

  /// Lines describing [certificate] (age rating, then warnings if any), worded as the source does (e.g. legal ban or recommendation).
  List<String> certificateToDisplayLines(Certificate certificate);

  /// Whether to log headers also or not.
  static const _logHeaders = false;

  /// Shared by all HTTP clients (stateless).
  /// One line per call in release, as each printed line becomes a Sentry breadcrumb.
  static final loggingInterceptor = LoggingInterceptor(logger: debugPrint, logHeaders: _logHeaders, layout: kReleaseMode ? LogLayout.compact : LogLayout.multiline);

  /// Tells a device offline from a server failure, once a request failed.
  /// Shared by all HTTP clients (stateless), and must be placed after [loggingInterceptor] so the log shows the precise error.
  static const connectivityInterceptor = ConnectivityInterceptor(isOnline: _isOnline);

  static Future<bool> _isOnline() async => !(await Connectivity().checkConnectivity()).contains(ConnectivityResult.none);

  /// Shows started for more than this duration are filtered out.
  static const _maxStartedShowtimeDuration = Duration(hours: 1);

  /// Remove from [showTimes] the shows that started for more than [_maxStartedShowtimeDuration].
  @protected
  void removeStartedShowTimes(List<ShowTime> showTimes) => showTimes.removeWhere((s) => s.dateTime.add(_maxStartedShowtimeDuration).isBefore(AppService.now));

  /// Cache policy of showtimes requests, for [mode].
  @protected
  CachePolicy showtimesCachePolicy(FetchMode mode) => switch (mode) {
    FetchMode.normal => CachePolicies.showtimes,
    FetchMode.pullToRefresh => CachePolicies.showtimesRefresh,
  };

  final _specDisplayCache = <ShowTimeSpec, String>{};

  /// Full display label of a spec (audio + subtitles + technology), cached since it's used in build methods.
  String showTimeSpecToDisplayString(ShowTimeSpec spec) => _specDisplayCache.putIfAbsent(spec, () {
    String label = showTimeAudioSubtitlesToDisplayString(spec);
    if (spec.technology != null) {
      label += ' ${spec.technology}';
    }
    return label;
  });
}

/// Why showtimes are fetched, which defines how fresh cached data must be.
enum FetchMode {
  /// Automatic fetch (e.g. page opened, theaters changed)
  normal,

  /// Refresh asked by the user, or triggered automatically (e.g. app resumed)
  pullToRefresh,
}


/// Everything needed to play a video.
class VideoData {
  const VideoData(this.uri, {this.headers = const {}});

  final Uri uri;

  /// HTTP headers required to read [uri]
  final Map<String, String> headers;
}
