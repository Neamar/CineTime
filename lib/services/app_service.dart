import 'dart:ui';

import 'package:cinetime/main.dart';
import 'package:cinetime/models/_models.dart';
import 'package:cinetime/services/analytics_service.dart';
import 'package:cinetime/services/api_client.dart';
import 'package:cinetime/services/storage_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:value_stream/value_stream.dart';

import 'api_client_be.dart';
import 'api_client_fr.dart';
import 'cache_interceptor.dart';

class AppService {
  //#region Init
  static final AppService instance = AppService();

  Country _country = StorageService.readCountry() ?? _initCountry();
  Country get country => _country;

  /// Country to use when none has been saved yet, saved right away so it doesn't change on next launch.
  /// Existing data means an update from v2 (France only, country wasn't saved): keep France, so this data stays valid.
  /// Otherwise (fresh install), based on device locale.
  static Country _initCountry() {
    final country = StorageService.hasProviderData || PlatformDispatcher.instance.locale.countryCode != 'BE' ? Country.france : Country.belgium;
    StorageService.saveCountry(country);    // No need to await
    return country;
  }

  static ApiClient _apiClientFor(Country country) => switch (country) {
    Country.france => FranceApiClient(),
    Country.belgium => BelgiumApiClient(),
  };

  late ApiClient apiClient = _apiClientFor(_country);
  static ApiClient get api => instance.apiClient;

  /// Mockable [DateTime.now()]
  static DateTime get now => false ? DateTime(2021, 9, 13, 11, 55) : DateTime.now();
  //#endregion

  //#region Country
  /// Whether there is local data (selected/favorite theaters, hidden movies) that would be lost by switching country.
  bool get hasLocalData => selectedTheaters.value.isNotEmpty || favoriteTheaters.value.isNotEmpty || hiddenMoviesIds.value.isNotEmpty;

  /// Switch to another country's API provider.
  /// Wipes the local data tied to the previous provider (theater/movie ids, etc).
  void switchCountry(Country country) async {
    if (country == _country) return;

    // Clear in-memory state
    selectedTheaters.add(const UnmodifiableSetView.empty());
    favoriteTheaters.add(const UnmodifiableSetView.empty());
    hiddenMoviesIds.add(const UnmodifiableSetView.empty());

    // Swap provider
    _country = country;
    apiClient = _apiClientFor(country);

    // Update local storage
    () async {
      await StorageService.clearProviderData();
      await StorageService.saveCountry(country);
    } ();

    // Clear API cache
    CacheInterceptor.clear();   // No need to await
  }
  //#endregion

  //#region Selected theaters

  // Selected/favorite theaters and hidden movies all follow the same pattern:
  // - In-memory state is a stream, updated synchronously: the UI can rely on it right away, and listen to it.
  // - Every change is persisted by a listener, in emission order: callers don't need to await anything.
  // - UnmodifiableSetView ensures that every change uses a new Set instance, so the UI is properly refreshed.

  static const _maxSelected = 5;
  late final selectedTheaters = DataStream<UnmodifiableSetView<Theater>>(UnmodifiableSetView(StorageService.readSelectedTheaters().toSet()))
    ..listen(StorageService.saveSelectedTheaters);    // Must be "late" to ensure proper class instanciation flow

  bool isSelected(Theater theater) => selectedTheaters.value.contains(theater);

  bool selectTheater(Theater theater, {bool clearFirst = false}) {
    theater = _withSavedLogo(theater);   // TEMP, with the logos migration
    if (!clearFirst && selectedTheaters.value.length >= _maxSelected) {
      showMessage(App.navigatorContext, 'Maximum $_maxSelected cinémas 😢', isError: true); // Do not await
      return false;
    }

    selectedTheaters.add(UnmodifiableSetView(clearFirst ? {theater} : {...selectedTheaters.value, theater}));
    return true;
  }

  bool unselectTheater(Theater theater) {
    if (selectedTheaters.value.length <= 1) {
      showMessage(App.navigatorContext, 'Minium 1 cinéma', isError: true); // Do not await
      return false;
    }

    selectedTheaters.add(UnmodifiableSetView({...selectedTheaters.value}..remove(theater)));
    return true;
  }
  //#endregion

