import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../domain/providers/verification_provider.dart';

/// Captures a live face photo and uploads it to the private
/// user-documents bucket as `live_face_photo` for admin review.
/// (Automated face matching, if enabled, runs server-side in the
/// face-verify Edge Function; this screen never claims a match.)
class FaceCaptureScreen extends ConsumerStatefulWidget {
  const FaceCaptureScreen({super.key});
  @override
  ConsumerState<FaceCaptureScreen> createState() => _FaceCaptureScreenState();
}

class _FaceCaptureScreenState extends ConsumerState<FaceCaptureScreen> {
  CameraController? _controller;
  bool _captured = false;
  bool _uploading = false;
  bool _initializing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw StateError('No camera found');
      }
      // Prefer the front camera for a face photo when available.
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(camera, ResolutionPreset.high);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } catch (_) {
      // No camera / permission denied / unsupported on this browser.
      if (mounted) {
        setState(() {
          _initializing = false;
          _error =
              'Camera is not available on this device or permission was denied. '
              'You can continue — an admin can still review your documents.';
        });
        context.toastWarning(_error!, title: 'Camera unavailable');
      }
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _uploading) {
      return;
    }
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      context.toastError('Please sign in to upload your face photo.',
          title: 'Sign in required');
      return;
    }
    setState(() => _uploading = true);
    try {
      final photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      final result =
          await ref.read(verificationRepositoryProvider).uploadDocument(
                userId: uid,
                documentType: AppConstants.docTypeLiveFacePhoto,
                filePath: photo.name,
                mimeType: 'image/jpeg',
                fileSize: bytes.length,
                bytes: bytes,
              );
      if (!mounted) return;
      result.fold(
        (failure) => context.toastError(ErrorMapper.friendly(failure),
            title: 'Face photo upload failed'),
        (_) {
          setState(() => _captured = true);
          ref.invalidate(authStateProvider);
          context.toastSuccess('Face photo saved privately for admin review.',
              title: 'Photo captured');
        },
      );
    } catch (_) {
      if (mounted) {
        context.toastError('Could not take the photo. Please try again.',
            title: 'Capture failed');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _controller == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Face Capture')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.no_photography_outlined, size: 56),
              const SizedBox(height: 16),
              Text(_error ?? 'Camera is not available.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.push(RouteName.reviewSubmission),
                child: const Text('Continue to Review'),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Face Capture')),
      body: Stack(children: [
        Positioned.fill(child: CameraPreview(_controller!)),
        Positioned(
          bottom: 32,
          left: 0,
          right: 0,
          child: Center(
            child: Column(children: [
              if (!_captured)
                FilledButton.icon(
                    onPressed: _uploading ? null : _capture,
                    icon: const Icon(Icons.camera_alt),
                    label: Text(_uploading ? 'Saving…' : 'Capture Face')),
              if (_captured)
                FilledButton(
                    onPressed: () => context.push(RouteName.reviewSubmission),
                    child: const Text('Review Submission')),
            ]),
          ),
        ),
      ]),
    );
  }
}
