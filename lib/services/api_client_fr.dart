// ignore_for_file: prefer_interpolation_to_compose_strings

import 'dart:convert';
import 'dart:io';

import 'package:cinetime/models/_models.dart';
import 'package:cinetime/services/analytics_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/utils/exceptions/data_error.dart';
import 'package:cinetime/utils/exceptions/http_response_exception.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:sleek_http_client/sleek_http_client.dart' hide HttpResponseException, JsonObject, JsonList;

import 'api_client.dart';
import 'app_service.dart';
import 'cache_interceptor.dart';
import 'cache_policies.dart';

class FranceApiClient extends ApiClient {
  //#region Vars
  /// GraphQL API host and path
  static const _graphAuthority = 'graph.all' + 'ocine.fr';
  static const _graphPath = '/v1/mobile/';

  /// Build the technology to display from the raw `experience` and `projection` values of a showtime.
  /// Experiences come first (e.g. "4DX 3D"). Duplicated labels are kept once (Set keeps insertion order).
  static String? _parseTechnology(JsonList? experiences, JsonList? projections) {
    final labels = <String>{};
    for (final experience in (experiences ?? const []).whereType<String>()) {   // API may send null entries
      final label = _showtimeExperienceMap[experience];
      if (label != null) {
        labels.add(label);
      } else if (!_showtimeExperienceMap.containsKey(experience)) {
        reportError(UnimplementedError('Unknown experience "$experience"'), StackTrace.current);
      }
    }
    for (final projection in (projections ?? const []).whereType<String>()) {
      if (_showtimeProjectionMap.containsKey(projection)) {
        final label = _showtimeProjectionMap[projection];
        if (label != null) labels.add(label);
      } else {
        labels.add(projection);
        reportError(UnimplementedError('Unknown projection "$projection"'), StackTrace.current);
      }
    }
    return labels.isEmpty ? null : labels.join(' ');
  }

  /// Request timeout duration
  static const _timeOutDuration = Duration(seconds: 30);

  /// Max wait for the logos of a theater search (usually ~100 ms), after which results are displayed without them.
  static const _theaterLogosSearchTimeout = Duration(seconds: 3);

  FranceApiClient() : _client = SleekHttpClient(
    authorityGetter: () => _graphAuthority,
    timeOutDuration: _timeOutDuration,
    headersGetter: () => {
      HttpHeaders.acceptHeader: SleekHttpClient.contentTypeJson,
      'user-agent': 'androidapp/0.0.1',
    },
    errorBuilder: HttpResponseException.new,
    interceptors: [
      if (CacheInterceptor.enabled) const CacheInterceptor(),
      const _GraphQLErrorInterceptor(),
      ApiClient.loggingInterceptor,
      ApiClient.connectivityInterceptor,
    ],
  );

  final SleekHttpClient _client;

  /// Client for third-party ticketing sites: full urls, hosts vary per call, no cache.
  final _ticketingClient = SleekHttpClient(
    timeOutDuration: _timeOutDuration,
    errorBuilder: HttpResponseException.new,
    interceptors: [ApiClient.loggingInterceptor, ApiClient.connectivityInterceptor],
  );

  @override
  ApiId decodeStoredId(String encoded) => FranceApiId.fromEncoded(encoded);
  //#endregion

  @override
  bool get supportsGeoSearch => true;

  //#region Requests
  /// Get theaters that match [query] (free text query)
  @override
  Future<List<Theater>> searchTheaters(String query) async {
    // Send request
    // Note: no need to pre-encode query, Uri.https (used internally by SleekHttpClient) already encodes the path.
    final responseJson = await _client.send<JsonObject>(HttpMethod.get, '/_/autocomplete/mobile/theater/$query', authority: 'www.all' + 'ocine.fr');

    // Process result
    final JsonList theatersJson = responseJson['results']!;
    final theaters = theatersJson.map((theaterJson) {
      final JsonObject theaterInfo = theaterJson['data']!;

      return Theater(
        id: FranceApiId(theaterInfo['id'], FranceApiId.typeTheater),
        name: (theaterJson['label'] as String).trim(),
        street: theaterInfo['address'],
        zipCode: theaterInfo['zip'],
        city: theaterInfo['city'],
      );
    }).toList(growable: false);

    // The autocomplete only gives facade photos (not logos), so logos are fetched separately.
    // If it fails or takes too long (results must not wait for a cosmetic data), theaters are just displayed without logo.
    Map<ApiId, String?> logos;
    try {
      logos = await _getTheaterLogos(theaters).timeout(_theaterLogosSearchTimeout);
    } catch (e, s) {
      reportError(e, s);
      logos = const {};
    }
    return theaters.map((theater) => theater.withPoster(logos[theater.id])).toList(growable: false);
  }

  /// Get theaters around geo-position
  @override
  Future<List<Theater>> searchTheatersGeo(double latitude, double longitude) async {
    // Send request
    final responseJson = await _sendGraphQL<JsonObject>(
      query: r'query TheatersList($after: String, $location: CoordinateType, $radius: Float, $card: [LoyaltyCard], $country: CountryCode) { theaterList(location: $location, radius: $radius, after: $after, loyaltyCard:$card, countries: [$country], order: [CLOSEST]) { __typename pageInfo { __typename hasNextPage endCursor } edges { __typename node { __typename ...TheaterFragment } } } } fragment TheaterFragment on Theater { __typename id internalId experience flags { __typename hasPreview hasBooking } poster { __typename id url } name coordinates { __typename distance(from: $location, ' + 'unit: "km") latitude longitude } theaterCircuits { __typename id internalId name } flags { __typename hasBooking } companies { __typename activity company { __typename id internalId name } } location { __typename address zip city country region } tags { __typename list } }',
      variables: {
        'location': {
          'lat': latitude,
          'lon': longitude,
        },
        'radius': 20000,
        'card': [],
        'country': 'FRANCE'
      },
      cache: const CacheOptions.disabled(),   // Position always differs, a cached response would never be used
    );

    // Process result
    final JsonList theatersJson = responseJson['data']!['theaterList']!['edges']!;
    return theatersJson.map((theaterJson) {
      theaterJson = theaterJson['node']!;
      final JsonObject? address = theaterJson['location'];

      return Theater(
        id: FranceApiId.fromEncoded(theaterJson['id']),
        name: (theaterJson['name'] as String).trim(),
        street: address?['address'],
        zipCode: address?['zip'],
        city: address?['city'],
        distance: theaterJson['coordinates']?['distance']?.toDouble(),
        poster: _getPathFromUrl(theaterJson['poster']?['url']),
      );
    }).toList(growable: false);
  }

  @override
  Future<Map<ApiId, String?>> getTheaterLogos(List<Theater> theaters) => _getTheaterLogos(theaters);

