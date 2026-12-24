import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:cinetime/models/_models.dart';
import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/services/analytics_service.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/services/review_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/widgets/_widgets.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';

class ShowtimeDialog extends StatefulWidget {
  const ShowtimeDialog({
    super.key,
    this.movie,
    required this.theater,
    required this.showtime,
    required this.onPositiveAction,
  });

  final Movie? movie;
  final Theater theater;
  final ShowTime showtime;

  /// Called each time the user successfully does an action on the showtime (share, calendar, ticketing)
  final VoidCallback onPositiveAction;

  /// Open the dialog. Callers don't need to await it: it completes once the dialog is closed and the review request is handled.
  static Future<void> open({required BuildContext context, Movie? movie, required Theater theater, required ShowTime showtime}) async {
    var positiveAction = false;
    await showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          clipBehavior: Clip.antiAlias,
          child: ShowtimeDialog(
            movie: movie,
            theater: theater,
            showtime: showtime,
            onPositiveAction: () => positiveAction = true,
          ),
        );
      },
    );

    await ReviewService.onShowtimeDialogClosed(positiveAction: positiveAction);
  }

  @override
  State<ShowtimeDialog> createState() => _ShowtimeDialogState();
}

class _ShowtimeDialogState extends State<ShowtimeDialog> {
  late final movieTitle = widget.movie?.title ?? 'Titre inconnu';
  late final dateDisplay = AppResources.formatterFullDateTime.format(widget.showtime.dateTime);

  late DateTime? endDate = widget.movie?.duration != null ? widget.showtime.dateTime.add(widget.movie!.duration) : null;
  bool isEndDateApprox = true;
  String? get endTimeDisplay => endDate != null ? AppResources.formatterTime.format(endDate!) : null;

  Future<void> _getEndTime() async {
    final ticketingUri = Uri.tryParse(widget.showtime.ticketingUrl ?? '-');
    if (ticketingUri != null) {
      try {
        final endTimeDate = await AppService.api.getShowEndTime(widget.showtime.dateTime, widget.movie?.duration, ticketingUri).timeout(const Duration(seconds: 15));
        if (endTimeDate != null) {
          endDate = endTimeDate;
          isEndDateApprox = false;
        }
      } catch (e, s) {
        // Ignore error, use default end time
        reportError(e, s);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Movie title
          Text(
            movieTitle,
            style: context.textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),

          // Theater name
          AppResources.spacerLarge,
          Text(
            widget.theater.name,
            style: context.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),

          // Start date and time
          AppResources.spacerSmall,
          Text(
            dateDisplay,
            style: context.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),

          // End time
          AppResources.spacerTiny,
          FutureBuilder<void>(
            future: _getEndTime(),
            builder: (context, snapshot) {
              return Tooltip(
                message: isEndDateApprox ? 'Heure approximative basée sur la durée' : 'Heure donnée par le cinéma',
                triggerMode: endDate != null ? TooltipTriggerMode.tap : null,
                showDuration: const Duration(seconds: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Caption
                    Text(
                      endDate == null
                          ? 'heure de fin inconnue'
                          : 'fin ${isEndDateApprox ? 'après' : 'à'} $endTimeDisplay',
                      style: context.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),

                    // Info icon
                    if (endDate != null)...[
                      AppResources.spacerTiny,
                      const Icon(Icons.info_outline),
                    ],

                    // Loader
                    if (snapshot.connectionState == ConnectionState.waiting)...[
                      AppResources.spacerTiny,
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),

          // Language and format
          AppResources.spacerSmall,
          _buildSpec(context),

          // Special format legend
          if (widget.showtime.spec.isSpecial)...[
            AppResources.spacerTiny,
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: '${SpecialMarker.symbol} ', style: TextStyle(color: SpecialMarker.color)),
                  TextSpan(text: 'Format spécial, supplément possible'),
                ],
              ),
              style: context.textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],

          // Buttons
          AppResources.spacerLarge,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Share
              Tooltip(
                message: 'Partager la séance',
                child: IconButton(
                  icon: const Icon(Icons.share),
                  onPressed: _share,
                ),
              ),

              // Ticketing
              if (widget.showtime.ticketingUrl != null)...[
                AppResources.spacerLarge,
                Tooltip(
                  message: 'Réserver la séance',
                  child: IconButton(
                    icon: const Icon(Icons.local_activity_outlined, size: 28),
                    onPressed: _openBookingUrl,
                  ),
                ),
              ],

              // Agenda
              AppResources.spacerLarge,
              Tooltip(
                message: 'Ajouter au calendrier',
                child: IconButton(
                  icon: const Icon(Icons.calendar_month, size: 28),
                  onPressed: _addToCalendar,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSpec(BuildContext context) {
    final text = Text(
      AppService.api.showTimeSpecToDisplayString(widget.showtime.spec),
      style: context.textTheme.titleLarge,
    );
    return widget.showtime.spec.isSpecial ? SpecialMarker(child: text) : text;
  }

  Future<void> _share() async {
    final result = await SharePlus.instance.share(ShareParams(
      text: '''$movieTitle [${AppService.api.showTimeSpecToDisplayString(widget.showtime.spec)}]
${widget.theater.name}
$dateDisplay''',
    ));

    // Any status counts, even dismissed: the system share sheet reports "dismissed" when the user taps one of its own actions (like "Copy"),
    // and there is no way to tell it apart from a real cancel. The cost of counting a cancel is low (see ReviewService thresholds).
    _onPositiveAction('showtime_shared', {'status': result.status.name});
  }

  Future<void> _openBookingUrl() async {
    final launched = await launchUrlString(widget.showtime.ticketingUrl!, mode: LaunchMode.externalApplication);
    if (launched) _onPositiveAction('ticketing_opened');
  }

  Future<void> _addToCalendar() async {
    final added = await Add2Calendar.addEvent2Cal(Event(
      title: 'Cinema : $movieTitle',    // Adding 'Cinema' to the title makes Google Calendar show a nice picture automatically, make it easier to find in the calendar
      description: 'Séance de cinéma pour $movieTitle en ${AppService.api.showTimeSpecToDisplayString(widget.showtime.spec)}${widget.showtime.ticketingUrl != null ? '\n\nRéservation:\n${widget.showtime.ticketingUrl}' : ''}\n\nRemarque: ${isEndDateApprox ? 'Heure de fin de séance approximative basée sur la durée du film' : 'Heure de fin de séance donnée par le cinéma'}',
      location: '${widget.theater.name}\n${widget.theater.fullAddress}',
      startDate: widget.showtime.dateTime,
      endDate: endDate ?? widget.showtime.dateTime.add(const Duration(hours: 2)),
    ));
    if (added) _onPositiveAction('showtime_added_to_calendar');
  }

  void _onPositiveAction(String analyticsEvent, [Map<String, dynamic>? properties]) {
    widget.onPositiveAction();
    AnalyticsService.countEvent(analyticsEvent, {
      'theaterId': widget.theater.id.id,
      if (widget.movie != null) 'movieId': widget.movie!.id.id,
      ...?properties,
    });   // Do not await
  }
}