import 'dart:collection';
import 'dart:math';

import 'package:cinetime/models/_models.dart';
import 'package:cinetime/pages/_pages.dart';
import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/services/analytics_service.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/services/storage_service.dart';
import 'package:cinetime/widgets/_widgets.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/widgets/dialogs/showtime_dialog.dart';
import 'package:fetcher/fetcher_bloc.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:linked_scroll_controller/linked_scroll_controller.dart';
import 'package:url_launcher/url_launcher_string.dart';

const _contentPadding = 16.0;
const _posterHeight = 100.0;
const _posterWidth = _posterHeight * HeroPoster.aspectRatio;
const _badgeOverlap = 15.0;   // Max overlap of the badge on the poster (half of it), and height reserved under the poster
const _badgeGap = 8.0;        // Max gap between the poster and the badge

class MoviePage extends StatelessWidget {
  MoviePage(this.moviesShowTimes, this.initialIndex);

  final List<MovieShowTimes> moviesShowTimes;
  final int initialIndex;

  late final _pageController = PageController(initialPage: initialIndex);

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _pageController,
      itemCount: moviesShowTimes.length,
      itemBuilder: (context, index) => _MoviePageContent(moviesShowTimes[index]),
    );
  }
}

class _MoviePageContent extends StatefulWidget {
  const _MoviePageContent(this.movieShowTimes);

  final MovieShowTimes movieShowTimes;

  @override
  State<_MoviePageContent> createState() => _MoviePageContentState();
}

class _MoviePageContentState extends State<_MoviePageContent> with BlocProvider<_MoviePageContent, MoviePageBloc> {
  @override
  initBloc() => MoviePageBloc(widget.movieShowTimes);

