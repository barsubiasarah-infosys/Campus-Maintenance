import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_tokens.dart';

/// Ordered attachment groups displayed on request detail screens.
enum PhotoGallerySection {
  evidence(
    kind: 'evidence',
    title: 'Evidence',
    emptyMessage: 'No evidence photos',
  ),
  before(kind: 'before', title: 'Before', emptyMessage: 'No before photos'),
  after(kind: 'after', title: 'After', emptyMessage: 'No after photos');

  const PhotoGallerySection({
    required this.kind,
    required this.title,
    required this.emptyMessage,
  });

  final String kind;
  final String title;
  final String emptyMessage;
}

/// Plain attachment view-model rendered by [RequestPhotoGallery].
@immutable
class GalleryPhotoItem {
  const GalleryPhotoItem({
    required this.id,
    required this.kind,
    required this.imageUrl,
    this.uploadedByName,
  });

  final int id;
  final String kind;
  final String imageUrl;
  final String? uploadedByName;
}

/// Injectable network image renderer so offline widget tests can exercise both
/// loaded images and error placeholders without invoking cache platform channels.
abstract interface class GalleryImageRenderer {
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  });
}

/// Production [GalleryImageRenderer] backed by `cached_network_image`.
class CachedNetworkGalleryImageRenderer implements GalleryImageRenderer {
  const CachedNetworkGalleryImageRenderer();

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    if (imageUrl.trim().isEmpty) {
      return onError(context);
    }

    final tokens = context.tokens;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return CachedNetworkImage(
      imageUrl: resolveGalleryImageUrl(imageUrl),
      fit: fit,
      fadeInDuration: disableAnimations ? Duration.zero : AppMotion.fast,
      fadeOutDuration: disableAnimations ? Duration.zero : AppMotion.fast,
      errorListener: (_) {},
      placeholder: (context, _) => Container(
        color: tokens.background,
        alignment: Alignment.center,
        child: SizedBox(
          width: AppSpacing.s20,
          height: AppSpacing.s20,
          child: CircularProgressIndicator(
            value: disableAnimations ? 0.7 : null,
            strokeWidth: 2,
            color: tokens.muted,
          ),
        ),
      ),
      errorWidget: (context, _, _) => onError(context),
    );
  }
}

final galleryImageRendererProvider = Provider<GalleryImageRenderer>((ref) {
  return const CachedNetworkGalleryImageRenderer();
});

/// Resolves relative `/media/...` URLs against the configured API origin while
/// keeping absolute `http://` and `https://` URLs unchanged.
String resolveGalleryImageUrl(
  String rawUrl, {
  String apiBaseUrl = AppConfig.apiBaseUrl,
}) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return '';

  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return trimmed;
  if (parsed.hasScheme && parsed.hasAuthority) {
    return parsed.toString();
  }

  final baseUri = Uri.tryParse(apiBaseUrl);
  if (baseUri == null || !baseUri.hasScheme || !baseUri.hasAuthority) {
    return trimmed;
  }

  final origin = Uri(
    scheme: baseUri.scheme,
    host: baseUri.host,
    port: baseUri.hasPort ? baseUri.port : null,
  );
  return origin.resolveUri(parsed).toString();
}

/// Shared photo gallery grouped into `Evidence`, `Before`, and `After` sections.
///
/// Shows an explicit empty message per group when empty and opens a full-screen
/// zoomable viewer (`InteractiveViewer`) when a thumbnail is tapped.
class RequestPhotoGallery extends ConsumerWidget {
  const RequestPhotoGallery({super.key, required this.photos});

  static const double _thumbnailSize = 88.0;

  final List<GalleryPhotoItem> photos;

  List<GalleryPhotoItem> _photosForSection(PhotoGallerySection section) {
    return <GalleryPhotoItem>[
      for (final photo in photos)
        if (photo.kind.trim().toLowerCase() == section.kind) photo,
    ];
  }

  Future<void> _openViewer(
    BuildContext context, {
    required PhotoGallerySection section,
    required GalleryPhotoItem photo,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            RequestPhotoViewerScreen(sectionTitle: section.title, photo: photo),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final renderer = ref.watch(galleryImageRendererProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (
          var index = 0;
          index < PhotoGallerySection.values.length;
          index++
        ) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpacing.s16),
          _GalleryGroupBlock(
            section: PhotoGallerySection.values[index],
            items: _photosForSection(PhotoGallerySection.values[index]),
            thumbnailSize: _thumbnailSize,
            renderer: renderer,
            onTapPhoto: (photo) => _openViewer(
              context,
              section: PhotoGallerySection.values[index],
              photo: photo,
            ),
          ),
        ],
      ],
    );
  }
}