  /// Get the logo path of [theaters], by theater id (null if a theater has no logo).
  /// One request for all theaters.
  Future<Map<ApiId, String?>> _getTheaterLogos(List<Theater> theaters) async {
    if (theaters.isEmpty) return const {};

    final fields = [for (final (index, theater) in theaters.indexed) 't$index: theater(id: "${theater.id.encodedId}") { poster { url } }'];
    final responseJson = await _sendGraphQL<JsonObject>(query: '{ ${fields.join(' ')} }', variables: const {});

    // An unknown theater is null, without failing the others
    final JsonObject data = responseJson['data']!;
    return {
      for (final (index, theater) in theaters.indexed)
        theater.id: _getPathFromUrl(data['t$index']?['poster']?['url']),
    };
  }

  @override
  Future<MoviesShowTimes> getMoviesList(List<Theater> theaters, {FetchMode mode = FetchMode.normal}) async {
    // Prepare period
    final from = AppService.now.toDate;    // Truncate date to midnight, so it match request date (that is truncated).
    final to = from.add(const Duration(days: 21));     // Fetch next 21 days

    // Build movieShowTimes list
    final moviesShowTimesMap = <Movie, MovieShowTimes>{};

    // Prepare ghost showtimes map
    final ghostShowTimesMap = <Theater, List<ShowTime>>{};

    // Origin of all theaters data
    final cacheStatus = CacheStatus();

    // Theaters that couldn't be fetched
    final theaterFailures = TheaterFailures();

    // For each theater
    for (final theater in theaters) {
      // Prepare request
      /*** Notes
       * Each request can have a maximum complexity of 12000 points.
       * The [count] variable linearly increase the total request complexity point count.
       *
       * -- 1. Original query --
       * r'query MovieShowtimes($id: String!, $after: String, $count: Int, $from: DateTime!, $to: DateTime!, $hasPreview: Boolean, $order: [ShowtimeSorting], $country: CountryCode) { theater(id: $id) { __typename id internalId name theaterCircuits { __typename id internalId name } flags { __typename hasBooking } companies { __typename company { __typename id internalId name } activity } } movieShowtimeList(theater: $id, from: $from, to: $to, after: $after, first: $count, hasPreview: $hasPreview, order: $order) { __typename totalCount pageInfo { __typename hasNextPage endCursor } edges { __typename node { __typename showtimes { __typename id internalId startsAt isPreview projection techno diffusionVersion data { __typename ticketing { __typename urls type provider } } } movie { __typename id title languages credits(department: DIRECTION, first: 3) { __typename edges { __typename node { __typename person { __typename id internalId firstName lastName } } } } cast(first: 5) { __typename edges { __typename node { __typename actor { __typename id internalId firstName lastName } voiceActor { __typename id internalId firstName lastName } originalVoiceActor { __typename id internalId firstName lastName } } } } releases(type: [RELEASED], country: $country) { __typename releaseDate { __typename date } } genres runTime videos(externalVideo: false, first: 1) { __typename id internalId } stats { __typename userRating { __typename score(base: 5) } pressReview { __typename score(base: 5) } } editorialReviews { __typename rating } poster { __typename url } } } } } }'
       *
       * Complexity: 21 + 203 * count
       * Example: for count = 100 : 20321 points
       *
       * -- 2. Lighter query (minimal fields, but all types kept) --
       * r'query MovieShowtimes($id: String!, $after: String, $count: Int, $from: DateTime!, $to: DateTime!, $hasPreview: Boolean, $order: [ShowtimeSorting], $country: CountryCode) { movieShowtimeList(theater: $id, from: $from, to: $to, after: $after, first: $count, hasPreview: $hasPreview, order: $order) { __typename totalCount pageInfo { __typename hasNextPage endCursor } edges { __typename node { __typename showtimes { __typename startsAt projection diffusionVersion } movie { __typename id title credits(department: DIRECTION, first: 3) { __typename edges { __typename node { __typename person { __typename firstName lastName } } } } cast(first: 5) { __typename edges { __typename node { __typename actor { __typename firstName lastName } voiceActor { __typename firstName lastName } originalVoiceActor { __typename firstName lastName } } } } releases(type: [RELEASED], country: $country) { __typename releaseDate { __typename date } } genres runTime videos(externalVideo: false, first: 1) { __typename id internalId } stats { __typename userRating { __typename score(base: 5) } pressReview { __typename score(base: 5) } } poster { __typename url } } } } } }'
       *
       * Complexity: 152 * count
       * Example: for count = 100 : 15200 points
       *
       * -- 3. Minimalist query --
       * 'query MovieShowtimes($id: String!, $after: String, $count: Int, $from: DateTime!, $to: DateTime!, $hasPreview: Boolean, $order: [ShowtimeSorting], $country: CountryCode) { movieShowtimeList(theater: $id, from: $from, to: $to, after: $after, first: $count, hasPreview: $hasPreview, order: $order) { totalCount pageInfo { hasNextPage endCursor } edges { node { showtimes { startsAt projection diffusionVersion } movie { id title credits(department: DIRECTION, first: 3) { edges { node { person { firstName lastName } } } } cast(first: 5) { edges { node { actor { firstName lastName } voiceActor { firstName lastName } originalVoiceActor { firstName lastName } } } } releases(type: [RELEASED], country: $country) { releaseDate { date } } genres runTime videos(externalVideo: false, first: 1) { id internalId } stats { userRating { score(base: 5) } pressReview { score(base: 5) } } poster { url } } } } } }'
       *
       * Complexity: 97 * count
       * Example: for count = 200 : 19400 points
       *
       */
      const query = r'query MovieShowtimes($id: String!, $after: String, $count: Int, $from: DateTime!, $to: DateTime!, $hasPreview: Boolean, $order: [ShowtimeSorting], $country: CountryCode) { movieShowtimeList(theater: $id, from: $from, to: $to, after: $after, first: $count, hasPreview: $hasPreview, order: $order) { totalCount pageInfo { hasNextPage endCursor } edges { node { showtimes { startsAt projection experience diffusionVersion tags data { ticketing { urls provider } } } movie { id title languages credits(department: DIRECTION, first: 3) { edges { node { person { firstName lastName } } } } cast(first: 5) { edges { node { actor { firstName lastName } voiceActor { firstName lastName } originalVoiceActor { firstName lastName } } } } releases(type: [RELEASED], country: $country) { releaseDate { date } } genres runTime videos(externalVideo: false, first: 1) { id internalId } stats { userRating { score(base: 5) } pressReview { score(base: 5) } } poster { url } } } } } }';

      // Send request
      // Only the request is caught: a parsing error is a bug, and must still fail the whole list
      JsonObject responseJson;
      try {
        responseJson = await _sendGraphQL<JsonObject>(
          query: query,
          variables: {
            'id': theater.id.encodedId,
            'from': _dateToString(from),
            'to': _dateToString(to),
            'count': 100,
            'hasPreview': false,
            'order': [
              'PREVIEW',
              'REVERSE_RELEASE_DATE',
              'WEEKLY_POPULARITY'
            ],
            'country': 'FRANCE'
          },
          cache: CacheOptions(
            key: '$query|${theater.id.encodedId}',    // Without dates, so a response stays usable the next days (past showtimes are filtered out when parsing)
            policy: showtimesCachePolicy(mode),
            status: cacheStatus,
          ),
        );
      } catch (e, s) {
        theaterFailures.add(theater, e, s);
        continue;
      }

      // Process response
      responseJson = responseJson['data']!;

      // Check data
      final JsonObject moviesShowTimesDataJson = responseJson['movieShowtimeList']!;
      if (moviesShowTimesDataJson['pageInfo']['hasNextPage'] == true) {
        final totalCount = moviesShowTimesDataJson['totalCount'];
        reportError(UnimplementedError('MovieShowtimes has more results to be fetched for "${theater.name}" (totalCount: $totalCount)'), StackTrace.current);
      }

      // Get movie info
      final JsonList moviesShowTimesJson = moviesShowTimesDataJson['edges']!;
      for (JsonObject movieShowTimesJson in moviesShowTimesJson) {
        movieShowTimesJson = movieShowTimesJson['node']!;

        // Basic movie info needed for ShowTime building
        final JsonObject? movieJson = movieShowTimesJson['movie'];
        final JsonList? languagesJson = movieJson?['languages'];

        // Build ShowTimes
        final JsonList? showTimesJson = movieShowTimesJson['showtimes'];
        if (isIterableNullOrEmpty(showTimesJson))
          continue;

        final showTimes = showTimesJson!.map((showTimeJson) {
          /*** Audio version & subtitles
           * The API `diffusionVersion` alone is not enough: for french movies, some theaters send "DUBBED" (e.g. UGC),
           * and french subtitles are only announced by the showtime `tags`.
           * So we combine `diffusionVersion` with the `tags`, without any theater-specific rule:
           *   1. LOCAL / DUBBED  -> french audio, subtitles only if announced by a tag
           *   2. ORIGINAL        -> original audio, french subtitles (always the case in France)
           *   (a DUBBED showtime tagged as original version is handled as ORIGINAL, because the theater contradicts itself and the tag is the right one)
           *
           * The movie `languages` is NOT used to guess the version (e.g. to show an ORIGINAL french movie as VF), because:
           *   - it's incomplete for co-productions: a multilingual movie may be listed as french only, while its original version really is subtitled
           *   - some theaters send ORIGINAL for all their showtimes, and also label their french movies as "VOSTF" on their own website
           * So we trust what the theater declares, even if a few theaters give wrong data.
           */
          final rawDiffusionVersion = showTimeJson['diffusionVersion'] as String?;
          final tags = (showTimeJson['tags'] as JsonList?)?.whereType<String>() ?? const <String>[];   // Defensive: null entries were seen in other lists (experiences, projections), not (yet) in tags
          final isOriginal = rawDiffusionVersion == 'ORIGINAL' || (rawDiffusionVersion == 'DUBBED' && tags.contains(_showtimeOriginalVersionTag));
          ShowAudioVersion audioVersion;
          final subtitles = <ShowSubtitles>{};

          // 1. Version in french (LOCAL = french movie in its original language, DUBBED = foreign movie with french voice, or french movie for some theaters)
          // Not subtitled by default: a theater showing it with subtitles (e.g. for deaf people) announces it with a tag.
          if (!isOriginal && (rawDiffusionVersion == 'LOCAL' || rawDiffusionVersion == 'DUBBED')) {
            audioVersion = ShowAudioVersion.french;
            if (tags.any(_showtimeSubtitlesTags.contains)) subtitles.add(ShowSubtitles.french);
          }

          // 2. Original version: subtitles are assumed, even without tag (usual case in France).
          else if (isOriginal) {
            audioVersion = ShowAudioVersion.original;
            subtitles.add(ShowSubtitles.french);
          }

          // Other cases
          else {
            audioVersion = ShowAudioVersion.original;
            reportError(UnimplementedError('Unknown diffusionVersion "$rawDiffusionVersion" for showtime at ${showTimeJson['startsAt']}'), StackTrace.current);
          }

          // Build instance
          return ShowTime(
            DateTime.parse(showTimeJson['startsAt']),
            spec: ShowTimeSpec(
              version: ShowTimeVersion(audioVersion: audioVersion, subtitles: subtitles),
              technology: _parseTechnology(showTimeJson['experience'], showTimeJson['projection']),
            ),
            ticketingUrl: () {    // Needs to be in multiple steps to enforce [firstOrNull] extension static resolution
              final JsonList? ticketing = showTimeJson['data']?['ticketing'];
              if (ticketing == null) return null;
              // The 'relay' provider is ignored: when it's the only one, it always leads to a "Not available online" page
              final JsonList? urls = (ticketing.firstWhereOrNull((t) => t['provider'] == 'default') ?? ticketing.firstWhereOrNull((t) => t['provider'] != 'relay'))?['urls'];
              return urls?.firstOrNull as String?;
            } (),
          );
        }).toList();

        // Filter passed shows
        removeStartedShowTimes(showTimes);

        // Skip this movie if there are no valid showtimes (all passed)
        if (showTimes.isEmpty) continue;

        // Check movie info
        if (movieJson == null) {
          // This may happen when an event (usually a movie, but may be a special local show) doesn't have a proper page on API provider.
          // In that case, showTimes are still available (and ticketing links works), but movie info is empty.
          // On the official Android app, it is displayed as a "blank" movie session: we can add to calendar and book, but no movie info is displayed.
          // On the web site, session is just not displayed at all.
          AnalyticsService.countEvent('ghost_showtimes', {
            'theater': theater.name,
            'showTimesCount': showTimes.length,
            'firstShowTime': showTimes.first.dateTime.toIso8601String(),
          });

          // In that case, collect ghost showtimes in a separate map
          ghostShowTimesMap.putIfAbsent(theater, () => []).addAll(showTimes);

          // And skip movie processing
          continue;
        }

        // Build Movie info
        final String movieId = movieJson['id'];
        var movie = moviesShowTimesMap.keys.firstWhereOrNull((m) => m.id.id == movieId);

        if (movie == null) {
          final JsonList? releasesJson = movieJson['releases'];
          final JsonList? genresJson = movieJson['genres'];
          final String? posterUrl = movieJson['poster']?['url'];
          final JsonList? videosJson = movieJson['videos'];
          final String? trailerId = videosJson?.firstOrNull?['id'];
          final JsonObject statisticsJson = movieJson['stats'] ?? {};

          String? personsFromJson(JsonList? personsJson) {
            if (personsJson == null) return null;
            return personsJson.map((json) {
              json = json['node'];
              final JsonObject? personJson = json['person'] ?? json['actor'] ?? json['voiceActor'] ?? json['originalVoiceActor'];
              return [
                personJson?['firstName'],
                personJson?['lastName'],
              ].joinNotEmpty(' ');
            }).joinNotEmpty(', ');
          }

          String? buildDurationFromApi(String? durationApi) {
            if (isStringNullOrEmpty(durationApi)) return null;

            List<String> parts = durationApi!.split(':');
            if (parts.length != 3) return null;

            final hours = int.tryParse(parts[0]);
            if (hours == null) return null;

            final minutes = int.tryParse(parts[1]);
            if (minutes == null) return null;

            return '${hours}h${minutes.toTwoDigitsString()}';
          }

          final releaseDates = releasesJson?.map((r) => dateFromString(r['releaseDate']?['date'])).nonNulls;
          final releaseDate = (releaseDates == null || releaseDates.isEmpty) ? null : releaseDates.reduce((a, b) => a.isBefore(b) ? a : b);

          movie = Movie(
            id: FranceApiId.fromEncoded(movieId),
            title: (movieJson['title'] as String).trim(),
            languages: languagesJson?.map((languageCode) => _movieLanguageMap[languageCode]).joinNotEmpty(', '),
            directors: personsFromJson(movieJson['credits']?['edges']),
            actors: personsFromJson(movieJson['cast']?['edges']),
            releaseDate: releaseDate,
            durationDisplay: buildDurationFromApi(movieJson['runTime']),
            genres: genresJson?.map((genreApi) => _movieGenresMap[genreApi]).joinNotEmpty(', '),
            poster: _getPathFromUrl(posterUrl),
            trailerId: isStringNullOrEmpty(trailerId) ? null : FranceApiId.fromEncoded(trailerId!),
            usersRating: (statisticsJson['userRating']?['score'] as num?)?.toDouble(),
            pressRating: (statisticsJson['pressReview']?['score'] as num?)?.toDouble(),
          );
        }

        // Get or create MovieShowTimes
        final movieShowTimes = moviesShowTimesMap.putIfAbsent(movie, () => MovieShowTimes(movie!));

        // Update or create TheaterShowTimes
        var theaterShowTimes = movieShowTimes.theatersShowTimes.firstWhereOrNull((t) => t.theater == theater);
        if (theaterShowTimes == null) {
          theaterShowTimes = TheaterShowTimes(theater);
          movieShowTimes.theatersShowTimes.add(theaterShowTimes);
        }
        theaterShowTimes.showTimes.addAll(showTimes);
      }
    }

    // Handle failed theaters (throws if all failed)
    final unavailableTheaters = theaterFailures.resolve(theaters);

    // Return data
    return MoviesShowTimes(
      theaters: theaters,
      moviesShowTimes: moviesShowTimesMap.values.toList(growable: false),
      ghostShowTimes: ghostShowTimesMap.entries.map((e) => TheaterShowTimes(e.key, showTimes: e.value)).toList(growable: false),
      fetchedFrom: from,
      fetchedTo: to,
      updatedAt: cacheStatus.oldestUpdate ?? DateTime.now(),
      isFallback: cacheStatus.isFallback,
      unavailableTheaters: unavailableTheaters,
    );
  }

