import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum DrawingTool { brush, eraser }

class DrawnLine {
  const DrawnLine({
    required this.points,
    required this.tool,
    required this.strokeWidth,
  });

  final List<Offset> points;
  final DrawingTool tool;
  final double strokeWidth;
}

class MaskDrawingCanvas extends StatefulWidget {
  const MaskDrawingCanvas({
    super.key,
    required this.imageBytes,
    required this.onCanvasChanged,
    this.initialStrokeWidth = 24.0,
  });

  final Uint8List imageBytes;
  final VoidCallback onCanvasChanged;
  final double initialStrokeWidth;

  @override
  State<MaskDrawingCanvas> createState() => MaskDrawingCanvasState();
}

class MaskDrawingCanvasState extends State<MaskDrawingCanvas> {
  final List<DrawnLine> _lines = <DrawnLine>[];
  DrawingTool _currentTool = DrawingTool.brush;
  late double _strokeWidth = widget.initialStrokeWidth;

  void setTool(DrawingTool tool) => setState(() => _currentTool = tool);

  void setStrokeWidth(double width) => setState(() => _strokeWidth = width);

  void clearCanvas() {
    setState(() => _lines.clear());
    widget.onCanvasChanged();
  }

  bool get hasMask => _lines.isNotEmpty;

  void _onPanStart(DragStartDetails details, BoxConstraints constraints) {
    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final Offset localPos = renderBox.globalToLocal(details.globalPosition);

    setState(() {
      _lines.add(
        DrawnLine(
          points: <Offset>[localPos],
          tool: _currentTool,
          strokeWidth: _strokeWidth,
        ),
      );
    });
    widget.onCanvasChanged();
  }

  void _onPanUpdate(DragUpdateDetails details, BoxConstraints constraints) {
    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final Offset localPos = renderBox.globalToLocal(details.globalPosition);

    if (_lines.isNotEmpty) {
      setState(() {
        _lines.last.points.add(localPos);
      });
      widget.onCanvasChanged();
    }
  }

  /// Exports 8-bit binary PNG mask bytes matching target image dimensions [targetW] x [targetH].
  /// White (255) = inpaint/restore region, Black (0) = preserve region.
  Future<Uint8List> exportMaskPng(int targetW, int targetH, Size displaySize) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder, Rect.fromLTWH(0, 0, targetW.toDouble(), targetH.toDouble()));

    // Fill background with pure black (0, 0, 0, 255)
    final Paint bgPaint = Paint()..color = const Color(0xFF000000);
    canvas.drawRect(Rect.fromLTWH(0, 0, targetW.toDouble(), targetH.toDouble()), bgPaint);

    final double scaleX = targetW / displaySize.width;
    final double scaleY = targetH / displaySize.height;

    for (final DrawnLine line in _lines) {
      if (line.points.isEmpty) continue;

      final bool isEraser = line.tool == DrawingTool.eraser;
      final Paint paint = Paint()
        ..color = isEraser ? const Color(0xFF000000) : const Color(0xFFFFFFFF)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = line.strokeWidth * ((scaleX + scaleY) / 2)
        ..style = PaintingStyle.stroke;

      if (line.points.length == 1) {
        final Offset pt = Offset(line.points.first.dx * scaleX, line.points.first.dy * scaleY);
        canvas.drawCircle(pt, (line.strokeWidth / 2) * scaleX, paint..style = PaintingStyle.fill);
      } else {
        final Path path = Path();
        path.moveTo(line.points.first.dx * scaleX, line.points.first.dy * scaleY);
        for (int i = 1; i < line.points.length; i++) {
          path.lineTo(line.points[i].dx * scaleX, line.points[i].dy * scaleY);
        }
        canvas.drawPath(path, paint);
      }
    }

    final ui.Picture picture = recorder.endRecording();
    final ui.Image img = await picture.toImage(targetW, targetH);
    final ByteData? pngBytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return pngBytes!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        // Drawing Controls Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.sandstoneLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  ChoiceChip(
                    label: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.brush, size: 16),
                        SizedBox(width: 4),
                        Text('Brush'),
                      ],
                    ),
                    selected: _currentTool == DrawingTool.brush,
                    onSelected: (_) => setTool(DrawingTool.brush),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.cleaning_services, size: 16),
                        SizedBox(width: 4),
                        Text('Eraser'),
                      ],
                    ),
                    selected: _currentTool == DrawingTool.eraser,
                    onSelected: (_) => setTool(DrawingTool.eraser),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: AppColors.terracotta),
                    tooltip: 'Clear mask',
                    onPressed: _lines.isEmpty ? null : clearCanvas,
                  ),
                ],
              ),
              Row(
                children: <Widget>[
                  const Text('Size:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  Expanded(
                    child: Slider(
                      value: _strokeWidth,
                      min: 8.0,
                      max: 60.0,
                      activeColor: AppColors.terracotta,
                      onChanged: setStrokeWidth,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Interactive Canvas Layer
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: GestureDetector(
                  onPanStart: (DragStartDetails d) => _onPanStart(d, constraints),
                  onPanUpdate: (DragUpdateDetails d) => _onPanUpdate(d, constraints),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      Image.memory(widget.imageBytes, fit: BoxFit.cover, gaplessPlayback: true),
                      CustomPaint(
                        painter: _CanvasPainter(lines: _lines),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CanvasPainter extends CustomPainter {
  _CanvasPainter({required this.lines});

  final List<DrawnLine> lines;

  @override
  void paint(Canvas canvas, Size size) {
    for (final DrawnLine line in lines) {
      if (line.points.isEmpty) continue;

      final bool isEraser = line.tool == DrawingTool.eraser;
      final Paint paint = Paint()
        ..color = isEraser ? Colors.black.withOpacity(0.7) : AppColors.terracotta.withOpacity(0.65)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = line.strokeWidth
        ..style = PaintingStyle.stroke;

      if (line.points.length == 1) {
        canvas.drawCircle(line.points.first, line.strokeWidth / 2, paint..style = PaintingStyle.fill);
      } else {
        final Path path = Path();
        path.moveTo(line.points.first.dx, line.points.first.dy);
        for (int i = 1; i < line.points.length; i++) {
          path.lineTo(line.points[i].dx, line.points[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CanvasPainter oldDelegate) => true;
}
