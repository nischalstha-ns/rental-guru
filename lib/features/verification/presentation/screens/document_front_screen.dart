import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../domain/providers/verification_provider.dart';

class DocumentFrontScreen extends StatelessWidget {
  const DocumentFrontScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const DocumentUploadScreen(isFront: true);
}

/// Shared front/back document upload. Web-safe: the picked image is read as
/// bytes and shown with Image.memory — no dart:io / Image.file.
class DocumentUploadScreen extends ConsumerStatefulWidget {
  final bool isFront;
  const DocumentUploadScreen({super.key, required this.isFront});

  @override
  ConsumerState<DocumentUploadScreen> createState() =>
      _DocumentUploadScreenState();
}

class _DocumentUploadScreenState extends ConsumerState<DocumentUploadScreen> {
  XFile? _image;
  Uint8List? _bytes;
  bool _loading = false;
  String? _error;
  final _picker = ImagePicker();

  String get _documentType =>
      GoRouterState.of(context).uri.queryParameters['type'] ??
      AppConstants.docTypeNationalId;

  Future<void> _pickImage(ImageSource source) async {
    try {
      final img = await _picker.pickImage(
          source: source, maxWidth: 1920, maxHeight: 1920);
      if (img == null) return;
      final bytes = await img.readAsBytes();
      if (!mounted) return;
      setState(() {
        _image = img;
        _bytes = bytes;
        _error = null;
      });
      context.toastSuccess(
          'Document ${widget.isFront ? 'front' : 'back'} photo selected. '
          'Tap continue to upload it.',
          title: 'Photo selected');
    } catch (e) {
      if (mounted) {
        final message =
            'Could not open the ${source == ImageSource.camera ? 'camera' : 'gallery'}. Please try again or choose the other option.';
        setState(() => _error = message);
        context.toastError(message,
            title:
                'Could not open ${source == ImageSource.camera ? 'camera' : 'gallery'}');
      }
    }
  }

  Future<void> _submit() async {
    final image = _image;
    final bytes = _bytes;
    if (image == null || bytes == null) return;
    final userId = ref.read(authStateProvider).value?.user?.id;
    if (userId == null) {
      setState(() => _error = 'Please sign in to upload documents.');
      context.toastWarning('Please sign in to upload documents.',
          title: 'Sign in required');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final name = image.name.toLowerCase();
    final mimeType = name.endsWith('.png')
        ? 'image/png'
        : name.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
    final result =
        await ref.read(verificationRepositoryProvider).uploadDocument(
              userId: userId,
              documentType: widget.isFront
                  ? _documentType
                  : AppConstants.docTypeCitizenshipBack,
              filePath: image.name,
              mimeType: mimeType,
              fileSize: bytes.length,
              bytes: bytes,
            );
    if (!mounted) return;
    result.fold(
      (l) {
        setState(() {
          _error = ErrorMapper.friendly(l);
          _loading = false;
        });
        context.toastError(ErrorMapper.friendly(l),
            title: 'Document upload failed');
      },
      (_) {
        setState(() => _loading = false);
        ref.invalidate(authStateProvider);
        context.toastSuccess(
            'Document ${widget.isFront ? 'front' : 'back'} uploaded successfully.',
            title: 'Document uploaded');
        if (widget.isFront) {
          context.push(
              '${RouteName.documentBackUpload}?type=${Uri.encodeQueryComponent(_documentType)}');
        } else {
          context.push(RouteName.faceCapture);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.isFront ? 'front' : 'back';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
          title: Text('Upload Document ${widget.isFront ? 'Front' : 'Back'}')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text('Take a clear photo of the $side side of your document',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8)),
                child: Text(_error!),
              ),
            if (_bytes != null)
              GestureDetector(
                onTap: () => setState(() {
                  _image = null;
                  _bytes = null;
                }),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(_bytes!, height: 200, fit: BoxFit.cover),
                ),
              ),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                  child: FilledButton.icon(
                      onPressed: _loading
                          ? null
                          : () => _pickImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Camera'))),
              const SizedBox(width: 12),
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () => _pickImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library),
                      label: const Text('Gallery'))),
            ]),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _bytes == null || _loading ? null : _submit,
              child: _loading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(widget.isFront
                      ? 'Continue to Document Back'
                      : 'Continue to Face Capture'),
            ),
          ]),
        ),
      ),
    );
  }
}