  /// Get detailed movie info
  /// Return synopsis and certificate
  @override
  Future<MovieInfo> getMovieInfo(ApiId movieId) async {
    // Send request
    final responseJson = await _sendGraphQL<JsonObject>(
      query: r'query MovieMoreInfoQuery($id: String, $country: CountryCode) { movie(id: $id) { id internalId title originalTitle genres type poster { id internalId url } synopsis(long: true) mainRelease { type } movieOperation: operation { target { main { code } data } } countries { id name localizedName } releases(type: [RELEASED], country: $country) { releaseDate { date } companies(activity: [DISTRIBUTION_COMPANIES]) { company { id name } } certificate { code } } dvdReleases: releases(type: [DVD_RELEASE], country: $country) { releaseDate { date } } blueRayReleases: releases(type: [BLU_RAY_RELEASE], country: $country) { releaseDate { date } } VODReleases: releases(type: [VOD_RELEASE], country: $country) { releaseDate { date } } releaseFlags { ...ReleaseUpcomingFragment } data { productionYear budget } format { color audio } languages boxOfficeFR: boxOffice(type: ENTRY, country: FRANCE, period: WEEK) { range { startsAt endsAt } value cumulative } boxOfficeUS: boxOffice(type: PROFIT, country: USA, period: WEEK) { range { startsAt endsAt } value cumulative } relatedTags { internalId name } } } fragment ReleaseUpcomingFragment on ReleaseFlags { release { svod { original exclusive amazonPrime appletv canalplay disney filmotv globoplay mycanal netflix ocs salto sfrPlay adn } } upcoming { svod { original exclusive amazonPrime appletv canalplay disney filmotv globoplay mycanal netflix ocs salto sfrPlay adn } } }',
      variables: {
        'id': movieId.encodedId,
        'country': 'FRANCE'
      },
      cache: const CacheOptions(policy: CachePolicies.movieInfo),
    );

    // Process data
    final JsonObject? movieJson = responseJson['data']?['movie'];

    // Synopsis
    String? synopsis = movieJson?['synopsis'];
    if (synopsis != null) synopsis = convertBasicHtmlTags(synopsis);
    if (synopsis?.isEmpty == true) synopsis = null;

    // Certificate
    // Releases are sorted from newest to oldest, and a re-release often has no certificate: take the first one available
    // (a release with a warning also has an `advice` text, but it is too long for the tooltip: not fetched)
    final JsonList releasesJson = movieJson?['releases'] ?? [];
    final certificateCode = releasesJson
        .map((release) => release['certificate']?['code'] as String?)
        .firstWhereOrNull((code) => code?.isNotEmpty == true);

    // Return data
    return MovieInfo(
      synopsis: synopsis,
      certificate: _parseCertificate(certificateCode),
    );
  }

