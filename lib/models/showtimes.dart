import 'dart:collection';

import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/utils/_utils.dart';
import '_models.dart';

class MoviesShowTimes {
  MoviesShowTimes({
    required this.theaters,
    required this.moviesShowTimes,
    required this.ghostShowTimes,
    required this.fetchedFrom,
    required this.fetchedTo,
    required this.updatedAt,
    required this.isFallback,
    required this.unavailableTheaters,
  });

  /// List of all theaters (including [unavailableTheaters])
  final List<Theater> theaters;

  /// List of movies, containing showtimes for each theater
  final List<MovieShowTimes> moviesShowTimes;

  /// List of ghost showtimes (showtimes without movie info), grouped by theater.
  final List<TheaterShowTimes> ghostShowTimes;

  /// Date from which showtimes were fetched
  final DateTime fetchedFrom;

  /// Date until which showtimes were fetched
  final DateTime fetchedTo;

  /// Date of the oldest theater data (network call date, possibly served from cache since)
  final DateTime updatedAt;

  /// Whether some theater data is an outdated fallback, served because it couldn't be updated (e.g. offline)
  final bool isFallback;

  /// Theaters whose showtimes couldn't be fetched (e.g. offline, without cached data)
  final List<Theater> unavailableTheaters;

  /// Whether some theater data couldn't be updated: outdated ([isFallback]), or missing ([unavailableTheaters])
  bool get isIncomplete => isFallback || unavailableTheaters.isNotEmpty;

  late final String periodDisplay = () {
    var fetchedTo = this.fetchedTo;
    if(fetchedTo == fetchedTo.toDate) fetchedTo = fetchedTo.subtract(const Duration(minutes: 5));   // If [fetchedTo] is midnight, means it's excluded
    return 'Entre le ${fetchedFrom.day} et le ${fetchedTo.day}';
  } ();

  /// All dates with at least a show, without duplicates.
  late final Set<Date> daysWithShow = () {
    final daysWithShow = <Date>{};
    for (final mst in moviesShowTimes) {
      for (final tst in mst.theatersShowTimes) {
        daysWithShow.addAll(tst.daysWithShow);
      }
    }
    return daysWithShow;
  } ();
}

class MovieShowTimes {
  MovieShowTimes(this.movie, {List<TheaterShowTimes>? theatersShowTimes}) :
    theatersShowTimes = theatersShowTimes ?? [];

  final Movie movie;
  final List<TheaterShowTimes> theatersShowTimes;

  /// Lazily computed & cached list of all showtimes specs, sorted.
  late final List<ShowTimeSpec> showTimesSpecOptions = () {
    final options = SplayTreeSet<ShowTimeSpec>((s1, s2) => s1.compareTo(s2));
    for (final theaterShowTimes in theatersShowTimes) {
      for (final showTime in theaterShowTimes.showTimes) {
        options.add(showTime.spec);
      }
    }
    return options.toList(growable: false);
  } ();

  /// Versions of all showtimes, sorted (order kept from [showTimesSpecOptions]).
  late final List<ShowTimeVersion> versions = showTimesSpecOptions.map((spec) => spec.version).toSet().toList(growable: false);

  /// Technology labels of all showtimes, standard first.
  late final List<String> technologies = showTimesSpecOptions
      .map((spec) => spec.technology)
      .toSet()
      .sortedBy((technology) => technology ?? '')
      .map((technology) => technology ?? ShowTimeSpec.standardTechnologyLabel)
      .toList(growable: false);

  /// Whether at least one showtime matches [filter].
  bool hasShowTimes(ShowTimeFilter filter) => showTimesSpecOptions.any(filter.matches);

  /// Whether [filter] mixes several technologies, so special ones need to be told apart.
  bool mixesTechnologies(ShowTimeFilter filter) => filter.technology == null && technologies.length > 1;

  /// Total number of showtimes across all theaters, whatever their spec.
  late final int showTimesCount = theatersShowTimes.map((tst) => tst.showTimes.length).sum;

  /// Number of showtimes across all theaters matching [filter].
  int getFilteredShowTimesCount(ShowTimeFilter filter) => theatersShowTimes.map((tst) => tst.getFilteredShowTimes(filter).length).sum;