  @override
  Widget build(BuildContext context) {
    const double overlapContentHeight = 50;

    final movie = widget.movieShowTimes.movie;
    final poster = movie.poster;

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          ScalingHeader(
            backgroundColor: context.colorScheme.primary,
            title: Text(movie.title),
            actions: [
              _MovieVisibilityToggleButton(widget.movieShowTimes.movie),
            ],
            flexibleSpace: CtCachedImage(
              path: poster,
              placeHolderBackground: true,
              onPressed: _openPoster,
              isThumbnail: false,
              dimmed: true,
            ),
            overlapContentHeight: overlapContentHeight,
            overlapContentRadius: overlapContentHeight / 2,
            overlapContentBackgroundColor: AppResources.colorDarkRed,
            overlapContent: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  FetchBuilder<ApiId?>.snapshot(    // Keep the (disabled) button displayed while loading or on error
                    task: () => movie.trailerId ?? bloc.getMovieInfo().then((info) => info.trailerId),
                    snapshotBuilder: (context, snapshot) {
                      final trailerId = snapshot.data;
                      return AnimatedSwitcher(
                        duration: AppResources.durationAnimationMedium,
                        child: _TextIconButton(
                          key: ObjectKey(snapshot),
                          icon: Icons.ondemand_video_outlined,
                          label: 'Bande annonce',
                          onPressed: trailerId != null ? () => _openTrailer(trailerId) : null,
                        ),
                      );
                    },
                  ),
                  _TextIconButton(
                    icon: Icons.open_in_new,
                    label: 'Fiche',
                    onPressed: _openMovieDataSheetWebPage,
                  ),
                ],
              ),
            ),
          ),
          SliverSafeArea(
            top: false,
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[

                  // Movie info
                  Padding(
                    padding: const EdgeInsets.all(_contentPadding).copyWith(bottom: 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[

                        // Movie info
                        // (the Stack is as big as the Row, so the age badge can adapt to the info height)
                        Stack(
                          children: <Widget>[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[

                                // Poster
                                if (poster != null)...[
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: _badgeOverlap),    // Always reserve the min badge space, to avoid a jump once the info are loaded
                                    child: SizedBox(
                                      width: _posterWidth,
                                      height: _posterHeight,
                                      child: GestureDetector(
                                        onTap: _openPoster,
                                        child: HeroPoster(
                                          heroTag: movie.id,
                                          posterPath: poster,
                                          borderRadius: AppResources.borderRadiusTiny,
                                        ),
                                      ),
                                    ),
                                  ),
                                  AppResources.spacerMedium,
                                ],

                                // Info
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Text(
                                        movie.title,
                                        style: context.textTheme.titleLarge,
                                      ),
                                      // Genres
                                      FetchBuilder<String?>(
                                        task: () => movie.genres ?? bloc.getMovieInfo().then((info) => info.genres),
                                        config: FetcherConfig.silent(fadeSize: true),
                                        builder: (context, genres) {
                                          if (genres == null) return const SizedBox(height: 0);
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 2),
                                            child: Text(genres),
                                          );
                                        },
                                      ),
                                      if (movie.originalTitle != null)
                                        TextWithLabel(
                                          label: 'Original',
                                          text: movie.originalTitle!,
                                        ),
                                      if (movie.country != null)
                                        TextWithLabel(
                                          label: 'Pays',
                                          text: movie.country!,
                                        ),
                                      if (movie.directors != null)
                                        TextWithLabel(
                                          label: 'De',
                                          text: movie.directors!,
                                        ),
                                      if (movie.actors != null)
                                        TextWithLabel(
                                          label: 'Avec',
                                          text: movie.actors!,
                                        ),
                                      if (movie.languages != null)
                                        TextWithLabel(
                                          label: 'Langues',
                                          text: movie.languages!,
                                        ),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: <Widget>[
                                          FetchBuilder<DateTime?>(
                                            task: () => movie.releaseDate ?? bloc.getMovieInfo().then((info) => info.releaseDate),
                                            config: FetcherConfig.silent(fadeSize: true),
                                            builder: (context, releaseDate) {
                                              if (releaseDate == null) return const SizedBox(height: 0);
                                              return TextWithLabel(
                                                label: 'Sortie',
                                                text: releaseDate.toReleaseDateDisplay(),
                                              );
                                            },
                                          ),
                                          if (movie.durationDisplay != null)
                                            TextWithLabel(
                                              label: 'Durée',
                                              text: movie.durationDisplay!,
                                            ),
                                        ],
                                      ),
                                    ]..insertBetween(AppResources.spacerExtraTiny),
                                  ),
                                ),
                              ],
                            ),

                            // Age badge
                            // Top is clamped between the poster bottom - _badgeOverlap and the poster bottom + _badgeGap, and otherwise aligned with the bottom of the info.
                            // The positioned area goes from the max top to the bottom of the Row, and is at least as high as the badge thanks to the poster bottom padding.
                            if (poster != null)
                              Positioned(
                                left: 0,
                                width: _posterWidth,
                                top: _posterHeight - _badgeOverlap,
                                bottom: 0,
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxHeight: _badgeOverlap + _badgeGap + _AgeBadge.size),
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: _AgeBadge(
                                        fetchCertificate: () => bloc.getMovieInfo().then((info) => info.certificate),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                          ],
                        ),

                        // Rating
                        AppResources.spacerMedium,
                        FetchBuilder<double?>(
                          task: () => movie.pressRating ?? bloc.getMovieInfo().then((info) => info.pressRating),
                          config: FetcherConfig.silent(fadeSize: true),
                          builder: (context, pressRating) {
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: <Widget>[
                                if (movie.usersRating != null)
                                  _RatingWidget(
                                    icon: FontAwesomeIcons.users.data,
                                    rating: movie.usersRating!,
                                    tooltip: 'Spectateurs',
                                    iconSizeDelta: -3,
                                    onPressed: () => launchUrlString(movie.usersRatingUrl),
                                  ),
                                if (pressRating != null)
                                  _RatingWidget(
                                    icon: FontAwesomeIcons.newspaper.data,
                                    rating: pressRating,
                                    tooltip: 'Presse',
                                    onPressed: () => launchUrlString(movie.pressRatingUrl),
                                  ),
                              ],
                            );
                          },
                        ),

                        // Synopsis
                        AppResources.spacerMedium,
                        SynopsisWidget(
                          fetchMovieInfo: bloc.getMovieInfo,
                        ),

                      ],
                    ),
                  ),

                  // Show times
                  AppResources.spacerMedium,
                  DataStreamBuilder<ShowTimeFilter>(
                    stream: bloc.selectedFilter,
                    builder: (context, filter) {
                      return Material(
                        color: context.colorScheme.surfaceContainerLow,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[

                            // Header
                            Padding(
                              padding: const EdgeInsets.all(_contentPadding).copyWith(bottom: 0),
                              child: Row(
                                children: <Widget>[

                                  // Title
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        'Séances',
                                        style: context.textTheme.headlineSmall,
                                      ),
                                      AppResources.spacerExtraTiny,

                                      // Reserve the width of the longest label, so the filters don't move when the count changes
                                      MinSizeBy(
                                        minSizeWidget: Text(
                                          _getPartialShowTimesCountLabel(widget.movieShowTimes.showTimesCount),
                                          style: context.textTheme.bodySmall,
                                        ),
                                        child: Text(
                                          _getShowTimesCountLabel(filter),
                                          style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant),
                                        ),
                                      ),
                                    ],
                                  ),

                                  // Filters
                                  AppResources.spacerSmall,
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: IntrinsicWidth(
                                        child: _ShowTimeFilterSelector(
                                          movieShowTimes: widget.movieShowTimes,
                                          selected: filter,
                                          onChanged: bloc.selectFilter,
                                        ),
                                      ),
                                    ),
                                  ),

                                ],
                              ),
                            ),

                            // Content
                            AppResources.spacerLarge,
                            ...bloc.getFormattedShowTimes(filter).map((theaterShowTimes) {
                              return TheaterShowTimesWidget(
                                theaterName: theaterShowTimes.theater.name,
                                showTimes: theaterShowTimes.formattedShowTimes,
                                markSpecialShowTimes: widget.movieShowTimes.mixesTechnologies(filter),
                                scrollController:bloc.theaterShowTimesScrollControllers[theaterShowTimes.theater]!,
                                onShowtimePressed: (showtime) => ShowtimeDialog.open(
                                  context: context,
                                  movie: widget.movieShowTimes.movie,
                                  theater: theaterShowTimes.theater,
                                  showtime: showtime,
                                ),
                              );
                            }),

                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Examples: '36 séances sur 46', '46 séances', '1 séance'
  String _getShowTimesCountLabel(ShowTimeFilter filter) {
    final total = widget.movieShowTimes.showTimesCount;
    final filtered = widget.movieShowTimes.getFilteredShowTimesCount(filter);
    return filtered == total ? 'séance'.plural(total) : _getPartialShowTimesCountLabel(filtered);
  }

  String _getPartialShowTimesCountLabel(int filtered) => '${'séance'.plural(filtered)} sur ${widget.movieShowTimes.showTimesCount}';

  void _openPoster() => navigateTo(context, (_) => PosterPage(widget.movieShowTimes.movie.poster!));

  void _openTrailer(ApiId trailerId) {
    navigateTo(context, (_) => TrailerPage(trailerId));
    AnalyticsService.countEvent('trailer_displayed', {
      'movieTitle': widget.movieShowTimes.movie.title,
    });
  }

  void _openMovieDataSheetWebPage() {
    launchUrlString(widget.movieShowTimes.movie.movieUrl);
    AnalyticsService.countEvent('movie_datasheet_webpage_displayed', {
      'movieTitle': widget.movieShowTimes.movie.title,
    });
  }
}