  static final _certificateCodeRegExp = RegExp(r'^(U|-(\d+))(A?)$');

  /// Parse a certificate code, formatted as `U` or `-<age>`, with an `A` suffix when there is a warning.
  /// Examples: "U", "UA", "-12", "-12A"
  Certificate? _parseCertificate(String? code) {
    if (code == null) return null;

    final match = _certificateCodeRegExp.firstMatch(code.trim());
    final age = match?.group(2);
    final rating = match == null ? null : (age == null ? AgeRating.all : AgeRating.fromAge(int.parse(age)));

    if (rating == null) {
      reportError(UnimplementedError('Unknown certificate "$code"'), StackTrace.current);
      return null;
    }
    return Certificate(rating: rating, hasWarning: match!.group(3) == 'A');
  }

  @override
  Future<VideoData?> getVideoData(ApiId videoId) async {
    // Send request
    JsonObject? responseJson = await _sendGraphQL<JsonObject>(
      query: r'query Video($id: String!, $country: CountryCode) { video(id: $id) { __typename id internalId title type duration language publication { __typename startsAt } relatedEntities { __typename ... on Movie { id title genres poster { __typename url } countries { __typename id name localizedName } cast(first: 5) { __typename edges { __typename node { __typename actor { __typename internalId id countries { __typename id } } } } } releases(type: [RELEASED, SVOD_RELEASE], country: $country) { __typename releaseDate { __typename date } certificate { __typename label } companies(activity: [DISTRIBUTION_COMPANIES]) { __typename company { __typename id internalId name } } } releaseFlags { __typename ...ReleaseUpcomingFragment } credits(department: DIRECTION, first: 5) { __typename edges { __typename node { __typename person { __typename id firstName lastName countries { __typename id } } position { __typename name } } } } data { __typename productionYear } stats { __typename userRating { __typename score(base: 5) } pressReview { __typename score(base: 5) } } editorialReviews { __typename rating } relatedTags { __typename id internalId name scope } } ... on Series { ...VideoSeries } ... on Season { internalId series { __typename ...VideoSeries } } ... on Episode { internalId season { __typename series { __typename ...VideoSeries } } } } files { __typename quality height url size } snapshot { __typename id url } } } fragment ReleaseUpcomingFragment on ReleaseFlags { __typename release { __typename svod { __typename original exclusive amazonPrime appletv canalplay disney filmotv globoplay mycanal netflix ocs salto sfrPlay adn } } upcoming { __typename svod { __typename original exclusive amazonPrime appletv canalplay disney filmotv globoplay mycanal netflix ocs salto sfrPlay adn } } } fragment VideoSeries on Series { __typename id title genres poster { __typename url } countries { __typename id name localizedName } cast(first: 5) { __typename edges { __typename node { __typename actor { __typename id internalId countries { __typename id } } } } } direction: credits(department: DIRECTION) { __typename edges { __typename node { __typename position { __typename name } person { __typename id firstName lastName countries { __typename id } } } } } releaseFlags { __typename ...ReleaseUpcomingFragment } releases(country: $country) { __typename releaseDate { __typename date } companies(activity: [DISTRIBUTION_COMPANIES]) { __typename company { __typename id name } } } stats { __typename userRating { __typename score(base: 5) } pressReview { __typename score(base: 5) } } relatedTags { __typename id internalId scope } }',
      variables: {
        'id': videoId.encodedId,
        'country': 'FRANCE'
      },
    );

    // Process result
    responseJson = responseJson['data']?['video'];
    final JsonList? videosJson = responseJson?['files'];
    if (videosJson == null) {
      AnalyticsService.countEvent('empty_video', {
        'videoId': videoId.id,
        'videoTitle': responseJson?['title'],
      });
      return null;
    }

    // Find highest quality video, but not greater than 720p
    final videos = videosJson.map((json) => MovieVideo.fromJson(json)).toList();
    videos.sort((v1, v2) => v1.height.compareTo(v2.height));
    var bestVideo = videos.firstWhereOrNull((video) => video.height > 700);
    bestVideo ??= videos.last;
    final uri = bestVideo.uri;
    return uri != null ? VideoData(uri) : null;
  }
  //#endregion

