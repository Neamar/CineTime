import 'package:cinetime/utils/_utils.dart';
import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/widgets/full_page_message.dart';
import 'package:cinetime/widgets/icon_message.dart';
import 'package:cinetime/widgets/update_app_widget.dart';
import 'package:fetcher/fetcher.dart';
import 'package:flutter/material.dart';

/// Error display of a fetch: a full page, or a small inline version when [isDense].
class CtErrorWidget extends StatelessWidget {
  const CtErrorWidget({
    required this.error,
    this.onRetry,
    this.extra,
    this.backgroundColor = AppResources.colorDarkBlue,
    this.showImage = true,
    this.isDense = false,
  });

  /// Builds the widget from the [FetcherConfig.fetchErrorBuilder] data
  factory CtErrorWidget.fromFetch(FetchErrorData errorData, {Widget? extra, Color backgroundColor = AppResources.colorDarkBlue, bool showImage = true}) => CtErrorWidget(
    error: errorData.error,
    onRetry: errorData.retry,
    extra: extra,
    backgroundColor: backgroundColor,
    showImage: showImage,
    isDense: errorData.isDense,
  );

  final Object error;
  final bool isDense;

  /// Ignored when [isDense] (no retry in dense mode)
  final VoidCallback? onRetry;

  /// Page specific content (e.g. an explanation, an action), under the retry button. Ignored when [isDense].
  final Widget? extra;

  /// Ignored when [isDense]
  final Color backgroundColor;

  /// Whether to show the illustration at the bottom of the page. Ignored when [isDense].
  final bool showImage;

  @override
  Widget build(BuildContext context) {
    // Dense
    if (isDense) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                triggerMode: TooltipTriggerMode.longPress,
                preferBelow: false,
                message: getErrorDetails(error),
                child: Icon(
                  Icons.error_outline,
                  color: context.colorScheme.primary,
                ),
              ),
              AppResources.spacerTiny,
              const Text('Impossible de récupérer les données'),
            ],
          ),
        ),
      );
    }

    // Full page
    return FullPageMessage(
      icon: IconMessage.iconError,
      message: 'Oups…\nCHARGEMENT IMPOSSIBLE',
      backgroundColor: backgroundColor,
      imageAssetPath: showImage ? 'assets/empty.png' : null,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Reason (the tooltip shows the technical details)
          Tooltip(
            triggerMode: TooltipTriggerMode.longPress,
            preferBelow: false,
            message: getErrorDetails(error),
            child: Text(
              getErrorMessage(error),
              textAlign: TextAlign.center,
              style: context.textTheme.bodySmall?.copyWith(color: AppResources.colorLightGrey.withValues(alpha: 0.7)),
            ),
          ),

          // Retry
          AppResources.spacerMedium,
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Re-essayer'),
          ),

          // Page specific content
          if (extra != null) ...[
            AppResources.spacerMedium,
            extra!,
          ],

          // Update app suggestion
          AppResources.spacerMedium,
          const UpdateAppWidget(),
        ],
      ),
    );
  }
}
