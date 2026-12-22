import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/services/api_service.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/app_button.dart';
import '../core/widgets/comparison_slider.dart';
import '../core/widgets/drawing_canvas.dart';
import '../models/api_models.dart';
import '../providers/settings_provider.dart';

class RestorationScreen extends StatefulWidget {
  const RestorationScreen({super.key, this.initialPhoto});

  final Uint8List? initialPhoto;

  @override
  State<RestorationScreen> createState() => _RestorationScreenState();
}

class _RestorationScreenState extends State<RestorationScreen> {
  final GlobalKey<MaskDrawingCanvasState> _canvasKey = GlobalKey<MaskDrawingCanvasState>();
  final ImagePicker _picker = ImagePicker();

  Uint8List? _imageBytes;
  RestorationResult? _result;
  List<RestorationResult>? _historyRecords;
  bool _isLoading = false;
  bool _isHistoryLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _imageBytes = widget.initialPhoto;
    _loadHistory();
  }

  Future<void> _pickImageFromGallery() async {
    try {
      final XFile? file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 95);
      if (file != null) {
        final Uint8List bytes = await file.readAsBytes();
        setState(() {
          _imageBytes = bytes;
          _result = null;
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() => _errorMessage = 'Failed to select image from gallery: $e');
    }
  }

  Future<void> _loadHistory() async {
    setState(() => _isHistoryLoading = true);
    try {
      final HeritageApi api = context.read<AppSettings>().api;
      final List<RestorationResult> records = await api.getRestorations();
      setState(() {
        _historyRecords = records;
        _isHistoryLoading = false;
      });
    } catch (_) {
      setState(() => _isHistoryLoading = false);
    }
  }

  Future<void> _runRestoration() async {
    if (_imageBytes == null) {
      setState(() => _errorMessage = 'Please select a Stone Chariot photograph first.');
      return;
    }

    final MaskDrawingCanvasState? canvasState = _canvasKey.currentState;
    if (canvasState == null || !canvasState.hasMask) {
      setState(() => _errorMessage = 'Please mark the damaged or missing region on the canvas first.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Decode image size
      final Image image = Image.memory(_imageBytes!);
      final Completer<Size> completer = Completer<Size>();
      image.image.resolve(const ImageConfiguration()).addListener(
        ImageStreamListener((ImageInfo info, bool _) {
          completer.complete(Size(info.image.width.toDouble(), info.image.height.toDouble()));
        }),
      );
      final Size imgSize = await completer.future;

      // Display size for canvas scale mapping
      const Size displaySize = Size(400, 300);

      // Export 8-bit binary PNG mask bytes
      final Uint8List maskBytes = await canvasState.exportMaskPng(
        imgSize.width.toInt(),
        imgSize.height.toInt(),
        displaySize,
      );

      final HeritageApi api = context.read<AppSettings>().api;
      final RestorationResult result = await api.restoreImage(
        _imageBytes!,
        maskBytes,
        filename: 'stone_chariot.jpg',
        description: 'Flutter App Restoration',
      );

      setState(() {
        _result = result;
        _isLoading = false;
      });

      _loadHistory();
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = e is ApiException ? e.message : 'Restoration failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Image Restoration (LaMa)'),
        backgroundColor: AppColors.sandstoneLight,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Header Banner
                Card(
                  color: AppColors.sandstoneLight,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Stone Chariot Image Inpainting',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.terracotta),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Mark damaged, worn, or missing structural areas on the photograph. '
                          'The pretrained LaMa Fast Fourier Convolution network will restore the masked region using CPU PyTorch inference.',
                          style: TextStyle(fontSize: 13, color: Colors.black87),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Error Banner
                if (_errorMessage != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEBEE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.terracotta),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.error_outline, color: AppColors.terracotta),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_errorMessage!, style: const TextStyle(color: AppColors.terracotta, fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Action Bar: Select Photo
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppButton(
                        label: _imageBytes == null ? 'Select Photograph from Gallery' : 'Change Photograph',
                        icon: Icons.photo_library,
                        style: AppButtonStyle.secondary,
                        onPressed: _isLoading ? null : _pickImageFromGallery,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Canvas OR Result Display
                if (_imageBytes != null && _result == null) ...<Widget>[
                  MaskDrawingCanvas(
                    key: _canvasKey,
                    imageBytes: _imageBytes!,
                    onCanvasChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  if (_isLoading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          children: <Widget>[
                            CircularProgressIndicator(color: AppColors.terracotta),
                            SizedBox(height: 12),
                            Text('Restoring damaged image with LaMa CPU PyTorch model...', style: TextStyle(color: Colors.black87, fontSize: 13)),
                          ],
                        ),
                      ),
                    )
                  else
                    AppButton(
                      label: 'Restore Image with LaMa AI',
                      icon: Icons.auto_fix_high,
                      onPressed: _runRestoration,
                    ),
                ] else if (_result != null && _imageBytes != null) ...<Widget>[
                  // Side-by-Side Draggable Comparison View
                  const Text(
                    'Restoration Result (Drag slider to compare)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                  const SizedBox(height: 8),

                  ComparisonSlider(
                    before: Image.memory(_imageBytes!, fit: BoxFit.cover),
                    after: Image.network(_result!.restoredImageUrl, fit: BoxFit.cover),
                    beforeLabel: 'Original Photo',
                    afterLabel: 'LaMa Restored',
                  ),
                  const SizedBox(height: 12),

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Method: ${_result!.restorationMethod}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text('CPU Processing Time: ${_result!.processingTimeSeconds.toStringAsFixed(2)}s', style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 4),
                          const Text('Visual AI inpainting indicator — preserves original photograph', style: TextStyle(fontSize: 12, color: Colors.black54)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  AppButton(
                    label: 'Mark Another Region / Retry',
                    icon: Icons.refresh,
                    style: AppButtonStyle.secondary,
                    onPressed: () => setState(() => _result = null),
                  ),
                ],

                const SizedBox(height: 24),

                // Restoration History Section
                const Text(
                  'Restoration History',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                const SizedBox(height: 8),

                if (_isHistoryLoading)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else if (_historyRecords == null || _historyRecords!.isEmpty)
                  const Text('No previous restoration records found.', style: TextStyle(color: Colors.black54, fontSize: 13))
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _historyRecords!.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (BuildContext context, int index) {
                      final RestorationResult rec = _historyRecords![index];
                      return ListTile(
                        leading: const Icon(Icons.auto_fix_normal, color: AppColors.terracotta),
                        title: Text('Restoration #${rec.id} (${rec.originalFilename})'),
                        subtitle: Text('${rec.restorationMethod} • ${rec.processingTimeSeconds.toStringAsFixed(2)}s'),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                        onTap: () {
                          setState(() {
                            _result = rec;
                          });
                        },
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