  //#region Favorite theaters
  late final favoriteTheaters = DataStream<UnmodifiableSetView<Theater>>(UnmodifiableSetView(StorageService.readFavoriteTheaters().toSet()))
    ..listen(StorageService.saveFavoriteTheaters);    // Must be "late" to ensure proper class instanciation flow

  bool isFavorite(Theater theater) => favoriteTheaters.value.contains(theater);

  void addToFavorites(Theater theater) {
    theater = _withSavedLogo(theater);   // TEMP, with the logos migration
    favoriteTheaters.add(UnmodifiableSetView({...favoriteTheaters.value, theater}));
    AnalyticsService.countEvent('theater_favorited', {
      'theaterId': theater.id.id,
      'favoriteCount': favoriteTheaters.value.length,
    });   // Do not await
  }

  void removeFromFavorites(Theater theater) => favoriteTheaters.add(UnmodifiableSetView({...favoriteTheaters.value}..remove(theater)));
  //#endregion

  //#region Hidden movies
  final hiddenMoviesIds = DataStream<UnmodifiableSetView<String>>(UnmodifiableSetView(StorageService.readHiddenMoviesIds().toSet()))
    ..listen(StorageService.saveHiddenMoviesIds);

  bool isMovieHidden(Movie movie) => hiddenMoviesIds.value.contains(movie.id.id);

  void hideMovie(Movie movie) => hiddenMoviesIds.add(UnmodifiableSetView({...hiddenMoviesIds.value, movie.id.id}));
  void unHideMovie(Movie movie) => hiddenMoviesIds.add(UnmodifiableSetView({...hiddenMoviesIds.value}..remove(movie.id.id)));
  //#endregion

  //#region TEMP Theater logos migration
  /// Pause before starting: showtimes are loaded (and cached) first, as on Belgium they use the same pages as the logos.
  static const _theaterLogosMigrationDelay = Duration(seconds: 5);

  /// TEMP Fetch the logos of the theaters saved before logos existed. Meant to be called at startup, without waiting for it.
  /// The marker is only set when everything succeeded, otherwise it's all done again on next launch.
  /// To remove: this region (and its calls in selectTheater/addToFavorites), its call in main(), [ApiClient.getTheaterLogos] (and implementations), and the marker in [StorageService].
  Future<void> migrateTheaterLogos() async {
    if (StorageService.readTheaterLogosMigrated()) return;

    try {
      await Future.delayed(_theaterLogosMigrationDelay);

      // Selected and favorite theaters, without duplicates (compared by id) and those that already have a logo
      final theaters = {...selectedTheaters.value, ...favoriteTheaters.value}.where((theater) => theater.poster == null).toList(growable: false);
      if (theaters.isNotEmpty) {
        final logos = await apiClient.getTheaterLogos(theaters);

        // Update by id the current values, as selection may have changed meanwhile.
        // A new set is built, because Set.add doesn't replace an equal element (equality is by id).
        selectedTheaters.add(UnmodifiableSetView(_withLogos(selectedTheaters.value, logos)));
        favoriteTheaters.add(UnmodifiableSetView(_withLogos(favoriteTheaters.value, logos)));
      }

      await StorageService.saveTheaterLogosMigrated();
    } catch (e, s) {
      reportError(e, s);
    }
  }

  static Set<Theater> _withLogos(Set<Theater> theaters, Map<ApiId, String?> logos) =>
    theaters.map((theater) => logos.containsKey(theater.id) ? theater.withPoster(logos[theater.id]) : theater).toSet();

  /// TEMP [theater] with the logo of its saved version, if it has none itself.
  /// The UI can hold an older instance (e.g. listed before the migration), that would otherwise replace the saved theater and lose its logo for good.
  Theater _withSavedLogo(Theater theater) {
    if (theater.poster != null) return theater;

    final savedPoster = selectedTheaters.value.lookup(theater)?.poster ?? favoriteTheaters.value.lookup(theater)?.poster;
    return savedPoster == null ? theater : theater.withPoster(savedPoster);
  }
  //#endregion
}
