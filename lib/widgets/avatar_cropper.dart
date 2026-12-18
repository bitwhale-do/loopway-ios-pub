import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// 上传形象裁剪页：正方形取景，支持拖动与缩放，输出 512×512 PNG。
/// 不依赖第三方裁剪 SDK，避免新增原生权限与 Android 兼容性问题。
class AvatarCropperPage extends StatefulWidget {
  const AvatarCropperPage({super.key, required this.file});

  final XFile file;

  @override
  State<AvatarCropperPage> createState() => _AvatarCropperPageState();
}

class _AvatarCropperPageState extends State<AvatarCropperPage> {
  ui.Image? _image;
  double _zoom = 1;
  Offset _offset = Offset.zero;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.file.path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() => _image = frame.image);
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List?>(null);
    }
  }

  double _side(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return w < 400 ? w - 40 : 360.0;
  }

  double _scale(double side) {
    final img = _image;
    if (img == null) return 1;
    final base = side / img.width > side / img.height ? side / img.width : side / img.height;
    return base * _zoom;
  }

  Offset _clamp(Offset value, double side) {
    final img = _image;
    if (img == null) return Offset.zero;
    final scale = _scale(side);
    final w = img.width * scale;
    final h = img.height * scale;
    final dx = w <= side ? (side - w) / 2 : value.dx.clamp(side - w, 0.0);
    final dy = h <= side ? (side - h) / 2 : value.dy.clamp(side - h, 0.0);
    return Offset(dx, dy);
  }

  Future<void> _save(double side) async {
    final img = _image;
    if (img == null || _saving) return;
    setState(() => _saving = true);
    try {
      final scale = _scale(side);
      final src = Rect.fromLTWH(-_offset.dx / scale, -_offset.dy / scale, side / scale, side / scale);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        img,
        src,
        Rect.fromLTWH(0, 0, 512, 512),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(512, 512);
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List?>(data?.buffer.asUint8List());
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('裁剪失败，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = _side(context);
    final img = _image;
    return Scaffold(
      backgroundColor: const Color(0xFF070B12),
      appBar: AppBar(
        title: const Text('裁剪形象'),
        backgroundColor: const Color(0xFF0D1420),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop<Uint8List?>(null),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: _saving ? null : () => unawaited(_save(side)),
            child: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('使用此头像'),
          ),
        ],
      ),
      body: img == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: <Widget>[
                  GestureDetector(
                    onPanUpdate: (details) => setState(() => _offset = _clamp(_offset + details.delta, side)),
                    child: SizedBox(
                      width: side,
                      height: side,
                      child: CustomPaint(painter: _CropPainter(img, _scale(side), _offset, side)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('拖动图片调整位置，下方滑杆缩放',
                      style: TextStyle(fontSize: 12, color: Color(0xFF93A4B5))),
                  Slider(
                    value: _zoom,
                    min: 1,
                    max: 3,
                    onChanged: (v) => setState(() {
                      _zoom = v;
                      _offset = _clamp(_offset, side);
                    }),
                  ),
                  const SizedBox(height: 8),
                  const Text('通过后才会显示为你的头像；上传原图仅供审核。',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B8299))),
                ],
              ),
            ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.scale, this.offset, this.side);

  final ui.Image image;
  final double scale;
  final Offset offset;
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, side, side));
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(offset.dx, offset.dy, image.width * scale, image.height * scale),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();

    final grid = Paint()
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(side / 3, 0), Offset(side / 3, side), grid);
    canvas.drawLine(Offset(side * 2 / 3, 0), Offset(side * 2 / 3, side), grid);
    canvas.drawLine(Offset(0, side / 3), Offset(side, side / 3), grid);
    canvas.drawLine(Offset(0, side * 2 / 3), Offset(side, side * 2 / 3), grid);
    canvas.drawRect(
      Rect.fromLTWH(0.5, 0.5, side - 1, side - 1),
      Paint()
        ..color = const Color(0xFFB8FF5C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) =>
      old.image != image || old.scale != scale || old.offset != offset || old.side != side;
}