  /// The earliest upcoming showtime date across all theaters.
  late final DateTime? nextShowDate = theatersShowTimes
    .map((tst) => tst.showTimes.firstOrNull?.dateTime)
    .nonNulls
    .minOrNull;

  int compareTo(MovieShowTimes other, MovieSortType type) {
    if (type == MovieSortType.nextShow) {
      final d1 = nextShowDate;
      final d2 = other.nextShowDate;
      if (d1 != null && d2 != null) return d1.compareTo(d2);
      if (d1 != null) return -1;  // this has a show, other doesn't → sort first
      if (d2 != null) return 1;   // other has a show, this doesn't → sort last
    }
    return movie.compareTo(other.movie, type);
  }
}

class TheaterShowTimes {
  TheaterShowTimes(this.theater, { List<ShowTime>? showTimes }) :
    showTimes = showTimes ?? <ShowTime>[];

  /// Theater data
  final Theater theater;

  /// Unfiltered list of showtimes, sorted by date
  final List<ShowTime> showTimes;


  /// Simple cache for [getFilteredShowTimes]
  final _filteredShowTimes = <ShowTimeFilter, List<ShowTime>>{};

  /// Return showtimes matching [filter].
  /// Memoized in memory per [filter].
  List<ShowTime> getFilteredShowTimes(ShowTimeFilter filter) => _filteredShowTimes.putIfAbsent(filter, () => showTimes.where((st) => filter.matches(st.spec)).toList(growable: false));


  /// All dates with at least a show, without duplicates, sorted.
  late final SplayTreeSet<Date> daysWithShow = showTimes.daysWithShow;


  /// Simple cache for [getFilteredDayWithShow]
  final _filteredDayWithShow = <ShowTimeFilter, SplayTreeSet<Date>>{};

  /// All dates with at least a show matching [filter], without duplicates, sorted.
  /// Memoized in memory per [filter].
  SplayTreeSet<Date> getFilteredDayWithShow(ShowTimeFilter filter) => _filteredDayWithShow.putIfAbsent(filter, () => getFilteredShowTimes(filter).daysWithShow);


  /// Return a short summary of the next showtimes
  /// Examples :
  /// - 'Tous les jours'
  /// - 'Me Je Ve Sa Di'
  /// - 'Prochaine séance le Me 25 mars'
  late final String showTimesSummary = () {
    final today = AppService.now.toDate;
    final nextWednesday = today.getNextWednesday();

    // If there are no date before next wednesday
    if (daysWithShow.first.isAfterOrSame(nextWednesday))
      return 'Prochaine séance le ${daysWithShow.first.toWeekdayString(withDay: true, withMonth: true)}';

    // Get all dates with a show before next wednesday
    final currentWeekShowTimes = daysWithShow.where((date) => date.isBefore(nextWednesday));

    // If dates are each days until next tuesday
    if (nextWednesday.difference(today).inDays == currentWeekShowTimes.length)
      return 'Tous les jours';

    // Fill a list of formatted weekday string
    final weekdaysString = currentWeekShowTimes.map((weekday) => weekday.toWeekdayString());

    // Return formatted line
    return weekdaysString.join(' ');
  } ();


  TheaterShowTimes copyWith({List<ShowTime>? showTimes}) => TheaterShowTimes(
    theater,
    showTimes: showTimes ?? this.showTimes,
  );
}

extension ExtendedShowTimeList on List<ShowTime> {
  /// All dates with at least a show, without duplicates, sorted.
  SplayTreeSet<Date> get daysWithShow => SplayTreeSet.of(map((s) => s.dateTime.toDate));
}

class DayShowTimes {
  const DayShowTimes(this.date, this.showTimes);

  /// Date
  final Date date;

  /// Showtimes list for this [day].
  /// Elements are aligned per time, so some may be null.
  final List<ShowTime?> showTimes;
}

class ShowTime {
  const ShowTime(this.dateTime, {required this.spec, this.ticketingUrl});

  /// Date and Time
  final DateTime dateTime;

  /// Spec
  final ShowTimeSpec spec;

  /// Ticketing/booking URL
  final String? ticketingUrl;
}

/// Showtimes selection criteria, `null` meaning all.
class ShowTimeFilter {
  const ShowTimeFilter({
    this.version,
    this.technology,
  });

  /// Audio version + subtitles
  final ShowTimeVersion? version;

