import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/app_toast.dart';

class FaceCaptureScreen extends StatefulWidget {
  const FaceCaptureScreen({super.key});
  @override
  State<FaceCaptureScreen> createState() => _FaceCaptureScreenState();
}

class _FaceCaptureScreenState extends State<FaceCaptureScreen> {
  CameraController? _controller;
  bool _captured = false;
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
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.takePicture();
      if (mounted) {
        setState(() => _captured = true);
        context.toastSuccess('Face photo captured successfully.',
            title: 'Photo captured');
      }
    } catch (_) {
      if (mounted) {
        context.toastError('Could not take the photo. Please try again.',
            title: 'Capture failed');
      }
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
                    onPressed: _capture,
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Capture Face')),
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
