import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// لوحة توقيع بالإصبع أو القلم (للآيباد والموبايل) — تُصدّر PNG شفاف
class SignaturePad extends StatefulWidget {
  const SignaturePad({super.key, required this.controller, this.height = 200});
  final SignatureController controller;
  final double height;
  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class SignatureController extends ChangeNotifier {
  final List<List<Offset>> strokes = [];
  Size size = Size.zero;
  bool get isEmpty => strokes.every((s) => s.length < 2);

  void clear() {
    strokes.clear();
    notifyListeners();
  }

  void start(Offset p) {
    strokes.add([p]);
    notifyListeners();
  }

  void extend(Offset p) {
    if (strokes.isEmpty) return start(p);
    strokes.last.add(p);
    notifyListeners();
  }

  /// صورة التوقيع بخلفية شفافة وبدقة مضاعفة
  Future<Uint8List?> toPng({double scale = 2}) async {
    if (isEmpty || size.isEmpty) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    _paint(canvas, strokes, const Color(0xFF1B2B2A));
    final img = await recorder.endRecording().toImage((size.width * scale).ceil(), (size.height * scale).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

void _paint(Canvas canvas, List<List<Offset>> strokes, Color color) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 2.6
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final s in strokes) {
    if (s.length < 2) continue;
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (var i = 1; i < s.length; i++) {
      final mid = Offset((s[i - 1].dx + s[i].dx) / 2, (s[i - 1].dy + s[i].dy) / 2);
      path.quadraticBezierTo(s[i - 1].dx, s[i - 1].dy, mid.dx, mid.dy);
    }
    path.lineTo(s.last.dx, s.last.dy);
    canvas.drawPath(path, paint);
  }
}

class _SignaturePadState extends State<SignaturePad> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = widget.controller;
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.colorScheme.outlineVariant, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          c.size = Size(box.maxWidth, box.maxHeight);
          return Stack(
            children: [
              Positioned(left: 24, right: 24, bottom: 40, child: Container(height: 1, color: Colors.black26)),
              if (c.isEmpty)
                const Center(
                  child: Text('وقّع هنا', style: TextStyle(color: Colors.black38, fontSize: 18)),
                ),
              GestureDetector(
                onPanStart: (d) => c.start(d.localPosition),
                onPanUpdate: (d) => c.extend(d.localPosition),
                child: CustomPaint(painter: _Painter(c.strokes), size: Size.infinite),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.strokes);
  final List<List<Offset>> strokes;
  @override
  void paint(Canvas canvas, Size size) => _paint(canvas, strokes, const Color(0xFF1B2B2A));
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