/// Round badge showing the minimum age of a movie, with the details in a tooltip.
class _AgeBadge extends StatelessWidget {
  const _AgeBadge({required this.fetchCertificate});

  static const size = 30.0;
  static const _tapWidth = 48.0;    // Material min tap size (the height can't follow, as the badge sticks to the info bottom)
  static const _ringWidth = 2.0;
  static const _iconSize = 18.0;

  static const _colorGreenDark = Color(0xFF3B6D11);
  static const _colorGreenLight = Color(0xFF639922);
  static const _colorAmber = Color(0xFFBA7517);
  static const _colorRed = Color(0xFFA32D2D);
  static const _colorBlack = Color(0xFF1A1A1A);
  static const _colorBlackBorder = Color(0xFFE24B4A);

  final Future<Certificate?> Function() fetchCertificate;

  @override
  Widget build(BuildContext context) {
    return FetchBuilder<Certificate?>(
      task: fetchCertificate,
      config: FetcherConfig.silent(),
      builder: (context, certificate) {
        if (certificate == null) return const SizedBox.shrink();

        final rating = certificate.rating;
        final age = rating.age;
        final color = switch (rating) {
          AgeRating.all || AgeRating.kids => _colorGreenDark,
          AgeRating.age6 || AgeRating.age9 || AgeRating.age10 => _colorGreenLight,
          AgeRating.age12 || AgeRating.age14 => _colorAmber,
          AgeRating.age16 => _colorRed,
          AgeRating.age18 => _colorBlack,
        };
        const textStyle = TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold);

        return Tooltip(
          message: AppService.api.certificateToDisplayLines(certificate).join('\n'),
          triggerMode: TooltipTriggerMode.tap,
          showDuration: const Duration(seconds: 4),
          child: SizedBox(
            width: _tapWidth,
            height: size,
            child: Center(
              child: Container(
                width: size,
                height: size,
                padding: const EdgeInsets.all(_ringWidth),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).scaffoldBackgroundColor,    // Ring, to detach the badge from the poster
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: rating == AgeRating.age18 ? Border.all(color: _colorBlackBorder, width: _ringWidth) : null,
                  ),
                  child: Center(
                    child: age != null
                      ? Text(age.toString(), style: textStyle, textScaler: TextScaler.noScaling)
                      : Icon(rating == AgeRating.kids ? Icons.child_care : Icons.family_restroom, size: _iconSize, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TextIconButton extends StatelessWidget {
  const _TextIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? Colors.white38 : Colors.white,
        ),
        overlayColor: WidgetStateProperty.all(Colors.white24),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon),
          SizedBox(width: 8.0),
          Text(label),
        ],
      ),
    );
  }
}

class _RatingWidget extends StatelessWidget {
  const _RatingWidget({
    required this.icon,
    required this.rating,
    required this.tooltip,
    this.iconSizeDelta,
    this.onPressed,
  });

