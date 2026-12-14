import 'package:flutter/material.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/observations/ui/widgets/photo_preview_image.dart';

/// The popup of a feature tapped on the project map (T059): a dialog in the
/// middle of the screen with a title, a few "label: value" lines, a Close
/// button and an Open button for the feature's own screen (left out when
/// [onOpen] is null, as for another member's observation, T112). An observation with
/// a photo shows it at the top: the file on this phone, or the thumbnail from
/// the server (T107). Another member's observation can show all its photos
/// here, the others as small pictures under the first (T118). The content
/// scrolls if it does not fit, so a small screen or a large font cannot
/// overflow it.
class MapFeatureDialog extends StatelessWidget {
  const MapFeatureDialog({
    super.key,
    required this.title,
    required this.lines,
    required this.onOpen,
    this.photo,
    this.morePhotos = const [],
    this.onPhotoTap,
  });
  final String title;

  /// (label, value) pairs, shown in this order.
  final List<(String, String)> lines;

  /// What Open does, or null for a popup without an Open button.
  final VoidCallback? onOpen;

  /// A photo to show above the title, or null.
  final Photo? photo;

  /// More photos, shown small under [photo].
  final List<Photo> morePhotos;

  /// What a tap on a photo does, or null when the photos are not tappable.
  final void Function(Photo photo)? onPhotoTap;

  static const _smallSize = 64.0;

  /// [photo] as a picture of the given size, tappable with [onPhotoTap].
  /// [cacheWidth] is about the width it is shown at, in pixels.
  Widget _picture(
    Photo photo, {
    required double width,
    required double height,
    required int cacheWidth,
    required double borderRadius,
  }) {
    final onTap = onPhotoTap;
    return InkWell(
      onTap: onTap == null ? null : () => onTap(photo),
      child: PhotoPreviewImage(
        photo: photo,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        borderRadius: borderRadius,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _picture(
                  photo!,
                  width: double.infinity,
                  height: 180,
                  cacheWidth: 900,
                  borderRadius: 12,
                ),
              ),
            if (morePhotos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final small in morePhotos)
                      _picture(
                        small,
                        width: _smallSize,
                        height: _smallSize,
                        cacheWidth: 200,
                        borderRadius: 8,
                      ),
                  ],
                ),
              ),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final (label, value) in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$label: ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: value),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
                if (onOpen != null) ...[
                  const SizedBox(width: 8),
                  FilledButton(onPressed: onOpen, child: const Text('Open')),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
