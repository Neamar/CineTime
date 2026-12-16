import 'package:cinetime/resources/_resources.dart';
import 'package:fetcher/fetcher_bloc.dart';
import 'package:flutter/material.dart';

import 'icon_message.dart';

class FullPageMessage extends StatelessWidget {
  static final noResult = FullPageMessage(
    icon: IconMessage.iconSad,
    message: 'Aucun\nRÉSULTAT',
    backgroundColor: AppResources.colorDarkBlue,
    imageAssetPath: 'assets/empty.png',
  );

  const FullPageMessage({super.key,
    required this.icon,
    required this.message,
    required this.backgroundColor,
    this.imageAssetPath,
    this.footer,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;

  /// Illustration shown at the bottom of the page
  final String? imageAssetPath;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lines = message.split('\n');
    return Container(
      color: backgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Scrollable, as the content may not fit (large footer, landscape, keyboard, ...)
                  return FillRemainsScrollView(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (constraints.maxHeight > 140)...[
                            Icon(
                              icon,
                              color: AppResources.colorLightGrey,
                              size: 50,
                            ),
                            AppResources.spacerLarge,
                          ],
                          for(int i = 0; i < lines.length; i++)
                            Text(
                              lines[i],
                              textAlign: TextAlign.center,
                              style: (i.isOdd ? textTheme.headlineSmall : textTheme.titleLarge)?.copyWith(color: AppResources.colorLightGrey),
                            ),

                          if (footer != null) ...[
                            AppResources.spacerLarge,
                            footer!,
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // Image
          if (imageAssetPath != null) Image.asset(imageAssetPath!),
        ],
      ),
    );
  }
}