  final IconData icon;
  final double rating;
  final String tooltip;
  final double? iconSizeDelta;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 20 + (iconSizeDelta ?? 0)),
                AppResources.spacerSmall,
                StarRating(rating),
                AppResources.spacerSmall,
                Text(rating.toStringAsFixed(1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HeroPoster extends StatelessWidget {
  const HeroPoster({super.key, required this.heroTag, this.posterPath, required this.borderRadius});

  /// Width / height ratio of the poster box, shared by every screen showing it (so the [Hero] transition keeps the same shape)
  static const aspectRatio = 0.75;

  /// Must be unique per movie: different movies can share the same poster.
  final Object heroTag;
  final String? posterPath;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final child = CtCachedImage(
      path: posterPath,
      isThumbnail: true,
    );

    final staticContent = ClipRRect(
      borderRadius: borderRadius,
      child: child,
    );

    if (posterPath != null)
      return Hero(
        tag: heroTag,
        flightShuttleBuilder: (flightContext, animation, flightDirection, fromHeroContext, toHeroContext) {
          final from = ((fromHeroContext.widget as Hero).child as ClipRRect).borderRadius;
          final to = ((toHeroContext.widget as Hero).child as ClipRRect).borderRadius;
          return AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              return ClipRRect(
                borderRadius: flightDirection == HeroFlightDirection.push
                  ? Tween(begin: from, end: to).evaluate(animation)
                  : Tween(begin: to, end: from).evaluate(animation),
                child: child,
              );
            },
            child: child,
          );
        },
        child: staticContent,
      );

    return staticContent;
  }
}

class _MovieVisibilityToggleButton extends StatefulWidget {
  const _MovieVisibilityToggleButton(this.movie);

  final Movie movie;

  @override
  State<_MovieVisibilityToggleButton> createState() => _MovieVisibilityToggleButtonState();
}