  /// Technology label, see [ShowTimeSpec.technologyLabel]
  final String? technology;

  bool matches(ShowTimeSpec spec) =>
      (version == null || spec.version == version) &&
      (technology == null || spec.technologyLabel == technology);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is ShowTimeFilter &&
              runtimeType == other.runtimeType &&
              version == other.version &&
              technology == other.technology;

  @override
  int get hashCode => Object.hash(version, technology);
}

class ShowTimeSpec implements Comparable<ShowTimeSpec> {
  const ShowTimeSpec({
    required this.version,
    this.technology,
  });

  static const standardTechnologyLabel = '2D';

  /// Audio version + subtitles
  final ShowTimeVersion version;

  /// Technology, already formatted for display by the API client (`null` for a standard 2D projection).
  /// Examples: 3D, IMAX, IMAX 3D, LaserUltra, 4DX 3D, ...
  final String? technology;

  /// [technology], with a label for a standard projection too.
  String get technologyLabel => technology ?? standardTechnologyLabel;

  /// Whether this is not a standard projection.
  bool get isSpecial => technology != null;

  @override
  int compareTo(ShowTimeSpec other) {
    // 1. Compare version
    final versionComparison = version.compareTo(other.version);
    if (versionComparison != 0) return versionComparison;

    // 2. Compare technology
    return (technology ?? '').compareTo(other.technology ?? '');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is ShowTimeSpec &&
              runtimeType == other.runtimeType &&
              version == other.version &&
              technology == other.technology;

  @override
  int get hashCode => version.hashCode ^ technology.hashCode;
}

/// Audio version + subtitles of a showtime (VO, VF, VOST, ...)
class ShowTimeVersion implements Comparable<ShowTimeVersion> {
  const ShowTimeVersion({
    required this.audio,
    this.subtitles = const {},
  });
  factory ShowTimeVersion.fromJson(Map<String, dynamic> json) => ShowTimeVersion(
    audio: ShowAudioVersion.values.byName(json['audio']),
    subtitles: {for (final name in json['subtitles']) ShowSubtitles.values.byName(name)},
  );

  // Audio version
  final ShowAudioVersion audio;

  /// Subtitles
  final Set<ShowSubtitles> subtitles;

  /// Closest version to this one among [versions] (sorted), or `null` if none has the same audio.
  /// Prefers the most subtitles in common, then any subtitles if this one has some (or none if it has none), then the first one.
  ShowTimeVersion? findClosest(Iterable<ShowTimeVersion> versions) => maxBy(
    versions.where((version) => version.audio == audio),
    (version) => version.subtitles.intersection(subtitles).length * 2 + (version.subtitles.isEmpty == subtitles.isEmpty ? 1 : 0),
  );

  @override
  int compareTo(ShowTimeVersion other) {
    // 1. Compare audio version
    final audioComparison = Enum.compareByIndex(audio, other.audio);
    if (audioComparison != 0) return audioComparison;

    // 2. Compare subtitles by length (shorter first), then by content (so versions with different subtitles never compare equal)
    final subtitleLengthComparison = subtitles.length.compareTo(other.subtitles.length);
    if (subtitleLengthComparison != 0) return subtitleLengthComparison;
    return subtitles.map((s) => s.code).compareUnordered(other.subtitles.map((s) => s.code));
  }

  static const _setEquality = SetEquality();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is ShowTimeVersion &&
              runtimeType == other.runtimeType &&
              audio == other.audio &&
              _setEquality.equals(subtitles, other.subtitles);

  @override
  int get hashCode => audio.hashCode ^ _setEquality.hash(subtitles);

  Map<String, dynamic> toJson() => {
    'audio': audio.name,
    'subtitles': subtitles.map((s) => s.name).toList(growable: false),
  };
}

enum ShowAudioVersion {
  original('VO', 'Version originale'),
  french('VF', 'Version française'),
  dutch('VN', 'Version néerlandaise'),
  german('DF', 'Version allemande');

  const ShowAudioVersion(this.code, this.label);

  final String code;
  final String label;
}

enum ShowSubtitles {
  french('FR', 'Sous-titres français'),
  english('EN', 'Sous-titres anglais'),
  dutch('NL', 'Sous-titres néerlandais');

  const ShowSubtitles(this.code, this.label);

  final String code;
  final String label;
}
