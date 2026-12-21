import 'dart:async';

import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/services/analytics_service.dart';
import 'package:cinetime/services/api_client.dart';
import 'package:cinetime/services/cache_policies.dart';
import 'package:cinetime/services/storage_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/models/_models.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/widgets/_widgets.dart';
import 'package:cinetime/widgets/dialogs/showtime_dialog.dart';
import 'package:cinetime/widgets/error_widget.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fetcher/fetcher_bloc.dart';
import 'package:timeago/timeago.dart' as timeago;

import '_pages.dart';

class MoviesPage extends StatefulWidget {
  const MoviesPage();

  @override
  State<MoviesPage> createState() => _MoviesPageState();
}

class _MoviesPageState extends State<MoviesPage> with BlocProvider<MoviesPage, MoviesPageBloc> {
  @override
  initBloc() => MoviesPageBloc();

  @override
  Widget build(BuildContext context) {
    return DataStreamBuilder<bool>(
      stream: bloc.isSearchVisible,
      builder: (context, isSearchVisible) {
        return PopScope(
          canPop: !isSearchVisible,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _cancelSearch();
          },
          child: ClearFocusBackground(
            child: Scaffold(    // Needed for themed background color & for FetchBuilder error widget display
              body: FetchBuilderWithParameter<FetchMode, MoviesShowTimes>(
                controller: bloc.fetchController,
                fetchAtInit: false,
                task: bloc.fetch,
                initBuilder: (context) => const _LoadingView(),    // Same as while fetching, to avoid an empty first frame
                config: FetcherConfig(
                  fetchingBuilder: (context) => const _LoadingView(),
                  fetchErrorBuilder: (context, errorData) => CtErrorWidget.fromFetch(errorData, extra: _buildErrorExtra()),
                ),
                builder: (context, moviesShowtimesData) {
                  return DataStreamBuilder<_FilterSortData>(
                    stream: bloc.filterSortData,
                    builder: (context, filterSortData) {
                      final dayFilter = filterSortData.dayFilter;
                      final fromTime = filterSortData.fromTime;
                      final statusBanner = moviesShowtimesData.isIncomplete ? _StatusBanner(moviesShowtimesData) : null;
                      return Scaffold(
                        appBar: PreferredSize(
                          preferredSize: Size.fromHeight(kToolbarHeight + (statusBanner?.preferredSize.height ?? 0)),
                          child: () {
                            // Normal AppBar
                            if (!isSearchVisible) {
                              return AppBar(
                                bottom: statusBanner,
                                flexibleSpace: SafeArea(
                                  bottom: false,
                                  child: Align(   // flexibleSpace spans the whole app bar (bottom included): keep content in the toolbar area
                                    alignment: Alignment.topCenter,
                                    child: SizedBox(
                                      height: kToolbarHeight,
                                      child: Theme(
                                        data: Theme.of(context).copyWith(
                                          iconTheme: IconThemeData(color: context.colorScheme.onPrimary),
                                        ),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            // Theater info & period + edit icon
                                            Expanded(
                                              child: InkWell(
                                                onTap: _goToTheatersPage,
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 16),    // Mimic default AppBar spacing
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Column(
                                                          mainAxisAlignment: MainAxisAlignment.center,
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            // Theater info
                                                            () {
                                                              final theaters = moviesShowtimesData.theaters;
                                                              final theatersCount = theaters.length;
                                                              return Text(
                                                                switch(theatersCount) {
                                                                  0 => 'Aucun cinéma sélectionné',
                                                                  1 => 'Films pour ${theaters.first.name}',
                                                                  _ => 'Films dans $theatersCount cinémas',
                                                                },
                                                                style: context.textTheme.bodyMedium?.copyWith(color: context.colorScheme.onPrimary),
                                                                overflow: TextOverflow.ellipsis,
                                                                maxLines: 1,
                                                              );
                                                            } (),

                                                            // Period
                                                            AppResources.spacerTiny,
                                                            Text(
                                                              () {
                                                                final dayPart = dayFilter != null ? 'Le ${dayFilter.toDayString()}' : moviesShowtimesData.periodDisplay;
                                                                final timePart = fromTime != null ? ' à partir de ${fromTime.toHourMinuteString()}' : '';
                                                                return '$dayPart$timePart';
                                                              } (),
                                                              style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onPrimary.withValues(alpha: 0.8)),
                                                            ),
                                                          ],
                                                        ),
                                                      ),

                                                      // Edit icon (visual only, same tap zone/action as the rest of this area)
                                                      AppResources.spacerTiny,
                                                      const Icon(Icons.edit),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),

                                            // Actions
                                            IconButton(
                                              icon: const Icon(Icons.search),
                                              onPressed: () => bloc.isSearchVisible.add(true),
                                            ),
                                            _SortButton(
                                              sortValue: filterSortData.sortType,
                                              onSortChanged: bloc.onSortChanged,
                                              dayFilterValue: dayFilter,
                                              dayFilterFrom: moviesShowtimesData.fetchedFrom.toDate,
                                              dayFilterTo: moviesShowtimesData.fetchedTo.toDate,
                                              daysWithShow: moviesShowtimesData.daysWithShow,
                                              onDayFilterChanged: bloc.onDayFilterChanged,
                                              fromTime: fromTime,
                                              onFromTimePressed: () async {
                                                final value = await showTimePicker(
                                                  context: context,
                                                  initialTime: fromTime ?? TimeOfDay.now(),
                                                );
                                                if (value == null) return;
                                                bloc.onFromTimeChanged(value);
                                              },
                                              showHiddenMovies: filterSortData.showHiddenMovies,
                                              onShowHiddenMoviesChanged: bloc.onShowHiddenMoviesChanged,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }

                            // Search bar
                            else {
                              return AppBar(
                                bottom: statusBanner,
                                title: TextField(
                                  controller: bloc.searchController,
                                  decoration: InputDecoration(
                                    hintText: 'Filtrer par titre, acteurs, ...',
                                    prefixIcon: IconButton(
                                      icon: const Icon(Icons.arrow_back),
                                      onPressed: _cancelSearch,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: bloc.searchController.clear,
                                    ),
                                  ),
                                  autofocus: true,
                                  style: context.textTheme.titleMedium?.copyWith(color: context.colorScheme.onPrimary),
                                  textInputAction: TextInputAction.search,
                                ),
                              );
                            }
                          } (),
                        ),
                        body: Column(
                          children: [
                            // Content
                            // Refresh indicator is above the list, which is recreated on data refresh: it must survive it.
                            Expanded(
                              child: RefreshIndicator(
                                key: bloc.refreshIndicatorKey,
                                onRefresh: bloc.pullToRefresh,
                                child: () {
                                  if (moviesShowtimesData.moviesShowTimes.isEmpty)
                                    return const FillRemainsScrollView(   // Scrollable, so it can be pulled to refresh
                                      physics: AlwaysScrollableScrollPhysics(),
                                      child: IconMessage(
                                        icon: Icons.theaters,
                                        message: 'Aucune séance',
                                      ),
                                    );

                                  return DataStreamBuilder<UnmodifiableSetView<String>>(
                                    stream: AppService.instance.hiddenMoviesIds,
                                    builder: (context, hiddenMoviesIds) {
                                      return _FilteredMovieListView(
                                        key: ObjectKey(moviesShowtimesData),    // Force complete rebuild on data refresh
                                        moviesShowTimes: moviesShowtimesData.moviesShowTimes,
                                        showTheaterName: moviesShowtimesData.theaters.length > 1,
                                        filterSort: filterSortData,
                                        hiddenMoviesIds: hiddenMoviesIds,
                                      );
                                    },
                                  );
                                } (),
                              ),
                            ),

                            // Bottom data
                            if (moviesShowtimesData.ghostShowTimes.isNotEmpty)
                              _GhostShowtimesCard(moviesShowtimesData.ghostShowTimes),

                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  /// Explains that the failure concerns the selected theaters, and offers a way out when none can be loaded.
  Widget _buildErrorExtra() {
    final theatersCount = bloc._theaters.length;
    final lightGrey = AppResources.colorLightGrey;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Impossible de charger les séances de ${theatersCount == 1 ? 'votre cinéma' : 'vos $theatersCount cinémas'}.\nVous pouvez aussi modifier vos cinémas actifs.',
          textAlign: TextAlign.center,
          style: context.textTheme.bodyMedium?.copyWith(color: lightGrey),
        ),
        AppResources.spacerSmall,
        OutlinedButton.icon(
          onPressed: _goToTheatersPage,
          icon: const Icon(Icons.edit),
          label: const Text('Modifier mes cinémas'),
          style: OutlinedButton.styleFrom(
            foregroundColor: lightGrey,
            side: BorderSide(color: lightGrey.withValues(alpha: 0.5)),
          ),
        ),
      ],
    );
  }

  Future<void> _goToTheatersPage() async {
    // Go to TheatersPage
    await navigateTo(context, (_) => const TheatersPage(), returnAfterPageTransition: false);

    // Update UI
    bloc.refresh(userAsked: true);
  }

  void _cancelSearch() {
    bloc.isSearchVisible.add(false);
    bloc.searchController.clear();
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({
    required this.sortValue,
    required this.onSortChanged,
    required this.dayFilterValue,
    required this.dayFilterFrom,
    required this.dayFilterTo,
    required this.daysWithShow,
    required this.onDayFilterChanged,
    required this.fromTime,
    required this.onFromTimePressed,
    required this.showHiddenMovies,
    required this.onShowHiddenMoviesChanged,
  });

  /// Current sort value
  final MovieSortType sortValue;

  /// Called when sort method is tapped
  final ValueChanged<MovieSortType> onSortChanged;


  /// Current day filter value
  final Date? dayFilterValue;

  /// Date from which to display day filters
  final Date dayFilterFrom;

  /// Date to which to display day filters, excluded
  final Date dayFilterTo;

  /// Days where at least one show exists
  final Set<Date> daysWithShow;

  /// Called when day filter is tapped
  /// Pass a null value when tap on the current selection (for unselect behavior)
  final ValueChanged<Date?> onDayFilterChanged;

  final TimeOfDay? fromTime;
  final VoidCallback onFromTimePressed;

  final bool showHiddenMovies;
  final ValueChanged<bool> onShowHiddenMoviesChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      icon: const Icon(Icons.filter_list),
      tooltip: 'Filtrer / trier',
      onSelected: (value) {
        if (value is MovieSortType) {
          // Ignore if same value
          if (value != sortValue) onSortChanged(value);
        } else if (value is Date) {
          // Unselected date if selected value is tapped
          onDayFilterChanged(value == dayFilterValue ? null : value);
        } else if (value is TimeOfDay) {
          onFromTimePressed();
        }else if (value is bool) {
          onShowHiddenMoviesChanged(!value);
        } else {
          throw UnimplementedError('Unhandled type');
        }
      },
      itemBuilder: (context) {
        final textStyle = context.textTheme.titleMedium;     // Popup items only use [labelTextStyle] on Material 3 (not [textStyle])
        WidgetStateProperty<TextStyle?> buildLabelStyle(bool isSelected, {Color? color}) {
          return WidgetStatePropertyAll(textStyle?.copyWith(color: isSelected ? context.colorScheme.primary : color));
        }

        return [
          // Sort
          ...MovieSortType.values.map((value) {
            return PopupMenuItem<MovieSortType>(
              value: value,
              labelTextStyle: buildLabelStyle(value == sortValue),
              child: Text(value.label),
            );
          }),

          // Day filter
          const PopupMenuDivider(),
          ...() {
            final days = <Date>[];
            var day = dayFilterFrom;
            while (day.isBefore(dayFilterTo)) {
              days.add(day);
              day = day.addDays(1);
            }

            return days.map((day) {
              return PopupMenuItem<Date>(
                value: day,
                labelTextStyle: buildLabelStyle(day == dayFilterValue, color: daysWithShow.contains(day) ? null : textStyle?.color?.withValues(alpha: 0.5)),
                child: Text(day.toDayString().capitalized),
              );
            });
          } (),

          // Hour filter
          const PopupMenuDivider(),
          PopupMenuItem<TimeOfDay>(
            value: TimeOfDay(hour: 0, minute: 0),   // Dummy time, just to have a value of correct type for action handling
            labelTextStyle: buildLabelStyle(fromTime != null),
            child: Text('À partir de ${fromTime != null ? fromTime!.toHourMinuteString() : '...'}'),
          ),

          // Hidden movies
          if (AppService.instance.hiddenMoviesIds.value.isNotEmpty)...[
            const PopupMenuDivider(),
            PopupMenuItem<bool>(
              value: showHiddenMovies,
              labelTextStyle: buildLabelStyle(showHiddenMovies),
              child: const Text('Incl. films cachés'),
            ),

          ]
        ];
      },
    );
  }
}

/// Shown under the app bar when some showtimes couldn't be updated: missing (unavailable theaters), or outdated (fallback, e.g. offline).
/// One line per case.
class _StatusBanner extends StatelessWidget implements PreferredSizeWidget {
  _StatusBanner(MoviesShowTimes data) : _lines = [
    if (data.unavailableTheaters.isNotEmpty)
      if (data.unavailableTheaters.length == 1)
        (Icons.warning_amber_rounded, 'Séances indisponibles · ${data.unavailableTheaters.first.name}', data.unavailableTheaters.first.name)    // The name may be truncated: the tooltip shows it entirely
      else
        (Icons.warning_amber_rounded, 'Séances indisponibles · ${data.unavailableTheaters.length} cinémas', data.unavailableTheaters.map((t) => t.name).join('\n')),
    if (data.isFallback)
      (Icons.cloud_off, "Mise à jour impossible · horaires d'${timeago.format(data.updatedAt)}", null),
  ];

  /// Icon, text, and optional details shown in a tooltip on tap
  final List<(IconData, String, String?)> _lines;

  static const _lineHeight = 24.0;

  @override
  Size get preferredSize => Size.fromHeight(_lineHeight * _lines.length);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (icon, text, details) in _lines)
          SizedBox(
            height: _lineHeight,
            child: _withDetails(
              details,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),    // Mimic default AppBar spacing
                child: Row(
                  children: [
                    Icon(icon, size: 16, color: Colors.amber),
                    AppResources.spacerTiny,
                    Expanded(
                      child: Text(
                        text,
                        style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (details != null) ...[
                      AppResources.spacerTiny,
                      Icon(Icons.info_outline, size: 16, color: context.colorScheme.onPrimary),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _withDetails(String? details, Widget child) {
    if (details == null) return child;
    return Tooltip(
      message: details,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 5),
      child: child,
    );
  }
}

/// Shown while the list is loading: the app logo above the usual loader.
class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Same look as the native splash screen: the app logo on a red background
          Container(
            width: 96,
            height: 96,
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppResources.colorSplash,
            ),
            child: Image.asset('assets/logo.png'),
          ),
          AppResources.spacerHuge,
          DefaultFetcherConfig.of(context).fetchingBuilder?.call(context) ?? const SizedBox(),
        ],
      ),
    );
  }
}

class _FilteredMovieListView extends StatefulWidget {
  const _FilteredMovieListView({
    super.key,
    required this.moviesShowTimes,
    required this.showTheaterName,
    required this.filterSort,
    required this.hiddenMoviesIds,
  });

  final List<MovieShowTimes> moviesShowTimes;
  final bool showTheaterName;
  final _FilterSortData filterSort;
  final UnmodifiableSetView<String> hiddenMoviesIds;

  @override
  _FilteredMovieListViewState createState() => _FilteredMovieListViewState();
}

class _FilteredMovieListViewState extends State<_FilteredMovieListView> {
  List<MovieShowTimes> filteredMoviesShowTimes = [];

  @override
  void initState() {
    super.initState();
    applyFilter();
    applySort();
  }

  void applySort() => filteredMoviesShowTimes.sort((mst1, mst2) => mst1.compareTo(mst2, widget.filterSort.sortType));

  void applyFilter() {
    filteredMoviesShowTimes = () {
      // Get filter values
      final textFilter = widget.filterSort.textFilter;
      final dayFilter = widget.filterSort.dayFilter;
      final fromTime = widget.filterSort.fromTime;
      final showHiddenMovies = widget.filterSort.showHiddenMovies;

      // Skip filtering if no filter is applied
      if (textFilter.isEmpty && dayFilter == null && fromTime == null && (showHiddenMovies || widget.hiddenMoviesIds.isEmpty)) return widget.moviesShowTimes;

      // Apply filter
      return widget.moviesShowTimes.where((mst) {
        return (textFilter.isEmpty || mst.movie.matchSearch(textFilter))
            && ((fromTime == null && dayFilter == null) || mst.theatersShowTimes.any((tst) => tst.showTimes.any((st) {
              final showDate = st.dateTime;
              final matchesDay = dayFilter == null || showDate.isAtSameDayAs(dayFilter);
              final matchesTime = fromTime == null || TimeOfDay.fromDateTime(showDate).isAfter(fromTime);
              return matchesDay && matchesTime;
            })))
            && (showHiddenMovies || !widget.hiddenMoviesIds.contains(mst.movie.id.id));
      }).toList(growable: false);
    } ();
  }

  @override
  void didUpdateWidget(covariant _FilteredMovieListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filterSort.dayFilter != oldWidget.filterSort.dayFilter ||
        widget.filterSort.textFilter != oldWidget.filterSort.textFilter ||
        widget.filterSort.fromTime != oldWidget.filterSort.fromTime ||
        widget.filterSort.showHiddenMovies != oldWidget.filterSort.showHiddenMovies ||
        (!widget.filterSort.showHiddenMovies && widget.hiddenMoviesIds != oldWidget.hiddenMoviesIds)) {
      applyFilter();
      applySort();
    }
    if (widget.filterSort.sortType != oldWidget.filterSort.sortType) {
      applySort();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Always scrollable, so it can be pulled to refresh
    if (filteredMoviesShowTimes.isEmpty)
      return FillRemainsScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: FullPageMessage.noResult,
      );

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppResources.paddingCardList,
      itemCount: filteredMoviesShowTimes.length,
      itemExtent: context.scaleWithText(100),
      itemBuilder: (context, index) {
        return MovieCard(
          key: ObjectKey(filteredMoviesShowTimes[index]),
          moviesShowTimes: filteredMoviesShowTimes,
          movieIndex: index,
          showTheaterName: widget.showTheaterName,
          preferredRatingType: widget.filterSort.sortType.preferredRatingType,
        );
      },
    );
  }
}

class _GhostShowtimesCard extends StatelessWidget {
  const _GhostShowtimesCard(this.ghostShowTimes);

  final List<TheaterShowTimes> ghostShowTimes;

  @override
  Widget build(BuildContext context) {
    final textStyle = context.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tooltip(
            message: 'Certaines séances ne sont pas affichées par manque de données sur le film.\nVous pouvez toujours cliquer sur une séance pour accéder à ses informations.',
            triggerMode: TooltipTriggerMode.tap,
            showDuration: const Duration(seconds: 5),
            child: Row(
              children: [
                Text(
                  'Séances sans données ',
                  style: textStyle,
                ),
                const Icon(
                  Icons.info_outline,
                  size: 16,
                ),
              ],
            ),
          ),
          AppResources.spacerTiny,
          ...ghostShowTimes.map((theaterShowTimes) {
            return Row(
              children: [
                Text(
                  '${theaterShowTimes.theater.name} : ',
                  style: textStyle,
                ),
                Expanded(
                  child: RichText(
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: textStyle,
                      children: theaterShowTimes.showTimes.map((showtime) {
                        return TextSpan(
                          text: AppResources.formatterDateTime.format(showtime.dateTime),
                          recognizer: TapGestureRecognizer()..onTap = () => ShowtimeDialog.open(
                            context: context,
                            theater: theaterShowTimes.theater,
                            showtime: showtime,
                          ),
                        );
                      }).toList()..insertBetween(const TextSpan(text: ', ')),
                    ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }
}


class MoviesPageBloc with Disposable {
  MoviesPageBloc() {
    // Initial fetch, after widget is initialised
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());

    // Automatic refresh
    _lifecycleListener = AppLifecycleListener(onResume: _onResume);
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(_onConnectivityChanged);

    // Listen for search changes
    searchController.addListener(() => filterSortData.add(filterSortData.value.copyWith(textFilter: searchController.text)));

    // Analytics
    isSearchVisible.listen((value) {
      if (value) {
        AnalyticsService.countEvent('filter_movies');
      }
    });
  }

  UnmodifiableSetView<Theater> _theaters = const UnmodifiableSetView.empty();
  final fetchController = FetchBuilderWithParameterController<FetchMode, MoviesShowTimes>();
  final refreshIndicatorKey = GlobalKey<RefreshIndicatorState>();
  late final AppLifecycleListener _lifecycleListener;
  late final StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;

  final isSearchVisible = DataStream(false);
  final searchController = TextEditingController();
  late final filterSortData = DataStream<_FilterSortData>(_FilterSortData(sortType: StorageService.movieSorting ?? MovieSortType.usersRating));

  /// Last fetched data
  MoviesShowTimes? _data;

  Future<MoviesShowTimes> fetch(FetchMode? mode) async {
    mode ??= FetchMode.normal;

    // Fetch data
    final moviesShowTimes = _data = await AppService.api.getMoviesList(_theaters.toList(growable: false)..sort(), mode: mode);

    // Analytics
    AnalyticsService.countEvent('movie_list_displayed', {
      'resultCount': moviesShowTimes.moviesShowTimes.length,
      'theaterCount': _theaters.length,
      'theatersId': _theaters.toIdListString(),
      'mode': mode.name,
    });

    // Return data
    return moviesShowTimes;
  }

  /// Refresh data while keeping it displayed. Called by the refresh indicator (pulled by the user, or shown automatically).
  /// Errors are displayed as a message, over the current data.
  Future<void> pullToRefresh() => fetchController.refresh(param: FetchMode.pullToRefresh, clearDataFirst: false, errorDisplayMode: FetchErrorDisplayMode.onDisplay);

  /// Refresh data automatically, showing the refresh indicator.
  /// Does nothing if a refresh is already running, or if data isn't displayed (loading or error).
  void _autoRefresh() => refreshIndicatorKey.currentState?.show();

  void _onResume() {
    final data = _data;
    if (data == null) return;

    // Retry when data couldn't be updated last time, otherwise wait for it to be outdated
    if (data.isIncomplete || DateTime.now().difference(data.updatedAt) >= CachePolicies.showtimes.freshFor) _autoRefresh();
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    // Retry when data couldn't be updated last time and network is back
    if (_data?.isIncomplete == true && !results.contains(ConnectivityResult.none)) _autoRefresh();
  }

  void refresh({bool userAsked = false}) {
    // Compare new list with current one
    if (AppService.instance.selectedTheaters.value.isEqualTo(_theaters))
      return;

    // Analytics
    if (userAsked)
      AnalyticsService.countEvent('theater_selected', {
        'count': AppService.instance.selectedTheaters.value.length - _theaters.length,
      });

    // Keep a reference to the current selection (immutable), to compare it with the next one and avoid unnecessary refresh
    // TODO we could use the Stream to avoid manual refresh calling (it should refresh automatically when data changes. Check it only rebuild page when pop, and not when on upper page)
    _theaters = AppService.instance.selectedTheaters.value;

    // Refresh data
    fetchController.refresh(param: FetchMode.normal, clearDataFirst: true);
  }

  void onSortChanged(MovieSortType value) {
    filterSortData.add(filterSortData.value.copyWith(sortType: value));
    StorageService.saveMovieSorting(value);   // No need to await
    AnalyticsService.countEvent('sort_order', {
      'theatersId': _theaters.toIdListString(),
      'theaterCount': _theaters.length,
      'sortType': value.name,
    });
  }

  void onDayFilterChanged(Date? value) => filterSortData.add(filterSortData.value.copyWith(dayFilter: () => value));

  void onFromTimeChanged(TimeOfDay? value) => filterSortData.add(filterSortData.value.copyWith(fromTime: value));

  void onShowHiddenMoviesChanged(bool value) => filterSortData.add(filterSortData.value.copyWith(showHiddenMovies: value));

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _connectivitySubscription.cancel();
    isSearchVisible.close();
    searchController.dispose();
    filterSortData.close();
    super.dispose();
  }
}

class _FilterSortData {
  const _FilterSortData({
    required this.sortType,
    this.dayFilter,
    this.textFilter = '',
    this.fromTime,
    this.showHiddenMovies = false,
  });

  final MovieSortType sortType;
  final Date? dayFilter;
  final String textFilter;
  final TimeOfDay? fromTime;
  final bool showHiddenMovies;

  _FilterSortData copyWith({
    MovieSortType? sortType,
    ValueGetter<Date?>? dayFilter,
    String? textFilter,
    TimeOfDay? fromTime,
    bool? showHiddenMovies,
  }) => _FilterSortData(
    sortType: sortType ?? this.sortType,
    dayFilter: dayFilter != null ? dayFilter() : this.dayFilter,      // ValueGetter needed to properly handle null values
    textFilter: textFilter ?? this.textFilter,
    fromTime: fromTime ?? this.fromTime,
    showHiddenMovies: showHiddenMovies ?? this.showHiddenMovies,
  );
}