class _MovieVisibilityToggleButtonState extends State<_MovieVisibilityToggleButton> {
  @override
  Widget build(BuildContext context) {
    final isHidden = AppService.instance.isMovieHidden(widget.movie);
    return IconButton(
      icon: Icon(
        isHidden ? Icons.visibility_off : Icons.visibility,
      ),
      tooltip: isHidden ? 'Afficher le film' : 'Masquer le film',
      onPressed: () => setState(() {
        // It's better a boolean value than a toggle, to avoid issues if users click too fast
        if (isHidden) {
          AppService.instance.unHideMovie(widget.movie);
        } else {
          AppService.instance.hideMovie(widget.movie);
        }
      }),
    );
  }
}

class SynopsisWidget extends StatelessWidget {
  static const collapsedHeight = 80.0;

  const SynopsisWidget({super.key, required this.fetchMovieInfo});

  final Future<MovieInfo> Function() fetchMovieInfo;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: collapsedHeight,
      ),
      child: FetchBuilder<MovieInfo>(
        task: fetchMovieInfo,
        config: FetcherConfig(
          isDense: true,
        ),
        builder: (context, info) {
          return ShowMoreText(
            text: info.synopsis ?? '\nAucun synopsis\n',
            collapsedHeight: collapsedHeight,
          );
        },
      ),
    );
  }
}

class _ShowTimeFilterSelector extends StatelessWidget {
  const _ShowTimeFilterSelector({required this.movieShowTimes, required this.selected, this.onChanged});

  final MovieShowTimes movieShowTimes;
  final ShowTimeFilter selected;
  final ValueChanged<ShowTimeFilter>? onChanged;

  static const allLabel = 'Tous';

  @override
  Widget build(BuildContext context) {
    final technologies = movieShowTimes.technologies;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[

        // Audio + subtitles
        _buildToggleRow(
          context,
          options: movieShowTimes.versions,
          selected: selected.version,
          labelOf: AppService.api.showTimeVersionToDisplayString,
          isAvailable: (version) => movieShowTimes.hasShowTimes(ShowTimeFilter(version: version, technology: selected.technology)),
          onSelected: (version) => onChanged?.call(ShowTimeFilter(version: version, technology: selected.technology)),
        ),

        // Technology
        if (technologies.any((technology) => technology != ShowTimeSpec.standardTechnologyLabel)) ...[
          AppResources.spacerTiny,
          _buildToggleRow(
            context,
            options: technologies,
            selected: selected.technology,
            labelOf: (technology) => technology,
            // Legend of the star shown on special showtimes
            isMarked: movieShowTimes.mixesTechnologies(selected) ? (technology) => technology != ShowTimeSpec.standardTechnologyLabel : null,
            isAvailable:(technology) => movieShowTimes.hasShowTimes(ShowTimeFilter(version: selected.version, technology: technology)),
            onSelected:(technology) => onChanged?.call(ShowTimeFilter(version: selected.version, technology: technology)),
          ),
        ],

      ],
    );
  }

  /// Row of [options], preceded by an "all" one (`null`) if there is a choice to make.
  /// Options that are not [isAvailable] are greyed out, but can still be selected.
  Widget _buildToggleRow<T extends Object>(
    BuildContext context, {
    required List<T> options,
    required T? selected,
    required String Function(T) labelOf,
    required bool Function(T) isAvailable,
    required ValueChanged<T?> onSelected,
    bool Function(T)? isMarked,
  }) {
    final values = <T?>[if (options.length > 1) null, ...options];
    final shownAsSelected = selected ?? options.singleOrNull;   // A single option is always the selected one

    return HorizontalScrollFade(
      backgroundColor: context.colorScheme.surfaceContainerLow,
      fadeWidth: 30,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ToggleButtons(
          isSelected: values.map((value) => value == shownAsSelected).toList(growable: false),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          constraints: const BoxConstraints(minHeight: 0, minWidth: 0),
          borderRadius: AppResources.borderRadiusTiny,
          onPressed: (index) {
            final value = values[index];
            if (value != shownAsSelected) onSelected(value);
          },
          children: values.map((value) {
            // The selected option is never greyed out, as it would look disabled
            final isGreyedOut = value != null && value != shownAsSelected && !isAvailable(value);
            final label = Text(
              value == null ? allLabel : labelOf(value),
              style: isGreyedOut ? TextStyle(color: context.colorScheme.onSurface.withValues(alpha: 0.38)) : null,
            );
            return Padding(
              padding: const EdgeInsets.all(5),
              child: value != null && (isMarked?.call(value) ?? false) ? SpecialMarker(isDimmed: isGreyedOut, child: label) : label,
            );
          }).toList(growable: false),
        ),
      ),
    );
  }
}

