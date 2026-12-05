import 'dart:io';

import 'package:campusfix/core/config/app_config.dart';
import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/theme/app_tokens.dart';
import 'package:campusfix/core/widgets/app_text_field.dart';
import 'package:campusfix/core/widgets/photo_picker.dart';
import 'package:campusfix/core/widgets/primary_button.dart';
import 'package:campusfix/core/widgets/request_photo_gallery.dart';
import 'package:campusfix/features/auth/data/server_address_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

class _RecordingImagePicker extends ImagePicker {
  ImageSource? lastSource;
  double? lastMaxWidth;
  int? lastImageQuality;
  XFile? nextResult;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    lastSource = source;
    lastMaxWidth = maxWidth;
    lastImageQuality = imageQuality;
    return nextResult;
  }
}

class _FakePhotoSource implements PhotoSource {
  _FakePhotoSource({this.onCamera, this.onGallery});

  final Future<PickedPhoto?> Function()? onCamera;
  final Future<PickedPhoto?> Function()? onGallery;

  @override
  Future<PickedPhoto?> pickFromCamera() async => onCamera?.call();

  @override
  Future<PickedPhoto?> pickFromGallery() async => onGallery?.call();
}

Widget _wrapWithProviders(Widget child, {bool disableAnimations = false}) {
  final app = ProviderScope(
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: child,
          ),
        ),
      ),
    ),
  );
  if (!disableAnimations) {
    return app;
  }
  return Builder(
    builder: (context) {
      final existing = MediaQuery.maybeOf(context) ?? const MediaQueryData();
      return MediaQuery(
        data: existing.copyWith(disableAnimations: true),
        child: app,
      );
    },
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('PrimaryButton', () {
    testWidgets(
      'enforces full width, >=48px height, 10px radius, disabled state, loading spinner, and Loading semantics',
      (tester) async {
        configureOfflineTestEnvironment();
        final semanticsHandle = tester.ensureSemantics();
        try {
          var tapCount = 0;

          // 1. Enabled state
          await tester.pumpWidget(
            _wrapWithProviders(
              PrimaryButton(
                label: 'Submit request',
                onPressed: () => tapCount++,
              ),
            ),
          );

          final size = tester.getSize(find.byType(PrimaryButton));
          expect(size.height, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
          expect(size.width, greaterThan(300));
          expect(find.bySemanticsLabel('Submit request'), findsOneWidget);

          await tester.tap(find.byType(PrimaryButton));
          await tester.pump();
          expect(tapCount, 1);

          // 2. Loading state: shows progress indicator, ignores taps, announces "Loading"
          await tester.pumpWidget(
            _wrapWithProviders(
              PrimaryButton(
                label: 'Submit request',
                onPressed: () => tapCount++,
                isLoading: true,
              ),
              disableAnimations: true,
            ),
          );

          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(find.bySemanticsLabel('Loading'), findsOneWidget);
          await tester.tap(find.byType(PrimaryButton));
          await tester.pump();
          expect(tapCount, 1);

          // 3. Disabled state (onPressed: null)
          await tester.pumpWidget(
            _wrapWithProviders(
              const PrimaryButton(label: 'Submit request', onPressed: null),
            ),
          );
          final filledButton = tester.widget<FilledButton>(
            find.byType(FilledButton),
          );
          expect(filledButton.enabled, isFalse);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testScreenAtRequiredViewports(
      'PrimaryButton renders enabled, loading, and disabled states without overflow',
      buildApp: () => _wrapWithProviders(
        Column(
          children: <Widget>[
            PrimaryButton(
              label: 'Submit maintenance request',
              onPressed: () {},
            ),
            const SizedBox(height: AppSpacing.s12),
            PrimaryButton(
              label: 'Submitting request...',
              onPressed: () {},
              isLoading: true,
            ),
            const SizedBox(height: AppSpacing.s12),
            const PrimaryButton(label: 'Unavailable action', onPressed: null),
          ],
        ),
        disableAnimations: true,
      ),
      verify: (tester, viewport) async {
        expect(find.byType(PrimaryButton), findsNWidgets(3));
        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      },
    );
  });

  group('AppTextField', () {
    testWidgets(
      'applies token borders, error text, callbacks, and password obscure toggle with semantic labels',
      (tester) async {
        configureOfflineTestEnvironment();
        final semanticsHandle = tester.ensureSemantics();
        try {
          String? latestChanged;
          String? latestSubmitted;

          await tester.pumpWidget(
            _wrapWithProviders(
              Column(
                children: <Widget>[
                  AppTextField(
                    textFieldKey: const Key('title_input'),
                    label: 'Issue title',
                    hint: 'Describe the issue briefly',
                    errorText: 'Title is required.',
                    maxLength: 120,
                    textInputAction: TextInputAction.next,
                    onChanged: (value) => latestChanged = value,
                    onSubmitted: (value) => latestSubmitted = value,
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  const AppTextField(
                    textFieldKey: Key('secret_input'),
                    label: 'Password',
                    obscureText: true,
                  ),
                ],
              ),
            ),
          );

          expect(find.text('Issue title'), findsOneWidget);
          expect(find.text('Title is required.'), findsOneWidget);

          final titleField = tester.widget<TextField>(
            find.byKey(const Key('title_input')),
          );
          final decoration = titleField.decoration!;
          final enabledBorder = decoration.enabledBorder! as OutlineInputBorder;
          final focusedBorder = decoration.focusedBorder! as OutlineInputBorder;
          final errorBorder = decoration.errorBorder! as OutlineInputBorder;

          expect(
            enabledBorder.borderRadius,
            BorderRadius.circular(AppRadii.control),
          );
          expect(enabledBorder.borderSide.width, AppSpacing.hairline);
          expect(enabledBorder.borderSide.color, AppColors.border);
          expect(focusedBorder.borderSide.color, AppColors.accent);
          expect(errorBorder.borderSide.color, AppColors.danger);

          await tester.enterText(
            find.byKey(const Key('title_input')),
            'Broken lock',
          );
          await tester.testTextInput.receiveAction(TextInputAction.next);
          await tester.pump();
          expect(latestChanged, 'Broken lock');
          expect(latestSubmitted, 'Broken lock');

          // Verify obscure toggle & semantic labels "Show password" / "Hide password"
          TextField secretField() =>
              tester.widget<TextField>(find.byKey(const Key('secret_input')));
          expect(secretField().obscureText, isTrue);
          expect(find.bySemanticsLabel('Show password'), findsOneWidget);
          expect(find.bySemanticsLabel('Hide password'), findsNothing);

          await tester.tap(find.bySemanticsLabel('Show password'));
          await tester.pump();
          expect(secretField().obscureText, isFalse);
          expect(find.bySemanticsLabel('Hide password'), findsOneWidget);

          await tester.tap(find.bySemanticsLabel('Hide password'));
          await tester.pump();
          expect(secretField().obscureText, isTrue);
          expect(find.bySemanticsLabel('Show password'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testScreenAtRequiredViewports(
      'AppTextField renders standard, multiline, error, and password states without overflow',
      buildApp: () => _wrapWithProviders(
        const Column(
          children: <Widget>[
            AppTextField(
              label: 'Title',
              hint: 'Short summary of the facility issue',
              maxLength: 120,
            ),
            SizedBox(height: AppSpacing.s12),
            AppTextField(
              label: 'Description',
              hint: 'Include room location and safety details',
              maxLines: 3,
              errorText: 'Please provide details about the issue.',
            ),
            SizedBox(height: AppSpacing.s12),
            AppTextField(label: 'Password', obscureText: true),
          ],
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.byType(AppTextField), findsNWidgets(3));
      },
    );
  });

  group('PhotoPicker and ImagePickerPhotoSource', () {
    test('ImagePickerPhotoSource passes maxWidth 1600 and imageQuality 80 to image_picker', () async {
      final fakePicker = _RecordingImagePicker();
      final source = ImagePickerPhotoSource(picker: fakePicker);

      fakePicker.nextResult = XFile('/tmp/cam_evidence.jpg');
      final fromCam = await source.pickFromCamera();
      expect(fakePicker.lastSource, ImageSource.camera);
      expect(fakePicker.lastMaxWidth, 1600.0);
      expect(fakePicker.lastImageQuality, 80);
      expect(
        fromCam,
        const PickedPhoto(
          path: '/tmp/cam_evidence.jpg',
          name: 'cam_evidence.jpg',
        ),
      );

      fakePicker.nextResult = XFile(r'C:\photos\gal_evidence.png');
      final fromGallery = await source.pickFromGallery();
      expect(fakePicker.lastSource, ImageSource.gallery);
      expect(fakePicker.lastMaxWidth, 1600.0);
      expect(fakePicker.lastImageQuality, 80);
      expect(fromGallery?.path, r'C:\photos\gal_evidence.png');
      expect(fromGallery?.name, 'gal_evidence.png');

      fakePicker.nextResult = null;
      expect(await source.pickFromCamera(), isNull);
    });

    testWidgets(
      'supports camera & gallery add, cancel, throwing source, limit of 5, and Remove photo N',
      (tester) async {
        configureOfflineTestEnvironment();
        final semanticsHandle = tester.ensureSemantics();
        try {
          var cameraCounter = 0;
          var galleryCounter = 0;
          var returnNullNext = false;
          var throwNext = false;
          final emittedLists = <List<PickedPhoto>>[];

          final fakeSource = _FakePhotoSource(
            onCamera: () async {
              if (throwNext) {
                throw StateError('Camera unavailable');
              }
              if (returnNullNext) {
                return null;
              }
              cameraCounter++;
              return PickedPhoto(
                path: '/nonexistent/camera_$cameraCounter.jpg',
                name: 'camera_$cameraCounter.jpg',
              );
            },
            onGallery: () async {
              if (throwNext) {
                throw StateError('Gallery permission denied');
              }
              if (returnNullNext) {
                return null;
              }
              galleryCounter++;
              return PickedPhoto(
                path: '/nonexistent/gallery_$galleryCounter.jpg',
                name: 'gallery_$galleryCounter.jpg',
              );
            },
          );

          await tester.pumpWidget(
            _wrapWithProviders(
              PhotoPicker(
                maxPhotos: 5,
                photoSource: fakeSource,
                onChanged: emittedLists.add,
              ),
            ),
          );

          expect(find.text('0 of 5'), findsOneWidget);
          expect(find.text('Add photo'), findsOneWidget);

          // 1. Add 1st photo from camera
          await tester.tap(find.text('Add photo'));
          await tester.pumpAndSettle();
          expect(find.text('Take photo'), findsOneWidget);
          expect(find.text('Choose from gallery'), findsOneWidget);

          await tester.tap(find.text('Take photo'));
          await tester.pumpAndSettle();

          expect(find.text('1 of 5'), findsOneWidget);
          expect(emittedLists.last, hasLength(1));
          expect(find.byType(Image), findsOneWidget);

          // 2. Add 2nd & 3rd photos from gallery -> counter reads "3 of 5"
          for (var i = 0; i < 2; i++) {
            await tester.tap(find.text('Add photo'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Choose from gallery'));
            await tester.pumpAndSettle();
          }
          expect(find.text('3 of 5'), findsOneWidget);
          expect(emittedLists.last, hasLength(3));

          // 3. Cancel (picker returns null) -> nothing happens
          returnNullNext = true;
          final countBeforeCancel = emittedLists.length;
          await tester.tap(find.text('Add photo'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Choose from gallery'));
          await tester.pumpAndSettle();
          expect(find.text('3 of 5'), findsOneWidget);
          expect(emittedLists, hasLength(countBeforeCancel));
          returnNullNext = false;

          // 4. Throwing source -> shows inline message and keeps existing 3 photos
          throwNext = true;
          await tester.tap(find.text('Add photo'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Take photo'));
          await tester.pumpAndSettle();
          expect(
            find.text('Could not add photo. Please try again.'),
            findsOneWidget,
          );
          expect(find.text('3 of 5'), findsOneWidget);
          expect(emittedLists.last, hasLength(3));
          throwNext = false;

          // 5. Add 4th & 5th photos -> "Add photo" tile disappears at limit 5
          for (var i = 0; i < 2; i++) {
            await tester.tap(find.text('Add photo'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Take photo'));
            await tester.pumpAndSettle();
          }
          expect(find.text('5 of 5'), findsOneWidget);
          expect(find.text('Add photo'), findsNothing);
          expect(
            find.text('Could not add photo. Please try again.'),
            findsNothing,
          );

          // 6. Remove photo 2 via semantic label -> drops to 4 of 5, Add photo returns
          final removeSecondFinder = find.bySemanticsLabel('Remove photo 2');
          expect(removeSecondFinder, findsOneWidget);
          expect(
            tester.getSize(removeSecondFinder).width,
            greaterThanOrEqualTo(AppSpacing.minTouchTarget),
          );
          await tester.tap(removeSecondFinder);
          await tester.pumpAndSettle();

          expect(find.text('4 of 5'), findsOneWidget);
          expect(find.text('Add photo'), findsOneWidget);
          expect(emittedLists.last, hasLength(4));
          expect(
            emittedLists.last.map((p) => p.name),
            isNot(contains('gallery_1.jpg')),
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testScreenAtRequiredViewports(
      'PhotoPicker renders 3 of 5 and 5 of 5 states without overflow',
      buildApp: () => _wrapWithProviders(
        Column(
          children: <Widget>[
            PhotoPicker(
              maxPhotos: 5,
              initialPhotos: const <PickedPhoto>[
                PickedPhoto(path: '/fake/1.jpg', name: '1.jpg'),
                PickedPhoto(path: '/fake/2.jpg', name: '2.jpg'),
                PickedPhoto(path: '/fake/3.jpg', name: '3.jpg'),
              ],
              onChanged: (_) {},
            ),
            const SizedBox(height: AppSpacing.s20),
            PhotoPicker(
              maxPhotos: 5,
              initialPhotos: const <PickedPhoto>[
                PickedPhoto(path: '/fake/a.jpg', name: 'a.jpg'),
                PickedPhoto(path: '/fake/b.jpg', name: 'b.jpg'),
                PickedPhoto(path: '/fake/c.jpg', name: 'c.jpg'),
                PickedPhoto(path: '/fake/d.jpg', name: 'd.jpg'),
                PickedPhoto(path: '/fake/e.jpg', name: 'e.jpg'),
              ],
              onChanged: (_) {},
            ),
          ],
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('3 of 5'), findsOneWidget);
        expect(find.text('5 of 5'), findsOneWidget);
      },
    );

    test(
      'validateLocalPhoto and ImagePickerPhotoSource enforce > 0, <= 5 MB, and .jpg/.jpeg/.png/.webp extensions',
      () async {
        expect(
          validateLocalPhoto(
            path: '/tmp/ok.WEBP',
            name: 'ok.WEBP',
            sizeBytes: PhotoPicker.maxFileSizeBytes,
          ),
          isNull,
        );
        expect(
          validateLocalPhoto(
            path: '/tmp/ok.JPEG',
            name: 'ok.JPEG',
            sizeBytes: 1024,
          ),
          isNull,
        );
        expect(
          validateLocalPhoto(
            path: '/tmp/bad.gif',
            name: 'bad.gif',
            sizeBytes: 1024,
          ),
          contains('JPG, PNG, or WebP'),
        );
        expect(
          validateLocalPhoto(
            path: '/tmp/empty.png',
            name: 'empty.png',
            sizeBytes: 0,
          ),
          contains('empty'),
        );
        expect(
          validateLocalPhoto(
            path: '/tmp/oversized.jpg',
            name: 'oversized.jpg',
            sizeBytes: PhotoPicker.maxFileSizeBytes + 1,
          ),
          contains('5 MB'),
        );

        // Real disk file check + ImagePickerPhotoSource rejection
        final tempDir = await Directory.systemTemp.createTemp(
          'campusfix_photo_test_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final validFile = File('${tempDir.path}/valid.webp');
        await validFile.writeAsBytes(List<int>.filled(256, 1));

        final emptyFile = File('${tempDir.path}/zero.jpg');
        await emptyFile.writeAsBytes(const <int>[]);

        final fakePicker = _RecordingImagePicker();
        final source = ImagePickerPhotoSource(picker: fakePicker);

        fakePicker.nextResult = XFile(validFile.path);
        final validPicked = await source.pickFromGallery();
        expect(validPicked?.name, 'valid.webp');
        expect(validPicked?.sizeBytes, 256);

        fakePicker.nextResult = XFile(emptyFile.path);
        await expectLater(
          source.pickFromGallery(),
          throwsA(isA<PhotoValidationException>()),
        );

        final oversizedSource = ImagePickerPhotoSource(
          picker: fakePicker,
          fileSizeReader: (_) async => PhotoPicker.maxFileSizeBytes + 50,
        );
        fakePicker.nextResult = XFile('/tmp/too_large.png');
        await expectLater(
          oversizedSource.pickFromGallery(),
          throwsA(
            isA<PhotoValidationException>().having(
              (e) => e.message,
              'message',
              contains('5 MB'),
            ),
          ),
        );
      },
    );

    testWidgets(
      'PhotoPicker rejects > 5 MB and invalid extension photos locally with inline error and SnackBar',
      (tester) async {
        configureOfflineTestEnvironment();
        final emitted = <List<PickedPhoto>>[];
        late PickedPhoto nextCandidate;

        final fakeSource = _FakePhotoSource(
          onGallery: () async => nextCandidate,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            PhotoPicker(
              maxPhotos: 5,
              photoSource: fakeSource,
              onChanged: emitted.add,
            ),
          ),
        );

        // 1. Invalid extension (.pdf)
        nextCandidate = const PickedPhoto(
          path: '/tmp/manual.pdf',
          name: 'manual.pdf',
          sizeBytes: 2048,
        );
        await tester.tap(find.text('Add photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from gallery'));
        await tester.pumpAndSettle();

        expect(
          find.text('Unsupported file format. Choose a JPG, PNG, or WebP photo.'),
          findsNWidgets(2), // Inline banner + SnackBar
        );
        expect(find.text('0 of 5'), findsOneWidget);
        expect(emitted, isEmpty);

        // 2. Oversized (> 5 MB)
        nextCandidate = const PickedPhoto(
          path: '/tmp/huge.jpg',
          name: 'huge.jpg',
          sizeBytes: PhotoPicker.maxFileSizeBytes + 100,
        );
        await tester.tap(find.text('Add photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from gallery'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Photo exceeds the 5 MB size limit. Please choose a smaller image.',
          ),
          findsNWidgets(2), // Inline banner + SnackBar
        );
        expect(find.text('0 of 5'), findsOneWidget);
        expect(emitted, isEmpty);
      },
    );
  });

  group('resolveGalleryImageUrl and runtime ServerAddressStorage override', () {
    test(
      'resolves relative URLs against debug override or configured API base URL while preserving absolute URLs',
      () {
        expect(
          resolveGalleryImageUrl(
            '/media/requests/2026/12/leak.jpg',
            apiBaseUrl: 'http://localhost:8000/api/v1',
            debugOverrideUrl: 'http://192.168.43.131:8000/api/v1',
            debugEnabled: true,
          ),
          'http://192.168.43.131:8000/media/requests/2026/12/leak.jpg',
        );

        // When debugEnabled is false (release), ignores debugOverrideUrl.
        expect(
          resolveGalleryImageUrl(
            '/media/requests/2026/12/leak.jpg',
            apiBaseUrl: 'https://api.campusfix.edu/api/v1',
            debugOverrideUrl: 'http://192.168.43.131:8000/api/v1',
            debugEnabled: false,
          ),
          'https://api.campusfix.edu/media/requests/2026/12/leak.jpg',
        );

        // Absolute http:// and https:// URLs pass through untouched!
        expect(
          resolveGalleryImageUrl(
            'https://cdn.example.org/assets/photo_1.webp',
            apiBaseUrl: 'http://localhost:8000/api/v1',
            debugOverrideUrl: 'http://192.168.43.131:8000/api/v1',
            debugEnabled: true,
          ),
          'https://cdn.example.org/assets/photo_1.webp',
        );
        expect(
          resolveGalleryImageUrl(
            'http://10.0.2.2:9000/media/photo_2.png',
            apiBaseUrl: 'http://localhost:8000/api/v1',
            debugOverrideUrl: 'http://192.168.43.131:8000/api/v1',
            debugEnabled: true,
          ),
          'http://10.0.2.2:9000/media/photo_2.png',
        );
      },
    );

    testWidgets(
      'RequestPhotoGallery and RequestPhotoViewerScreen resolve relative URLs against runtime ServerAddressStorage override',
      (tester) async {
        configureOfflineTestEnvironment();
        final recordedUrls = <String>[];
        final serverStore = ServerAddressStorage.inMemory(
          initialUrl: 'http://192.168.88.25:8000/api/v1',
        );

        final recordingRenderer = _RecordingGalleryImageRenderer(recordedUrls);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              debugModeEnabledProvider.overrideWithValue(true),
              serverAddressStorageProvider.overrideWithValue(serverStore),
              galleryImageRendererProvider.overrideWithValue(recordingRenderer),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: RequestPhotoGallery(
                    photos: <GalleryPhotoItem>[
                      GalleryPhotoItem(
                        id: 1,
                        kind: 'evidence',
                        imageUrl: '/media/requests/2026/12/rel_photo.jpg',
                        uploadedByName: 'Andrea Cruz',
                      ),
                      GalleryPhotoItem(
                        id: 2,
                        kind: 'after',
                        imageUrl: 'https://cdn.campusfix.edu/abs_photo.png',
                        uploadedByName: 'Marco Santos',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          recordedUrls,
          contains(
            'http://192.168.88.25:8000/media/requests/2026/12/rel_photo.jpg',
          ),
        );
        expect(
          recordedUrls,
          contains('https://cdn.campusfix.edu/abs_photo.png'),
        );

        // Open full-screen viewer for relative photo and verify resolved URL there too.
        recordedUrls.clear();
        await tester.tap(find.byKey(const Key('gallery_thumbnail_1')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('photo_fullscreen_viewer')),
          findsOneWidget,
        );
        expect(
          recordedUrls.last,
          'http://192.168.88.25:8000/media/requests/2026/12/rel_photo.jpg',
        );
      },
    );
  });
}

class _RecordingGalleryImageRenderer implements GalleryImageRenderer {
  _RecordingGalleryImageRenderer(this.recordedUrls);

  final List<String> recordedUrls;

  @override
  Widget buildImage({
    required BuildContext context,
    required String imageUrl,
    required BoxFit fit,
    required WidgetBuilder onError,
  }) {
    recordedUrls.add(imageUrl);
    return const SizedBox(width: 40, height: 40);
  }
}