  //#region Tools
  static const String _movieBaseUrl = 'https://www.all' + 'ocine.fr/film/fich' + 'efilm';

  @override
  String moviePageUrl(String movieId) => '${_movieBaseUrl}_gen_cfilm=$movieId.html';

  @override
  String movieUsersRatingUrl(String movieId) => '$_movieBaseUrl-$movieId/critiques/spectateurs/';

  @override
  String moviePressRatingUrl(String movieId) => '$_movieBaseUrl-$movieId/critiques/presse/';

  /// Get the full url or an image from [path].
  /// if [isThumbnail] is true, image will be small. Otherwise it will return full size.
  @override
  String? getImageUrl(String? path, {bool isThumbnail = false}) {
    if (path?.isNotEmpty != true) return null;
    return 'https://images.all' + 'ocine.fr/' + (isThumbnail ? 'r_200_200' : '') + path!;
  }
  //#endregion

  //#region Other
  /// End times already fetched, by ticketing url (one per showtime).
  /// A show end time doesn't change, so it's kept for the whole session (errors are not kept, so they can be retried).
  final _showEndTimes = <Uri, DateTime?>{};

  @override
  Future<DateTime?> getShowEndTime(DateTime startAt, Duration? movieDuration, Uri ticketingUri) async {
    if (_showEndTimes.containsKey(ticketingUri)) return _showEndTimes[ticketingUri];
    return _showEndTimes[ticketingUri] = await _fetchShowEndTime(startAt, movieDuration, ticketingUri);
  }

  /// Pathé ads duration, in minutes. Same for all showtimes (no theater, movie or showtime in the request), so it's kept for the whole session.
  int? _patheAdsDuration;