class TheaterShowTimesWidget extends StatelessWidget {
  const TheaterShowTimesWidget({
    super.key,
    required this.theaterName,
    required this.showTimes,
    required this.markSpecialShowTimes,
    required this.scrollController,
    this.onShowtimePressed,
  });

  final String theaterName;
  final List<DayShowTimes> showTimes;
  final bool markSpecialShowTimes;
  final ScrollController scrollController;
  final ValueChanged<ShowTime>? onShowtimePressed;

  @override
  Widget build(BuildContext context) {
    const horizontalPadding = EdgeInsets.symmetric(horizontal: _contentPadding);
    final padding = horizontalPadding + const EdgeInsets.symmetric(vertical: 10);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[

        // Theater name
        Padding(
          padding: horizontalPadding,
          child: Text(
            theaterName,
            style: context.textTheme.titleLarge,
          ),
        ),

        // Showtimes
        if (showTimes.every((dst) => dst.showTimes.isEmpty))
          Padding(
            padding: padding,
            child: Text('Aucune séance avec ces filtres', style: TextStyle(color: context.colorScheme.onSurface.withValues(alpha: 0.38))),
          )
        else
          () {
            // Compute width of a time text to be sure it's uniform, even if it's empty or smaller than the others
            final timeStyle = context.textTheme.bodyMedium;
            final textPainter = TextPainter(
              text: TextSpan(
                text: '22:22',
                style: timeStyle,
              ),
              textDirection: TextDirection.ltr,
              textScaler: MediaQuery.textScalerOf(context),   // Adapt to OS text scale
            )..layout();
            final textWidth = textPainter.size.width;

            // Build widget
            return HorizontalScrollFade(
              backgroundColor: context.colorScheme.surfaceContainerLow,
              fadeWidth: 50,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: scrollController,
                padding: padding,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,   // Ensure uniform height, some items may be empty
                    children: showTimes.mapIndexed<Widget>((index, dayShowTimes) {
                      return _DayShowTimes(
                        day: dayShowTimes.date,
                        showtimes: dayShowTimes.showTimes,
                        isEven: index.isEven,
                        width: textWidth,
                        timeStyle: timeStyle,
                        markSpecialShowTimes: markSpecialShowTimes,
                        onPressed: onShowtimePressed,
                      );
                    }).toList()..insertBetween(AppResources.spacerTiny),
                  ),
                ),
              ),
            );
          } (),
        AppResources.spacerSmall,
      ],
    );
  }
}

class _DayShowTimes extends StatelessWidget {
  const _DayShowTimes({
    required this.day,
    required this.showtimes,
    required this.isEven,
    required this.width,
    required this.markSpecialShowTimes,
    this.timeStyle,
    this.onPressed,
  });

  final Date day;
  final List<ShowTime?> showtimes;
  final bool isEven;
  final double width;
  final bool markSpecialShowTimes;
  final TextStyle? timeStyle;
  final ValueChanged<ShowTime>? onPressed;

  static const _margin = 6.0;

