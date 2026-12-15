import 'dart:async';

import 'package:cinetime/models/theater.dart';
import 'package:cinetime/resources/resources.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/services/review_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/widgets/_widgets.dart';
import 'package:flutter/material.dart';
import 'package:fetcher/fetcher_bloc.dart';

import 'theater_search_page.dart';

class TheatersPage extends StatefulWidget {
  const TheatersPage();

  @override
  State<TheatersPage> createState() => _TheatersPageState();
}

class _TheatersPageState extends State<TheatersPage> with BlocProvider<TheatersPage, TheatersPageBloc>, MultiSelectionMode<TheatersPage> {
  /// Whether to display the "rate the app" banner (when there are theaters).
  /// Evaluated once when the page is opened rather than at each build (memory caching), then only turned off locally.
  late bool _showRateBanner = ReviewService.shouldShowBanner;

  @override
  initBloc() => TheatersPageBloc();

  @override
  void initState() {
    super.initState();
    if (_showRateBanner && bloc.theaters.value.isNotEmpty) unawaited(ReviewService.onBannerShown());
  }

  @override
  Widget build(BuildContext context) {
    return DataStreamBuilder<List<Theater>>(
      stream: bloc.theaters,
      builder: (context, theaters) {
        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Mes cinémas',
            ),
            actions: <Widget>[
              if (!multiSelectionMode)
                MultiSelectionModeButton(
                  onPressed: enableMultiSelectionMode,
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: _goToSearchPage,
            child: const Icon(Icons.add, size: 32),
          ),
          // In the bottom bar rather than over the list: the FAB is placed above it, and the list doesn't go under it
          bottomNavigationBar: _showRateBanner && theaters.isNotEmpty
            ? _RateAppBanner(
                onRate: _rateApp,
                onDismiss: _dismissRateBanner,
              )
            : null,
          body: theaters.isEmpty
            ? EmptySearchResultMessage(
                icon: Icons.add_location_alt_outlined,
                message: 'Aucun\nCINÉMA\nAjoutez-en un avec le bouton +',
                backgroundColor: AppResources.colorDarkRed,
                imageAssetPath: 'assets/welcome.png',
              )
            : ListView.builder(
                padding: AppResources.paddingCardList,
                itemExtent: context.scaleWithText(TheaterCard.height),
                itemCount: theaters.length,
                itemBuilder: (context, index) {
                  final theater = theaters[index];
                  return TheaterCard(
                    key: ValueKey(theater.id.id),
                    theater: theater,
                    multiSelectionMode: multiSelectionMode,
                    onLongPress: enableMultiSelectionMode,
                  );
                },
              ),
        );
      },
    );
  }

  void _rateApp() {
    setState(() => _showRateBanner = false);
    unawaited(ReviewService.onBannerClicked());
  }

  void _dismissRateBanner() {
    setState(() => _showRateBanner = false);
    unawaited(ReviewService.onBannerDismissed());
  }

  Future<void> _goToSearchPage() async {
    final singleSelectionMode = await navigateTo<bool>(context, (_) => const TheaterSearchPage());
    if (singleSelectionMode == true) {
      if (mounted) Navigator.pop(context);
    } else {
      autoUpdateSelectionMode();
      bloc.refresh();
    }
  }
}

/// Asks to rate the app on the store. See [ReviewService] for when it is displayed.
class _RateAppBanner extends StatelessWidget {
  const _RateAppBanner({required this.onRate, required this.onDismiss});

  final VoidCallback onRate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Une minute pour noter CinéTime ?',
                  style: context.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface),
                ),
              ),
              AppResources.spacerSmall,
              TextButton(
                onPressed: onRate,
                child: const Text('Noter'),
              ),
              AppResources.spacerSmall,
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Fermer',
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MultiSelectionModeButton extends StatelessWidget {
  const MultiSelectionModeButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Sélection multiple',
      child: IconButton(
        icon: const Icon(Icons.library_add_check_outlined),
        onPressed: onPressed,
      ),
    );
  }
}

mixin MultiSelectionMode<T extends StatefulWidget> on State<T> {
  bool multiSelectionMode = false;

  @override
  void initState() {
    super.initState();
    multiSelectionMode = AppService.instance.selectedTheaters.value.length >= 2;
  }

  void autoUpdateSelectionMode() {
    if (AppService.instance.selectedTheaters.value.length >= 2) {
      enableMultiSelectionMode();
    }
  }

  /// Multi selection mode can't be turned off, as several theaters may be selected.
  /// It is reset when the page is left (see [initState]).
  void enableMultiSelectionMode() {
    if (multiSelectionMode) return;

    // Update UI
    setState(() {
      multiSelectionMode = true;
    });

    // Display a message
    showMessage(context, 'Sélection multiple de cinéma activée');
  }
}


class TheatersPageBloc with Disposable {
  TheatersPageBloc() {
    refresh();
  }

  /// List of theaters
  final theaters = DataStream(<Theater>[]);

  /// Refreshed manually on purpose, rather than by listening to the selected/favorite theaters streams:
  /// a theater that gets unselected or removed from favorites must stay in the list, so the user can restore it.
  /// Cards don't need to be rebuilt here, as they listen to those streams themselves.
  void refresh() {
    theaters.add({
      ...AppService.instance.selectedTheaters.value,
      ...AppService.instance.favoriteTheaters.value,
    }.toList()..sort());
  }

  @override
  void dispose() {
    theaters.close();
    super.dispose();
  }
}