  /// Get the show end time from ticketing url
  Future<DateTime?> _fetchShowEndTime(DateTime startAt, Duration? movieDuration, Uri ticketingUri) async {
    // -- UGC --
    if (ticketingUri.host.contains('ug' + 'c.fr')) {
      final htmlContent = await _ticketingClient.sendUri<String>(HttpMethod.get, ticketingUri);

      // Extract raw value
      final regex = RegExp(r'<div class="showing-endtime.*?">.*?(\d{2}:\d{2}).*?</div>', dotAll: true, caseSensitive: false);
      final match = regex.firstMatch(htmlContent);

      // Extract the captured group containing the time
      final endTime = match?.group(1)?.trim();
      if (endTime == null) throw const DataError('Could not find end time in UGC page');

      // Parse the time and build end date
      final timeParts = endTime.split(':');
      return _endDateFromTime(startAt, int.parse(timeParts[0]), int.parse(timeParts[1]));
    }

    // -- Pathé --
    else if (ticketingUri.host.contains('pa' + 'the.fr')) {
      // Pathé ticketing page is more complex:
      // - Requires javascript to load
      // - Displayed end time is actually just based on start time, movie duration and ads duration
      // So we just fetch the ads duration (actually independent of the movie) and add it to the start time.

      // Ignore if movieDuration is null
      if (movieDuration == null) return null;

      // Get the ads duration (fetched once)
      final adsDuration = _patheAdsDuration ??= await _fetchPatheAdsDuration();

      // Compute total show duration
      final showDuration = movieDuration + Duration(minutes: adsDuration);

      // Return end time
      return startAt.add(showDuration);
    }

    // -- Cotecine --
    // Used by CGR and many other theaters, on their own domains (e.g. `https://example.org/poitiers/r/156317`, redirected to `…/reserver/F615930/D1794400200/VF/2127/`)
    if (RegExp(r'/r/\d+/?$|/reserver/F\d+/D\d+/').hasMatch(ticketingUri.path)) {
      final htmlContent = await _ticketingClient.sendUri<String>(HttpMethod.get, ticketingUri);

      // Extract end time
      final match = RegExp(r'class="s_fin">\s*\(fin prévue à (\d{1,2})h(\d{2})\)').firstMatch(htmlContent);
      if (match != null) return _endDateFromTime(startAt, int.parse(match.group(1)!), int.parse(match.group(2)!));

      // Known cases without end time:
      // - Showtime displayed, but the movie duration is unknown by the theater
      if (htmlContent.contains('class="s_heure"')) return null;

      // - Message from the theater (e.g. communication error, showtime not available for booking)
      final errorMessage = RegExp(r'<p class="erreur"[^>]*>([^<]*)').firstMatch(htmlContent)?.group(1);
      if (errorMessage != null) {
        debugPrint('Cotecine page error: $errorMessage');
        return null;
      }

      throw DataError('Could not find end time in Cotecine page (${ticketingUri.host})');
    }

    // -- Ciné Boutique --
    // Also white-labeled on theaters' own domains, with the show id in the fragment (e.g. `https://example.org/film.html#/media/2021?showId=13470`)
    final fragmentUri = Uri.tryParse(ticketingUri.fragment);
    final isWhiteLabelCineBoutique = ticketingUri.host.isNotEmpty && fragmentUri != null && fragmentUri.path.startsWith('/media/') && fragmentUri.queryParameters.containsKey('showId');
    if (ticketingUri.host.contains('cine.bo' + 'utique') || isWhiteLabelCineBoutique) {
      // Get API token
      final htmlContent = await _ticketingClient.sendUri<String>(HttpMethod.get, ticketingUri);

      // Extract API token (some pages use a self-closing tag)
      final apiToken = RegExp(r'''<meta[^>]+name=["']api_token["'][^>]+content=["']([^"']+)''', caseSensitive: false).firstMatch(htmlContent)?.group(1);
      if (apiToken == null) throw const DataError('Could not find APi Token in Ciné Boutique page');

      // Extract API sub-domain from page assets: it may differ from the page sub-domain
      final subDomain = RegExp(r'https://([\w-]+)\.cineo' + r'ffice\.fr', caseSensitive: false).firstMatch(htmlContent)?.group(1);
      if (subDomain == null) throw const DataError('Could not find API host in Ciné Boutique page');

      // Get showtime data
      final showTimeId = ticketingUri.queryParameters['showId'] ?? fragmentUri?.queryParameters['showId'];
      if (showTimeId == null) throw const DataError('Could not find show id in Ciné Boutique url');
      final showTimeData = await _ticketingClient.sendUri<JsonObject>(HttpMethod.get, Uri.parse('https://$subDomain.cineo' + 'ffice.fr/vad/shows/$showTimeId?api_token=$apiToken'));

      // Extract showtime data
      final endTime = showTimeData['showend'] as String;
      return DateTime.parse(endTime).toLocal();
    }

    return null;
  }

  /// Get the duration of the ads shown before a Pathé movie, in minutes.
  Future<int> _fetchPatheAdsDuration() async {
    // First, get a auth token
    // Sent as a plain string body (not [bodyJson]), so the request keeps its original content type
    final authJson = await _ticketingClient.sendUri<JsonObject>(HttpMethod.post, Uri.parse('https://s.pa' + 'the.fr/oauth/api/jwt/token'), stringBody: json.encode({
      'grant_type': 'client_credentials',
      'client_id': 'API_CLI'
    }));
    final authToken = authJson['access_token'];
    final headers = {
      'Authorization': 'Bearer $authToken',
    };

    // Then, get the ads duration
    final adsJson = await _ticketingClient.sendUri<JsonObject>(HttpMethod.get, Uri.parse('https://s.pa' + 'the.fr/api/setting/fr-FR/booking/display'), headers: headers);
    return adsJson['adsDuration'] as int;
  }

  @override
  String showTimeVersionToDisplayString(ShowTimeVersion version) {
    String label = version.audioVersion.code;
    if (version.subtitles.isNotEmpty) {
      label += 'ST';
      if (version.subtitles.length > 1 || version.subtitles.first != ShowSubtitles.french) {
        reportError(UnimplementedError('ShowTimeVersion subtitles display not implemented for ${version.subtitles}'), StackTrace.current);
      }
    }
    return label;
  }

  @override
  List<String> certificateToDisplayLines(Certificate certificate) {
    final age = certificate.rating.age;
    final label = age == null ? 'Tout public' : 'Interdit aux moins de $age ans';
    return [certificate.hasWarning ? '$label, avec avertissement' : label];
  }
  //#endregion

  //#region Generics
  static final _dateFormat = DateFormat('yyyy-MM-dd');

  /// Build the end date of a show started at [startAt], from its end time of day.
  /// If the end time is before the start time, it means it's on the next day.
  static DateTime _endDateFromTime(DateTime startAt, int hour, int minute) {
    final endDate = startAt.copyWith(hour: hour, minute: minute);
    return endDate.isBefore(startAt) ? endDate.copyWith(day: endDate.day + 1) : endDate;
  }

  /// Return correctly formatted date
  static String _dateToString(DateTime date) => '${_dateFormat.format(date)}T00:00:00';

  /// Return the path part of an url
  static String? _getPathFromUrl(String? url) => url != null ? Uri.parse(url).path : null;

  /// Get an auth token for GraphQL request.
  Future<String> _getAuthToken() async {
    // Using hardcoded token works for now, but it may be revoked at any time.
    return 'djSvAqrtRtyAxgXaQeBE4y:APA91bE4tNtN3prIfZaj9LTeYreLnqx8N4Xyeyh6OWgRGVsL6jcg-G9o-0TDstGCYgPd099dclESXajpMFvilE2_e3bx5qalYY1B-QrPEX0Qs5wESPymVjM';    // S4m v9.7.8
  }