  @override
  Widget build(BuildContext context) {
    // Theme
    final headerForegroundColor = showtimes.isEmpty ? context.colorScheme.onSurface.withValues(alpha: 0.38) : null;

    // Build widget
    return Material(
      color: () {
        if (day == AppService.now.toDate) return context.colorScheme.primaryContainer;
        if (isEven) return Theme.of(context).scaffoldBackgroundColor;
        return context.colorScheme.surfaceContainerLow;
      } (),
      borderRadius: AppResources.borderRadiusCard,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: _margin),
        width: width + 2 * _margin,   // Ensure uniform width (may be empty or smaller than others). Horizontal margin is included, to be part of the times tap area.
        child: Column(
          children: [
            // Week day
            Text(
              AppResources.weekdayNames[day.weekday]!,
              style: context.textTheme.titleMedium?.copyWith(color: headerForegroundColor),
            ),

            // Day
            AppResources.spacerTiny,
            Text(
              day.day.toString(),
              style: context.textTheme.titleLarge?.copyWith(color: headerForegroundColor),
            ),

            // Times
            AppResources.spacerSmall,
            ...showtimes.map<Widget>((showtime) {
              final formattedShowtime = showtime?.dateTime.toTime.toString();
              final text = Text(
                formattedShowtime ?? '-',
                style: timeStyle,
              );

              // Fill the whole width, and use padding instead of spacers between times, to enlarge the tap area
              final cell = Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Center(
                  child: markSpecialShowTimes && showtime != null && showtime.spec.isSpecial ? SpecialMarker(child: text) : text,
                ),
              );
              if (showtime == null) return cell;
              return InkWell(
                onTap: onPressed != null ? () => onPressed!(showtime) : null,
                borderRadius: AppResources.borderRadiusTiny,
                child: cell,
              );
            }),

          ],
        ),
      ),
    );
  }
}

class MoviePageBloc with Disposable {
  MoviePageBloc(this.movieShowTimes) :
    selectedFilter = DataStream(_getInitialFilter(movieShowTimes)) {
    AnalyticsService.countEvent('movie_displayed', {
      'movieTitle': movieShowTimes.movie.title,
      'theaterCount': movieShowTimes.theatersShowTimes.length,
      'theatersId': movieShowTimes.theatersShowTimes.map((tst) => tst.theater).toIdListString(),
      'availableSpec': movieShowTimes.showTimesSpecOptions.map(AppService.api.showTimeSpecToDisplayString).join(','),
    });
  }

  /// Cache for [getMovieInfo]
  Future<MovieInfo>? _movieInfo;

  /// Single shared source of [MovieInfo] for this page, so every [FetchBuilder]-based widget
  /// that needs complementary movie info (rating fallback, info lines, synopsis, ...) can consume
  /// it independently while only ever triggering a single network request.
  /// Memoized in memory (a failed request isn't kept, so the next call retries).
  Future<MovieInfo> getMovieInfo() => _movieInfo ??= _fetchMovieInfo();

  Future<MovieInfo> _fetchMovieInfo() async {
    try {
      return await AppService.api.getMovieInfo(movieShowTimes.movie.id);
    } catch (e) {
      _movieInfo = null;   // Allow a retry to actually re-fetch instead of replaying the same rejected future
      rethrow;
    }
  }

  final MovieShowTimes movieShowTimes;

  final DataStream<ShowTimeFilter> selectedFilter;

  /// Last filters chosen by the user, adapted to what exists for this movie.
  static ShowTimeFilter _getInitialFilter(MovieShowTimes movieShowTimes) {
    final savedTechnology = StorageService.technologyFilter;
    final version = StorageService.versionFilter?.findClosest(movieShowTimes.versions);
    final technology = movieShowTimes.technologies.contains(savedTechnology) ? savedTechnology : null;

    // Both may exist for this movie, but never together: keep the version only, to not open on an empty list
    final filter = ShowTimeFilter(version: version, technology: technology);
    return movieShowTimes.hasShowTimes(filter) ? filter : ShowTimeFilter(version: version);
  }

  /// Apply [filter] chosen by the user, and remember it for the next movies.
  void selectFilter(ShowTimeFilter filter) {
    final previousFilter = selectedFilter.value;
    selectedFilter.add(filter);

    // A click changes a single filter. Don't save the other one: it may differ from the remembered one, if that one doesn't exist for this movie
    if (filter.version != previousFilter.version) StorageService.saveVersionFilter(filter.version);
    if (filter.technology != previousFilter.technology) StorageService.saveTechnologyFilter(filter.technology);

    final version = filter.version;
    AnalyticsService.countEvent('movie_spec_changed', {
      'version': version == null ? _ShowTimeFilterSelector.allLabel : AppService.api.showTimeVersionToDisplayString(version),
      'technology': filter.technology ?? _ShowTimeFilterSelector.allLabel,
      'availableSpec': movieShowTimes.showTimesSpecOptions.map(AppService.api.showTimeSpecToDisplayString).join(','),
    });
  }

