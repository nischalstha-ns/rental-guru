import 'package:flutter/material.dart';

import 'document_front_screen.dart';

class DocumentBackScreen extends StatelessWidget {
  const DocumentBackScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const DocumentUploadScreen(isFront: false);
}