  /// Send a graphQL request
  Future<T> _sendGraphQL<T>({required String query, required JsonObject variables, CacheOptions? cache}) async {
    // Headers
    final headers = {
      'a' + 'c-auth-token': await _getAuthToken(),
      'authorization': 'Bearer eyJ0eXAiOiJKV1QiLCJhbGciO' + 'iJSUzI1NiJ9.eyJpYXQiOjE2NzU0NDEwNTksImV4cCI6MTgzMzU4MDc5OSwidXNlcm5hbWUiOiJhbm9ueW1vdXMiLCJhcHBsaWNhdGlvbl9uYW1lIjoibW9iaWxlIiwidX' + 'VpZCI6ImJmMDQ3YjgzLWQ0MzktNGM0My1iYWQ4LTBhNTc3MzFkZGM4OCIsInNjb3BlIjpudWxsfQ.s-_yFAY2wLi0ggRE_GKjuoH4A1lPBaf9iVhbzqUu_ityjVMe4R' + 'UdQHwlXqedQv3cinnLszpwfMPDg78qrQEn2vfoWe6_Af_pj0WRJV3mhrf4EpTnBFy-7NZoXDLNDtobi99XRUJpG-89kreZXzBZbMuuirVyn0XwHgDk8Pnatdh6uLWiQHSxXz9qeXgNT-R1FOS0aNlS604oAvQ_PJa1CC6qmLFtmjOZUhWul' + 'yBSUos1rhrf3BvEHM4G0XME_ocr_79PIOKWP5c4PrW-8hydQRDQmu-OAaMldsRc9Rgy_8UAYSn4n-AqiUAa1Ckdjz3UpVbA75pJJ6HsbiMZBpNb4nVanaPisL0LuyqcMp0I49iIZbOF0szHK0wZMcVmCuU3ZLTHcQsDWhVhMpA2SdMV6-vR-Vgw86nGCJZ89KQ_-mnvBxI6fPPinzhaTsvspfcnoggJLcZjqV_bRzwB6wn4MjCbI1jEkTSng0ebPZSHXqNx6EHriQ7LEAoMKmckYVVuvKGaYkriemY6SWGSeNTDNn9QPnh4BKAIhitRN0Anxs6vE1IQYUBcpFm7GSxjGi2_wzEy6g5iobEn2MR80wIWLP9k932c' + '7mcE69NSD4y5iyFYIwcdxfBvsrVoPWoEWLdSkwXjsGBgtBv3MA6jRTkFUlZH90V' + 'xcIsNz0BEnH6G240',
      'host': 'graph.all' + 'ocine.fr',
    };

    // Body
    final body = {
      'query': query,
      'variables': variables,
    };

    // Send request
    // Note: a GraphQL request may return a 200 HTTP status code with errors — handled by [_GraphQLErrorInterceptor].
    return await _client.send<T>(HttpMethod.post, _graphPath, headers: headers, bodyJson: body, extra: cache?.toExtra());
  }
  //#endregion
}

/// France specific [ApiId], encoded as base64 of `'$type:$id'`.
/// Base-64 decoded examples : 'Movie:133392', 'Theater:C0026', 'Video:brand.video_legacy.AC.19589606'
///
/// API codes may be int or string.
/// Examples : 133392 (movie), 'P0671' (theater)
class FranceApiId extends ApiId {
  FranceApiId(String id, String type) : super(id, '$type:$id'.toBase64());
  FranceApiId.fromEncoded(String encoded) : super(_decodeId(encoded), encoded);

  static const typeTheater = 'Theater';

  /// Decode an encoded id
  static String _decodeId(String id) {
    final decoded = id.decodeBase64();
    return decoded.substring(decoded.indexOf(':') + 1);
  }
}

/// A GraphQL request may return a 200 HTTP status code with errors in the body.
/// Detects this case and throws [HttpResponseException], since [SleekHttpClient] only treats non-2xx status codes as errors.
class _GraphQLErrorInterceptor implements HttpInterceptor {
  const _GraphQLErrorInterceptor();

  @override
  Future<http.Response> intercept(http.BaseRequest request, HttpInterceptorChain chain) async {
    final response = await chain.proceed(request);
    if (response.isJson) {
      final parsed = response.tryDecodeJson<JsonObject>();
      if (parsed?['errors'] != null) {
        throw HttpResponseException(response, parsed);
      }
    }

    return response;
  }
}

/// Display label of each value of the API `Projection` enum.
/// `null` = no extra charge expected (standard or widespread format): no technology to display (like "Dig" on BE).
const _showtimeProjectionMap = <String, String?>{
  'DIGITAL': null, 'F_2D': null, 'SCOPE': null, 'LED': null,
  'F_4K': null, 'LASER': null, 'HDR': null, 'F_ATMOS': null, 'DOLBY_VISION': null,
  'F_3D': '3D', 'REALD_3D': 'RealD 3D', 'F_4K3D': '3D',
  'IMAX': 'IMAX', 'IMAX_3D': 'IMAX 3D', 'IMAX_70MM': 'IMAX 70mm', 'IMAX_3D_HFR': 'IMAX 3D HFR',
  'HFR': 'HFR', 'F_3DHFR': '3D HFR',
  'F_35MM': '35mm', 'F_70MM': '70mm', 'F_3D70MM': '3D 70mm', 'ANALOG': 'Analogique',
  'F_4D': '4D', 'ONYX': 'Onyx LED', 'MACROXE': 'MacroXE',
};

/// Display label of each value of the API `Experience` enum.
/// `null` = no extra charge expected (generic, sound or comfort-only format): the showtime is considered as a standard one.
const _showtimeExperienceMap = <String, String?>{
  'E_4DX': '4DX', 'SCREEN_X': 'ScreenX', 'DOLBY_CINEMA': 'Dolby Cinema', 'ICE': 'ICE', 'LASER_ULTRA': 'Laser Ultra',
  'INFINITY_VISION': 'Infinity Vision', 'GRAND_LARGE': 'Grand Large', 'INFINITE': 'Infinite', 'ONYX_LED': 'Onyx LED',
  'E_4D_EMOTION': '4D E-Motion', 'MX4D': 'MX4D', 'DBOX': 'D-Box',
  'PLF': null, 'PREMIUM': null, 'PLATINUM': null, 'JUMBO': null, 'SUPER_SCREEN': null,
  'GOLD_CLASS': null, 'LUXURY': null, 'TRADITIONAL_AUDITORIUM': null,
  'DOLBY_ATMOS': null, 'ATMOS_EXPERIENCE': null, 'DOLBY_VISION_ATMOS': null, 'ECLAIR_COLOR': null,
  'BUTT_KICKER': null, 'TREMOR_FX': null, 'LIGHT_VIBES': null,
};