  /// Simple cache for [getFormattedShowTimes]
  final _formattedShowTimes = <ShowTimeFilter, List<FormattedTheaterShowTimes>>{};

  /// List of [FormattedTheaterShowTimes] for this [filter].
  /// Memoized in memory per [filter].
  List<FormattedTheaterShowTimes> getFormattedShowTimes(ShowTimeFilter filter) {
    return _formattedShowTimes.putIfAbsent(filter, () {
      // Compute days with show
      final daysWithShow = SplayTreeSet<Date>();
      for (final theaterShowTimes in movieShowTimes.theatersShowTimes) {
        daysWithShow.addAll(theaterShowTimes.getFilteredDayWithShow(filter));
      }

      // Build list of FormattedTheaterShowTimes
      return movieShowTimes.theatersShowTimes.map((tst) {
        return FormattedTheaterShowTimes(tst.theater, tst.getFilteredShowTimes(filter), daysWithShow);
      }).toList(growable: false);
    });
  }

  final theaterShowTimesScrollControllerMaster = LinkedScrollControllerGroup();
  late final theaterShowTimesScrollControllers = () {
    final controllers = <Theater, ScrollController>{};
    for (final theaterShowTimes in movieShowTimes.theatersShowTimes) {
      controllers[theaterShowTimes.theater] = theaterShowTimesScrollControllerMaster.addAndGet();
    }
    return controllers;
  } ();

  @override
  void dispose() {
    selectedFilter.close();
    theaterShowTimesScrollControllers.values.forEach((c) => c.dispose());
    super.dispose();
  }
}

class FormattedTheaterShowTimes {
  FormattedTheaterShowTimes(this.theater, List<ShowTime> showTimes, Set<Date> datesWithShow) {
    formattedShowTimes = () {
      // Organise showtimes per day, then per time (several showtimes may share the same time, e.g. in different rooms)
      final showTimesMap = SplayTreeMap<Date, Map<Time, List<ShowTime>>>();

      // All different times, with the number of rows each one needs (max showtimes sharing this time on a same day)
      final rowCounts = SplayTreeMap<Time, int>();

      for (final showTime in showTimes) {
        final time = showTime.dateTime.toTime;
        final dayShowTimes = showTimesMap.putIfAbsent(showTime.dateTime.toDate, () => {});
        final sameTimeShowTimes = dayShowTimes.putIfAbsent(time, () => [])..add(showTime);
        rowCounts[time] = max(rowCounts[time] ?? 0, sameTimeShowTimes.length);
      }

      // Add remaining empty dates (without show), so that all theaters have the same dates for visual alignment
      for (final date in datesWithShow) {
        showTimesMap.putIfAbsent(date, () => {});
      }

      // Build the rows of each day, so that a given time is on the same rows for all days
      final days = <DayShowTimes>[];
      for (final MapEntry(key: date, value: dayShowTimes) in showTimesMap.entries) {
        final rows = <ShowTime?>[];
        if (dayShowTimes.isNotEmpty) {    // A day without show stays empty
          for (final MapEntry(key: time, value: rowCount) in rowCounts.entries) {
            final sameTimeShowTimes = dayShowTimes[time] ?? const [];

            // Add the showtimes of this day at this time (may be none)
            rows.addAll(sameTimeShowTimes);

            // Fill the remaining rows with empty cells, to align with other days that may have more showtimes at this time
            rows.addAll(List.filled(rowCount - sameTimeShowTimes.length, null));
          }
        }
        days.add(DayShowTimes(date, rows));
      }
      return days;
    } ();
  }

  /// Theater data
  final Theater theater;

  /// Formatted list of [DayShowTimes].
  late final List<DayShowTimes> formattedShowTimes;
}
