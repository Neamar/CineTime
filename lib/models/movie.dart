import 'package:cinetime/models/_models.dart';
import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/utils/_utils.dart';

class Movie extends Identifiable {
  Movie({
    required ApiId id,
    required this.title,
    this.originalTitle,
    this.poster,
    this.releaseYear,
    this.releaseDate,
    this.languages,
    this.trailerId,
    this.country,
    this.countryCode,
    this.directors,
    this.actors,
    this.genres,
    this.synopsis,
    this.durationDisplay,
    this.usersRating,
    this.pressRating,
  }) : super(id);

  final String title;
  final String? originalTitle;
  final String? poster;    // Path to the image (not full url)

  final String? releaseYear;    // Only the year (when full release date is not available)
  final DateTime? releaseDate;
  /// Release date used for sorting : falls back to the 1st january of [releaseYear] when the full date is not available
  late final int? _releaseYearInt = int.tryParse(releaseYear ?? '');
  late final DateTime? releaseDateForSort = releaseDate ?? (_releaseYearInt != null ? DateTime(_releaseYearInt) : null);
  late final String? releaseYearDisplay = () {
    final releaseYearResolved = () {
      final releaseDate = this.releaseDate;
      if (releaseDate != null) {
        // Display release year if movie is more than 6 month old
        return AppService.now.difference(releaseDate) > const Duration(days: 6 * 30)
            ? releaseDate.year.toString()
            : null;
      } else if (releaseYear != null) {
        // Display is year is NOT current year
        final currentYear = AppService.now.year.toString();
        return currentYear != releaseYear
            ? releaseYear
            : null;
      }
      return null;
    } ();
    return releaseYearResolved != null ? '($releaseYearResolved)' : null;
  } ();
  late final String? releaseDateDisplay = releaseDate?.toReleaseDateDisplay();

  /// Formated, displayable list of language, in french
  final String? languages;

  final String? country;
  final String? countryCode;
  late final String? countryDisplay = countryCode ?? country;

  final ApiId? trailerId;
  final String? directors;
  final String? actors;
  final String? genres;
  final String? synopsis;

  final String? durationDisplay;
  late final Duration duration = () {
    if (durationDisplay == null) return Duration.zero;

    final parts = durationDisplay!.split('h');
    if (parts.length != 2) return Duration.zero;

    return Duration(
      hours: int.parse(parts[0]),
      minutes: int.parse(parts[1]),
    );
  } ();

  final double? usersRating;
  final double? pressRating;
  double? getRating({MovieRatingType? preferredType}) => switch(preferredType) {
    MovieRatingType.users || null => usersRating ?? pressRating,
    MovieRatingType.press => pressRating ?? usersRating,
  };

  String get movieUrl => AppService.api.moviePageUrl(id.id);
  String get usersRatingUrl => AppService.api.movieUsersRatingUrl(id.id);
  String get pressRatingUrl => AppService.api.moviePressRatingUrl(id.id);

  /// Return true if this movie match the [search] query
  bool matchSearch(String search) {
    search = search.normalized;
    if (title.normalized.contains(search)) return true;
    if (directors?.normalized.contains(search) == true) return true;
    if (actors?.normalized.contains(search) == true) return true;
    return false;
  }

  int compareTo(Movie other, MovieSortType type) {
    switch(type) {
      case MovieSortType.usersRating:
        if (usersRating != null && other.usersRating != null) return other.usersRating!.compareTo(usersRating!);
        if (pressRating != null && other.pressRating != null) return other.pressRating!.compareTo(pressRating!);
        return title.compareTo(other.title);
      case MovieSortType.pressRating:
        if (pressRating != null && other.pressRating != null) return other.pressRating!.compareTo(pressRating!);
        if (usersRating != null && other.usersRating != null) return other.usersRating!.compareTo(usersRating!);
        return title.compareTo(other.title);
      case MovieSortType.releaseDate:
        final date1 = releaseDateForSort ?? DateTime.fromMillisecondsSinceEpoch(0);
        final date2 = other.releaseDateForSort ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dateComparison = date2.compareTo(date1);
        return dateComparison != 0 ? dateComparison : title.compareTo(other.title);
      case MovieSortType.nextShow:
        return title.compareTo(other.title);  // Fallback: showtime data not available at Movie level
      case MovieSortType.duration:
        final durationComparison = duration.compareTo(other.duration);
        return durationComparison != 0 ? durationComparison : title.compareTo(other.title);
    }
  }
}

/// Movie informations, that needs a dedicated movie network call to be fetched.
class MovieInfo {
  const MovieInfo({
    this.synopsis,
    this.certificate,
    this.releaseDate,
    this.genres,
    this.pressRating,
    this.trailerId,
  });

  final String? synopsis;
  final Certificate? certificate;
  final DateTime? releaseDate;
  final String? genres;
  final double? pressRating;
  final ApiId? trailerId;
}

/// Age rating of a movie, with its content warnings.
class Certificate {
  const Certificate({required this.rating, this.hasWarning = false, this.warnings = const []});

  final AgeRating rating;

  /// There is a warning, but its content is unknown (FR)
  final bool hasWarning;

  /// Content warnings, as labelled by the source (BE)
  final List<String> warnings;
}

enum AgeRating {
  all(null),
  kids(null),
  age6(6),
  age9(9),
  age10(10),
  age12(12),
  age14(14),
  age16(16),
  age18(18);

  const AgeRating(this.age);

  /// Minimum age, null when there is none
  final int? age;

  static AgeRating? fromAge(int age) => values.firstWhereOrNull((rating) => rating.age == age);
}

class MovieVideo {
  const MovieVideo({
    this.quality,
    required this.height,
    required this.url,
    required this.size,
  });

  final String? quality;
  final int height;
  final String url;
  final int size;

  Uri? get uri => Uri.tryParse(url);

  factory MovieVideo.fromJson(Map<String, dynamic> json) => MovieVideo(
    quality: json['quality'],
    height: json['height'],
    url: json['url'],
    size: json['size'],
  );
}

enum MovieSortType {
  usersRating('Note spectateurs', preferredRatingType: MovieRatingType.users),
  pressRating('Note presse', preferredRatingType: MovieRatingType.press),
  releaseDate('Date de sortie'),
  nextShow('Prochaine séance'),
  duration('Durée');

  const MovieSortType(this.label, {this.preferredRatingType});

  final String label;
  final MovieRatingType? preferredRatingType;
}

enum MovieRatingType { users, press }