const _movieGenresMap = {
  'ACTION': 'Action',
  'ADVENTURE': 'Aventure',
  'ANIMATION': 'Animation',
  'BIOPIC': 'Biopic',
  'BOLLYWOOD': 'Bollywood',
  'CARTOON': 'Dessin animé',
  'CLASSIC': 'Classique',
  'COMEDY': 'Comédie',
  'COMEDY_DRAMA': 'Comédie dramatique',
  'CONCERT': 'Concert',
  'DETECTIVE': 'Policier',
  'DIVERS': 'Divers',
  'DOCUMENTARY': 'Documentaire',
  'DRAMA': 'Drame',
  'EROTIC': 'Érotique',
  'EXPERIMENTAL': 'Expérimental',
  'FAMILY': 'Famille',
  'FANTASY': 'Fantaisie',
  'HISTORICAL': 'Historique',
  'HISTORICAL_EPIC': 'Épique',
  'HORROR': 'Horreur',
  'JUDICIAL': 'Judiciaire',
  'KOREAN_DRAMA': 'Drama',
  'MARTIAL_ARTS': 'Arts Martiaux',
  'MEDICAL': 'Médical',
  'MOBISODE': 'Programme court',
  'MOVIE_NIGHT': 'Nuit du cinéma',
  'MUSIC': 'Musique',
  'MUSICAL': 'Comédie musicale',
  'OPERA': 'Opéra',
  'ROMANCE': 'Romance',
  'SCIENCE_FICTION': 'Science-fiction',
  'PERFORMANCE': 'Performance',
  'SOAP': 'Drame',
  'SPORT_EVENT': 'Sport',
  'SPY': 'Espion',
  'THRILLER': 'Thriller',
  'WARMOVIE': 'Film de guerre',
  'WEB_SERIES': 'Série web',
  'WESTERN': 'Western',
};

const _frenchLanguageCode = 'FRENCH';

/// Showtime tag announcing the original version.
/// Only used on DUBBED showtimes, where it contradicts `diffusionVersion` (not on LOCAL, where it's set on some french movies).
const _showtimeOriginalVersionTag = 'Localization.Version.Original';

/// Showtime tags announcing french subtitles, on a version in french.
/// "Showtime.Accessibility.HearingImpaired" is NOT one of them: it only means the room is equipped for hearing-impaired people
/// (e.g. induction loop), and can be set on showtimes without any subtitles.
const _showtimeSubtitlesTags = {
  'Localization.Subtitle.French',
  'Showtime.Accessibility.Subtitled',
  'Showtime.Accessibility.OpenCaption',
};

/// Map of language codes to their French display names
const _movieLanguageMap = {
  'ABORIGINAL_LANGUAGE': 'Langue aborigène',
  'AFRICAN_DIALECT': 'Dialecte africain',
  'AFRIKAANS': 'Afrikaans',
  'ALBANIAN': 'Albanais',
  'ALGERIAN': 'Algérien',
  'AMHARIC': 'Amharique',
  'ARABIC': 'Arabe',
  'ARAMAIC': 'Araméen',
  'ARMENIAN': 'Arménien',
  'AZERI': 'Azéri',
  'BAMBARA': 'Bambara',
  'BENGALI': 'Bengali',
  'BOSNIAN': 'Bosnien',
  'BRITON': 'Breton',
  'BULGARIAN': 'Bulgare',
  'BURMESE': 'Birman',
  'CANTONESE': 'Cantonais',
  'CATALAN': 'Catalan',
  'CHINESE': 'Chinois',
  'CREOLE': 'Créole',
  'CZECH': 'Tchèque',
  'DANISH': 'Danois',
  'DUTCH': 'Néerlandais',
  'ENGLISH': 'Anglais',
  'ESTONIAN': 'Estonien',
  'EUSKERA': 'Basque',
  'FARSI': 'Persan (Farsi)',
  'FILIPINO': 'Filipino',
  'FINNISH': 'Finnois',
  'FLEMISH': 'Flamand',
  _frenchLanguageCode: 'Français',
  'GAELIC': 'Gaélique',
  'GALLEGO': 'Galicien',
  'GEORGIAN': 'Géorgien',
  'GERMAN': 'Allemand',
  'GREEK': 'Grec',
  'GUARANI': 'Guarani',
  'HEBREW': 'Hébreu',
  'HINDI': 'Hindi',
  'HOKKIEN': 'Hokkien',
  'HUNGARIAN': 'Hongrois',
  'ICELANDIC': 'Islandais',
  'INDONESIAN': 'Indonésien',
  'INUKTITUT': 'Inuktitut',
  'ITALIAN': 'Italien',
  'JAPANESE': 'Japonais',
  'KANNADA': 'Kannada',
  'KAZAKH': 'Kazakh',
  'KHMER': 'Khmer',
  'KIRGIZIAN': 'Kirghize',
  'KLINGON': 'Klingon',
  'KOREAN': 'Coréen',
  'KURDISH': 'Kurde',
  'LATIN': 'Latin',
  'LATVIAN': 'Letton',
  'LINGALA': 'Lingala',
  'LITHUANIAN': 'Lituanien',
  'MACEDONIAN': 'Macédonien',
  'MALAGASY': 'Malgache',
  'MALAY': 'Malais',
  'MALAYALAM': 'Malayalam',
  'MANDARIN': 'Mandarin',
  'MARATHI': 'Marathi',
  'MAYA': 'Maya',
  'MONGOLESE': 'Mongol',
  'NORWEGIAN': 'Norvégien',
  'OTHER': 'Autre',
  'PASHTO': 'Pachto',
  'PERSIAN': 'Persan',
  'POLISH': 'Polonais',
  'PORTUGUESE': 'Portugais',
  'PUNJABI': 'Pendjabi',
  'ROMANIAN': 'Roumain',
  'ROMANY': 'Romani',
  'RUSSIAN': 'Russe',
  'SERB': 'Serbe',
  'SERBO_CROAT': 'Serbo-croate',
  'SIGN_LANGUAGE': 'Langue des signes',
  'SILENT': 'Muet',
  'SLOVAK': 'Slovaque',
  'SLOVENIAN': 'Slovène',
  'SOMALI': 'Somali',
  'SOTHO': 'Sotho',
  'SPANISH': 'Espagnol',
  'SWAHILI': 'Swahili',
  'SWEDISH': 'Suédois',
  'SWISS_GERMAN': 'Suisse allemand',
  'TADZHIK': 'Tadjik',
  'TAMIL': 'Tamoul',
  'THAI': 'Thaï',
  'TELUGU': 'Télougou',
  'TIBETAN': 'Tibétain',
  'TURKISH': 'Turc',
  'UKRAINIAN': 'Ukrainien',
  'UNDETERMINED_LANGUAGE': 'Langue indéterminée',
  'URDU': 'Ourdou',
  'VALENCIANO': 'Valencien',
  'VIETNAMESE': 'Vietnamien',
  'WOLOF': 'Wolof',
  'YIDDISH': 'Yiddish',
  'ZANSKARI': 'Zanskari',
  'ZULU': 'Zoulou',
};