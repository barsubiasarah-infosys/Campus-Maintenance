import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Validation error thrown when a locally picked photo violates allowed
/// format or size constraints before any upload is attempted.
class PhotoValidationException implements Exception {
  const PhotoValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Validates a picked local photo against allowed extensions (`.jpg`, `.jpeg`,
/// `.png`, `.webp` case-insensitive) and file size (`> 0` and `<= 5 MB`).
///
/// Returns `null` when valid, or a clear user-facing error message otherwise.
String? validateLocalPhoto({
  required String path,
  required String name,
  int? sizeBytes,
}) {
  final candidateName = name.trim().isNotEmpty ? name.trim() : path.trim();
  final extension = _extractLowerExtension(candidateName);
  if (!PhotoPicker.allowedExtensions.contains(extension)) {
    return 'Unsupported file format. Choose a JPG, PNG, or WebP photo.';
  }

  int? effectiveSize = sizeBytes;
  if (effectiveSize == null && path.trim().isNotEmpty) {
    try {
      final diskFile = File(path);
      if (diskFile.existsSync()) {
        effectiveSize = diskFile.lengthSync();
      }
    } on Object {
      // Ignore filesystem probe failures on virtual/mock test paths.
    }
  }

  if (effectiveSize != null) {
    if (effectiveSize <= 0) {
      return 'Selected photo file is empty. Please choose another photo.';
    }
    if (effectiveSize > PhotoPicker.maxFileSizeBytes) {
      return 'Photo exceeds the 5 MB size limit. Please choose a smaller image.';
    }
  }

  return null;
}

String _extractLowerExtension(String rawName) {
  final normalized = rawName.replaceAll(r'\', '/');
  final lastSlash = normalized.lastIndexOf('/');
  final basename = lastSlash == -1
      ? normalized
      : normalized.substring(lastSlash + 1);
  final dotIndex = basename.lastIndexOf('.');
  if (dotIndex <= 0 || dotIndex == basename.length - 1) {
    return '';
  }
  return basename.substring(dotIndex).toLowerCase();
}

/// Local photo selected through [PhotoPicker].
@immutable
class PickedPhoto {
  const PickedPhoto({
    required this.path,
    required this.name,
    this.sizeBytes,
  });

  final String path;
  final String name;
  final int? sizeBytes;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PickedPhoto &&
        other.path == path &&
        other.name == name &&
        other.sizeBytes == sizeBytes;
  }

  @override
  int get hashCode => Object.hash(path, name, sizeBytes);
}

/// Injectable photo selection interface so widget tests use deterministic fakes.
abstract interface class PhotoSource {
  Future<PickedPhoto?> pickFromCamera();
  Future<PickedPhoto?> pickFromGallery();
}

/// Production [PhotoSource] wrapping `image_picker` with SPEC constraints.
class ImagePickerPhotoSource implements PhotoSource {
  ImagePickerPhotoSource({
    ImagePicker? picker,
    this.fileSizeReader,
  }) : _picker = picker ?? ImagePicker();

  static const int imageQuality = 80;
  static const double maxWidth = 1600.0;

  final ImagePicker _picker;
  final Future<int?> Function(XFile file)? fileSizeReader;

  @override
  Future<PickedPhoto?> pickFromCamera() => _pick(ImageSource.camera);

  @override
  Future<PickedPhoto?> pickFromGallery() => _pick(ImageSource.gallery);

  Future<PickedPhoto?> _pick(ImageSource source) async {
    final XFile? file = await _picker.pickImage(
      source: source,
      maxWidth: maxWidth,
      imageQuality: imageQuality,
    );
    if (file == null) return null;
    final trimmedName = file.name.trim();
    final name = _basename(trimmedName.isNotEmpty ? trimmedName : file.path);

    int? sizeBytes;
    if (fileSizeReader != null) {
      sizeBytes = await fileSizeReader!(file);
    } else if (file.path.trim().isNotEmpty) {
      final diskFile = File(file.path);
      if (diskFile.existsSync()) {
        sizeBytes = await file.length();
      }
    }

    final validationError = validateLocalPhoto(
      path: file.path,
      name: name,
      sizeBytes: sizeBytes,
    );
    if (validationError != null) {
      throw PhotoValidationException(validationError);
    }

    return PickedPhoto(path: file.path, name: name, sizeBytes: sizeBytes);
  }

  static String _basename(String path) {
    final normalized = path.replaceAll(r'\', '/');
    final separatorIndex = normalized.lastIndexOf('/');
    return separatorIndex == -1
        ? normalized
        : normalized.substring(separatorIndex + 1);
  }
}

final photoSourceProvider = Provider<PhotoSource>((ref) {
  return ImagePickerPhotoSource();
});

enum _PhotoSheetChoice { camera, gallery }

/// Multi-photo selector with camera/gallery bottom sheet, preview thumbnails,
/// per-photo removal controls, and a live count indicator (`N of maxPhotos`).
class PhotoPicker extends ConsumerStatefulWidget {
  const PhotoPicker({
    super.key,
    this.maxPhotos = 5,
    required this.onChanged,
    this.initialPhotos = const <PickedPhoto>[],
    this.photoSource,
  }) : assert(maxPhotos > 0);

  static const int maxFileSizeBytes = 5 * 1024 * 1024;
  static const Set<String> allowedExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
  };

  final int maxPhotos;
  final ValueChanged<List<PickedPhoto>> onChanged;
  final List<PickedPhoto> initialPhotos;
  final PhotoSource? photoSource;

  @override
  ConsumerState<PhotoPicker> createState() => _PhotoPickerState();
}

class _PhotoPickerState extends ConsumerState<PhotoPicker> {
  static const String _pickFailureMessage =
      'Could not add photo. Please try again.';

  late final List<PickedPhoto> _photos = List<PickedPhoto>.of(
    widget.initialPhotos.take(widget.maxPhotos),
  );
  String? _errorMessage;
  bool _isPicking = false;

  PhotoSource _resolveSource() {
    final direct = widget.photoSource;
    if (direct != null) {
      return direct;
    }
    return ref.read(photoSourceProvider);
  }

  Future<void> _openAddPhotoSheet() async {
    if (_isPicking || _photos.length >= widget.maxPhotos) {
      return;
    }

    final tokens = context.tokens;
    final choice = await showModalBottomSheet<_PhotoSheetChoice>(
      context: context,
      backgroundColor: tokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.card),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  minVerticalPadding: AppSpacing.s12,
                  leading: Icon(
                    Icons.photo_camera_outlined,
                    color: tokens.accent,
                  ),
                  title: const Text('Take photo'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_PhotoSheetChoice.camera),
                ),
                ListTile(
                  minVerticalPadding: AppSpacing.s12,
                  leading: Icon(
                    Icons.photo_library_outlined,
                    color: tokens.accent,
                  ),
                  title: const Text('Choose from gallery'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_PhotoSheetChoice.gallery),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || choice == null || _photos.length >= widget.maxPhotos) {
      return;
    }

    setState(() {
      _isPicking = true;
    });

    try {
      final source = _resolveSource();
      final picked = switch (choice) {
        _PhotoSheetChoice.camera => await source.pickFromCamera(),
        _PhotoSheetChoice.gallery => await source.pickFromGallery(),
      };
      if (!mounted) return;
      if (picked == null) {
        return;
      }
      if (_photos.length >= widget.maxPhotos) {
        return;
      }
      final validationError = validateLocalPhoto(
        path: picked.path,
        name: picked.name,
        sizeBytes: picked.sizeBytes,
      );
      if (validationError != null) {
        throw PhotoValidationException(validationError);
      }
      setState(() {
        _photos.add(picked);
        _errorMessage = null;
      });
      widget.onChanged(List<PickedPhoto>.unmodifiable(_photos));
    } on PhotoValidationException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
      });
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      if (!mounted) return;
      setState(() {
        _errorMessage = _pickFailureMessage;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isPicking = false;
        });
      }
    }
  }

  void _removeAt(int index) {
    if (index < 0 || index >= _photos.length) return;
    setState(() {
      _photos.removeAt(index);
      _errorMessage = null;
    });
    widget.onChanged(List<PickedPhoto>.unmodifiable(_photos));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final canAddMore = _photos.length < widget.maxPhotos;
    final totalTiles = _photos.length + (canAddMore ? 1 : 0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Expanded(
              child: Text(
                'Photos',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            Text(
              '${_photos.length} of ${widget.maxPhotos}',
              style: textTheme.labelMedium?.copyWith(color: tokens.muted),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: totalTiles,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: AppSpacing.s8,
            mainAxisSpacing: AppSpacing.s8,
            childAspectRatio: 1.0,
          ),
          itemBuilder: (context, index) {
            if (index < _photos.length) {
              return _PhotoPreviewTile(
                photo: _photos[index],
                oneBasedIndex: index + 1,
                onRemove: () => _removeAt(index),
              );
            }
            return _AddPhotoTile(onTap: _isPicking ? null : _openAddPhotoSheet);
          },
        ),
        if (_errorMessage != null) ...<Widget>[
          const SizedBox(height: AppSpacing.s8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s8,
            ),
            decoration: BoxDecoration(
              color: tokens.alertDanger.background,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.error_outline_rounded,
                  size: AppSpacing.s16,
                  color: tokens.alertDanger.foreground,
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.alertDanger.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PhotoPreviewTile extends StatelessWidget {
  const _PhotoPreviewTile({
    required this.photo,
    required this.oneBasedIndex,
    required this.onRemove,
  });

  final PickedPhoto photo;
  final int oneBasedIndex;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final tileRadius = BorderRadius.circular(AppRadii.control);

    return Container(
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: tileRadius,
        border: Border.all(color: tokens.border, width: AppSpacing.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.file(
            File(photo.path),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              return Container(
                color: tokens.background,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(AppSpacing.s8),
                child: Icon(
                  Icons.image_outlined,
                  color: tokens.muted,
                  size: AppSpacing.s24,
                ),
              );
            },
          ),
          Align(
            alignment: Alignment.topRight,
            child: Semantics(
              container: true,
              button: true,
              label: 'Remove photo $oneBasedIndex',
              onTap: onRemove,
              excludeSemantics: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onRemove,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: AppSpacing.minTouchTarget,
                    height: AppSpacing.minTouchTarget,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Container(
                        margin: const EdgeInsets.all(AppSpacing.s4),
                        width: AppSpacing.s24,
                        height: AppSpacing.s24,
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.border,
                            width: AppSpacing.hairline,
                          ),
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: AppSpacing.s16,
                          color: tokens.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final tileRadius = BorderRadius.circular(AppRadii.control);

    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: 'Add photo',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: tileRadius,
          side: BorderSide(color: tokens.border, width: AppSpacing.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: tileRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Icons.add_a_photo_outlined,
                    size: AppSpacing.s20,
                    color: tokens.accent,
                  ),
                  const SizedBox(height: AppSpacing.s4),
                  Flexible(
                    child: Text(
                      'Add photo',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: tokens.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
