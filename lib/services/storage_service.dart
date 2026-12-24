import 'dart:convert';

import 'package:cinetime/models/_models.dart';
import 'package:cinetime/services/api_client.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences/util/legacy_to_async_migration_util.dart';

class StorageService {
  //#region Init
  static late SharedPreferencesWithCache _storage;
  static const _migrationCompletedKey = 'migrationCompleted';

  static Future<void> init() async {
    // TEMP One-time import of data stored by the legacy API (different store and "flutter." key prefix)
    await migrateLegacySharedPreferencesToSharedPreferencesAsyncIfNecessary(
      legacySharedPreferencesInstance: await SharedPreferences.getInstance(),
      sharedPreferencesAsyncOptions: const SharedPreferencesOptions(),
      migrationCompletedKey: _migrationCompletedKey,
    );
    _storage = await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions());

    // TEMP One-time conversion of theaters stored in the v3.0.0 format
    await _migrateTheatersStorage();
  }
  //#endregion

  //#region Country
  static const _countryKey = 'country';
  static Future<void> saveCountry(Country country) => _storage.setString(_countryKey, country.name);
  static Country? get country => Country.values.firstWhereOrNull((c) => c.name == _storage.getString(_countryKey));

  /// Keys of the data tied to an API provider, which is not valid anymore after switching country.
  static const _providerKeys = [_selectedTheatersKey, _favoriteTheatersKey, _hiddenMoviesIdsKey];

  /// Whether there is data tied to an API provider (selected/favorite theaters, hidden movies).
  static bool get hasProviderData => _providerKeys.any(_storage.containsKey);

  /// Remove the data tied to the API provider (selected/favorite theaters, hidden movies), which is not valid anymore after switching country.
  /// Other settings are kept.
  static Future<void> clearProviderData() => Future.wait(_providerKeys.map(_storage.remove));
  //#endregion

  //#region Sorting
  static const _movieSortingKey = 'movieSorting';
  static Future<void> saveMovieSorting(MovieSortType value) => _storage.setString(_movieSortingKey, value.name);
  static MovieSortType? get movieSorting => MovieSortType.values.firstWhereOrNull((e) => e.name == _storage.getString(_movieSortingKey));
  //#endregion

  //#region Showtimes filters
  // Nothing is stored when there is no filter.

  static const _versionFilterKey = 'showTimesVersionFilter';
  static Future<void> saveVersionFilter(ShowTimeVersion? version) => _saveStringOrRemove(_versionFilterKey, version == null ? null : json.encode(version));
  static ShowTimeVersion? get versionFilter {
    final versionString = _storage.getString(_versionFilterKey);
    if (versionString == null) return null;
    try {
      return ShowTimeVersion.fromJson(json.decode(versionString));
    } catch(e, s) {
      reportError(e, s);
      return null;
    }
  }

  /// Technology label
  static const _technologyFilterKey = 'showTimesTechnologyFilter';
  static Future<void> saveTechnologyFilter(String? label) => _saveStringOrRemove(_technologyFilterKey, label);
  static String? get technologyFilter => _storage.getString(_technologyFilterKey);

  static Future<void> _saveStringOrRemove(String key, String? value) => value == null ? _storage.remove(key) : _storage.setString(key, value);
  //#endregion

  //#region Theaters
  // Each list is stored as a whole (theaters data included) in a single key, so a change is a single write.
  static const _selectedTheatersKey = 'selectedTheaterList';
  static const _favoriteTheatersKey = 'favoriteTheaterList';
  static const _listSeparator = '|';

  static Future<void> saveSelectedTheaters(Iterable<Theater> theaters) => _saveTheaters(_selectedTheatersKey, theaters);
  static List<Theater> readSelectedTheaters() => _readTheaters(_selectedTheatersKey);

  static Future<void> saveFavoriteTheaters(Iterable<Theater> theaters) => _saveTheaters(_favoriteTheatersKey, theaters);
  static List<Theater> readFavoriteTheaters() => _readTheaters(_favoriteTheatersKey);

  /// Not async on purpose: the write is sent right away, so successive saves are written in call order.
  static Future<void> _saveTheaters(String key, Iterable<Theater> theaters) =>
    _storage.setString(key, json.encode(theaters.map((theater) => theater.toJson()).toList()));

  static List<Theater> _readTheaters(String key) {
    // Read
    final theatersString = _storage.getString(key);
    if (isStringNullOrEmpty(theatersString)) return [];

    // Decode
    final List theatersJson;
    try {
      theatersJson = json.decode(theatersString!);
    } catch(e, s) {
      reportError(e, s);
      return [];
    }

    // Convert to Theater (a corrupted entry is skipped, without losing the others)
    final theaters = <Theater>[];
    for (final theaterJson in theatersJson) {
      try {
        theaters.add(Theater.fromJson(theaterJson));
      } catch(e, s) {
        reportError(e, s);
      }
    }
    return theaters;
  }

  /// TEMP Convert theaters stored in the v3.0.0 format: lists of ids ('|' separated), with each theater data in its own `theater:<id>` key.
  /// Theaters data is kept as raw JSON, because [Theater.fromJson] can't be used before [AppService] is ready.
  static Future<void> _migrateTheatersStorage() async {
    const legacyListKeys = {'selectedTheaters': _selectedTheatersKey, 'favoriteTheaters': _favoriteTheatersKey};
    const legacyTheaterKeyPrefix = 'theater:';

    // Convert lists
    for (final MapEntry(key: legacyKey, value: key) in legacyListKeys.entries) {
      final ids = _storage.getString(legacyKey);
      if (ids == null) continue;

      final theatersJson = <Object?>[];
      for (final id in ids.split(_listSeparator)) {
        final theaterString = _storage.getString('$legacyTheaterKeyPrefix$id');
        if (isStringNullOrEmpty(theaterString)) continue;
        try {
          theatersJson.add(json.decode(theaterString!));
        } catch(e, s) {
          reportError(e, s);
        }
      }
      await _storage.setString(key, json.encode(theatersJson));
    }

    // Remove legacy keys, only once converted (if interrupted before, conversion is simply done again on next launch)
    for (final key in _storage.keys.where((key) => legacyListKeys.containsKey(key) || key.startsWith(legacyTheaterKeyPrefix))) {
      await _storage.remove(key);
    }
  }

  /// TEMP Whether the logos of theaters saved before logos existed have been fetched (see AppService.migrateTheaterLogos).
  static const _theaterLogosMigratedKey = 'theaterLogosMigrated';
  static bool get theaterLogosMigrated => _storage.getBool(_theaterLogosMigratedKey) ?? false;
  static Future<void> saveTheaterLogosMigrated() => _storage.setBool(_theaterLogosMigratedKey, true);
  //#endregion

  //#region Hidden movies
  static const _hiddenMoviesIdsKey = 'hiddenMoviesIds';
  static Future<void> saveHiddenMoviesIds(Iterable<String> moviesIds) => _storage.setString(_hiddenMoviesIdsKey, moviesIds.join(_listSeparator));
  static List<String> readHiddenMoviesIds() {
    final ids = _storage.getString(_hiddenMoviesIdsKey);
    return isStringNullOrEmpty(ids) ? [] : ids!.split(_listSeparator);    // An empty list is saved as '', that split() would read as ['']
  }
  //#endregion

  //#region Review
  // Dates are stored as milliseconds since epoch.

  /// When the app was first seen (date)
  static const _reviewFirstSeenAtKey = 'reviewFirstSeenAt';

  /// Number of positive action (int)
  static const _reviewActionCountKey = 'reviewActionCount';

  /// When a review was last requested, by the popup or a click on the banner (date)
  static const _reviewLastRequestAtKey = 'reviewLastRequestAt';

  /// When the banner was last dismissed with its cross (date)
  static const _reviewBannerDismissedAtKey = 'reviewBannerDismissedAt';

  /// When the banner was last clicked (date)
  static const _reviewBannerClickedAtKey = 'reviewBannerClickedAt';

  static DateTime? get reviewFirstSeenAt => _readDateTime(_reviewFirstSeenAtKey);
  static Future<void> saveReviewFirstSeenAt(DateTime value) => _saveDateTime(_reviewFirstSeenAtKey, value);

  static int get reviewActionCount => _storage.getInt(_reviewActionCountKey) ?? 0;
  static Future<void> saveReviewActionCount(int value) => _storage.setInt(_reviewActionCountKey, value);

  static DateTime? get reviewLastRequestAt => _readDateTime(_reviewLastRequestAtKey);
  static Future<void> saveReviewLastRequestAt(DateTime value) => _saveDateTime(_reviewLastRequestAtKey, value);

  static DateTime? get reviewBannerDismissedAt => _readDateTime(_reviewBannerDismissedAtKey);
  static Future<void> saveReviewBannerDismissedAt(DateTime value) => _saveDateTime(_reviewBannerDismissedAtKey, value);

  static DateTime? get reviewBannerClickedAt => _readDateTime(_reviewBannerClickedAtKey);
  static Future<void> saveReviewBannerClickedAt(DateTime value) => _saveDateTime(_reviewBannerClickedAtKey, value);

  static DateTime? _readDateTime(String key) {
    final millis = _storage.getInt(key);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  static Future<void> _saveDateTime(String key, DateTime value) => _storage.setInt(key, value.millisecondsSinceEpoch);
  //#endregion
}