class _GalleryGroupBlock extends StatelessWidget {
  const _GalleryGroupBlock({
    required this.section,
    required this.items,
    required this.thumbnailSize,
    required this.renderer,
    required this.onTapPhoto,
  });

  final PhotoGallerySection section;
  final List<GalleryPhotoItem> items;
  final double thumbnailSize;
  final GalleryImageRenderer renderer;
  final ValueChanged<GalleryPhotoItem> onTapPhoto;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      key: Key('photo_gallery_section_${section.kind}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                section.title,
                style: textTheme.labelLarge?.copyWith(color: tokens.text),
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s8,
                vertical: AppSpacing.s4,
              ),
              decoration: BoxDecoration(
                color: tokens.background,
                borderRadius: BorderRadius.circular(AppRadii.chip),
                border: Border.all(
                  color: tokens.border,
                  width: AppSpacing.hairline,
                ),
              ),
              child: Text(
                '${items.length}',
                style: textTheme.labelSmall?.copyWith(color: tokens.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s8),
        if (items.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s12,
            ),
            decoration: BoxDecoration(
              color: tokens.background,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: tokens.border,
                width: AppSpacing.hairline,
              ),
            ),
            child: Text(
              section.emptyMessage,
              style: textTheme.bodySmall?.copyWith(color: tokens.muted),
            ),
          )
        else
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              for (var i = 0; i < items.length; i++)
                _GalleryThumbnailTile(
                  photo: items[i],
                  semanticLabel: '${section.title} photo ${i + 1}',
                  size: thumbnailSize,
                  renderer: renderer,
                  onTap: () => onTapPhoto(items[i]),
                ),
            ],
          ),
      ],
    );
  }
}

class _GalleryThumbnailTile extends StatelessWidget {
  const _GalleryThumbnailTile({
    required this.photo,
    required this.semanticLabel,
    required this.size,
    required this.renderer,
    required this.onTap,
  });

  final GalleryPhotoItem photo;
  final String semanticLabel;
  final double size;
  final GalleryImageRenderer renderer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppRadii.control);

    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      child: Material(
        color: tokens.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('gallery_thumbnail_${photo.id}'),
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox(
            width: size,
            height: size,
            child: ExcludeSemantics(
              child: renderer.buildImage(
                context: context,
                imageUrl: photo.imageUrl,
                fit: BoxFit.cover,
                onError: (context) => Container(
                  color: tokens.background,
                  padding: const EdgeInsets.all(AppSpacing.s8),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.broken_image_outlined,
                        size: AppSpacing.s20,
                        color: tokens.muted,
                      ),
                      const SizedBox(height: AppSpacing.s4),
                      Text(
                        'Unavailable',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen zoomable viewer opened when tapping a [RequestPhotoGallery] item.
class RequestPhotoViewerScreen extends ConsumerWidget {
  const RequestPhotoViewerScreen({
    super.key,
    required this.sectionTitle,
    required this.photo,
  });

  final String sectionTitle;
  final GalleryPhotoItem photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final renderer = ref.watch(galleryImageRendererProvider);
    final uploader = photo.uploadedByName?.trim();

    return Scaffold(
      key: const Key('photo_fullscreen_viewer'),
      backgroundColor: tokens.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(sectionTitle),
            if (uploader != null && uploader.isNotEmpty)
              Text(
                'Uploaded by $uploader',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(color: tokens.muted),
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('photo_viewer_close_button'),
            tooltip: 'Close photo viewer',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
          const SizedBox(width: AppSpacing.s4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: InteractiveViewer(
          key: const Key('photo_interactive_viewer'),
          minScale: 1.0,
          maxScale: 4.0,
          child: SizedBox.expand(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: renderer.buildImage(
                context: context,
                imageUrl: photo.imageUrl,
                fit: BoxFit.contain,
                onError: (context) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.broken_image_outlined,
                        size: AppSpacing.s32,
                        color: tokens.muted,
                      ),
                      const SizedBox(height: AppSpacing.s12),
                      Text(
                        'Unable to load photo',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
