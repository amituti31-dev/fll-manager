import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/image_source_picker.dart';

// ─── Main screen ──────────────────────────────────────
class StrategyBoardScreen extends StatelessWidget {
  const StrategyBoardScreen({super.key});

  static Future<void> showAddDialog(BuildContext context) async {
    final prov = context.read<AppProvider>();
    if (!prov.isAdmin) return; // only mentors create boards (also enforced in firestore.rules)
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _NewBoardDialog(),
    );
    if (result == null || !context.mounted) return;

    final board = StrategyBoard(
      id: DateTime.now().millisecondsSinceEpoch,
      title: result['title'] as String,
      backgroundBase64: result['bg'] as String?,
      strokes: [],
      date: DateTime.now().toIso8601String().split('T')[0],
      author: prov.currentUser?.name ?? '',
    );
    await prov.addStrategyBoard(board);
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => _BoardEditor(board: board),
        fullscreenDialog: true,
      ));
    }
  }

  void _openEditor(BuildContext context, StrategyBoard board) {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => _BoardEditor(board: board),
      fullscreenDialog: true,
    ));
  }

  Future<void> _confirmDelete(BuildContext context, AppProvider prov, StrategyBoard board) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('מחק לוח', style: TextStyle(color: AppColors.textPrimary)),
        content: Text('למחוק את "${board.title}"?',
            style: TextStyle(color: AppColors.textSecondary)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('ביטול')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('מחק', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) await prov.deleteStrategyBoard(board.id);
  }

  Widget _addButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => StrategyBoardScreen.showAddDialog(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.accent.withAlpha(30),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('➕ לוח חדש',
                style: TextStyle(fontSize: 13, color: AppColors.accent, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<AppProvider>();
    final boards = prov.strategyBoards;

    if (boards.isEmpty) {
      return Column(children: [
        if (prov.isAdmin) _addButton(context),
        Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🗺️', style: TextStyle(fontSize: 48)),
          const SizedBox(height: 12),
          Text('אין לוחות אסטרטגיה',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 15)),
          const SizedBox(height: 6),
          Text(prov.isAdmin ? 'לחץ "➕ לוח חדש" למעלה' : 'מנטור יכול ליצור לוח',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 12)),
        ]))),
      ]);
    }

    return Column(children: [
      if (prov.isAdmin) _addButton(context),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.85,
          ),
          itemCount: boards.length,
          itemBuilder: (_, i) => _BoardCard(
            board: boards[i],
            onTap: () => _openEditor(context, boards[i]),
            onLongPress: () { if (prov.isAdmin) _confirmDelete(context, prov, boards[i]); },
          ),
        ),
      ),
    ]);
  }
}

// ─── Board card ───────────────────────────────────────
class _BoardCard extends StatelessWidget {
  final StrategyBoard board;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _BoardCard({required this.board, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.hardEdge,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: strategyBoardAspect,
                child: Stack(fit: StackFit.expand, children: [
                  Container(color: const Color(0xFF1A2235)),
                  if (board.backgroundBase64 != null)
                    Image.memory(decodeImageDataUrl(board.backgroundBase64!), fit: BoxFit.contain),
                  CustomPaint(painter: StrategyPainter(strokes: board.strokes, runs: board.runs)),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(board.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary)),
              const SizedBox(height: 2),
              Text('${board.author} · ${board.date}${board.runs.isEmpty ? '' : ' · 🏁 ${board.runs.length}'}',
                  style: TextStyle(fontSize: 10, color: AppColors.textTertiary)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ─── New board dialog ─────────────────────────────────
class _NewBoardDialog extends StatefulWidget {
  const _NewBoardDialog();

  @override
  State<_NewBoardDialog> createState() => _NewBoardDialogState();
}

class _NewBoardDialogState extends State<_NewBoardDialog> {
  final _titleCtrl = TextEditingController();
  String? _bgBase64;
  bool _picking = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    setState(() => _picking = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, maxHeight: 1400, imageQuality: 70);
      if (file != null) {
        final bytes = await file.readAsBytes();
        setState(() => _bgBase64 = encodeImageDataUrl(bytes));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.read<AppProvider>().isAdmin;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text('לוח אסטרטגיה חדש', style: TextStyle(color: AppColors.textPrimary)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _titleCtrl,
          autofocus: true,
          style: TextStyle(color: AppColors.textPrimary),
          decoration: const InputDecoration(hintText: 'שם הלוח (למשל: הרצה 1)'),
        ),
        const SizedBox(height: 12),
        if (isAdmin)
          OutlinedButton.icon(
            onPressed: _picking ? null : _pickImage,
            icon: _picking
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_bgBase64 == null ? Icons.image_outlined : Icons.check_circle_outline,
                    color: _bgBase64 == null ? AppColors.textSecondary : AppColors.accent2),
            label: Text(
              _bgBase64 == null ? 'העלה תמונת לוח מטלות' : 'תמונה נבחרה ✓',
              style: TextStyle(color: _bgBase64 == null ? AppColors.textSecondary : AppColors.accent2),
            ),
          )
        else
          Text('רק מנטור יכול להעלות תמונת רקע',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 12)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ביטול')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent),
          onPressed: () {
            final title = _titleCtrl.text.trim();
            if (title.isEmpty) return;
            Navigator.pop(context, {'title': title, 'bg': _bgBase64});
          },
          child: const Text('צור'),
        ),
      ],
    );
  }
}

// ─── Geometry (same as web: strategy.js) ──────────────
// "Board units": x scaled by the aspect ratio, so distances and angles are
// the same in both directions. Points are stored as board fractions.
Offset _u(Offset p) => Offset(p.dx * strategyBoardAspect, p.dy);
Offset _f(Offset p) => Offset((p.dx / strategyBoardAspect).clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0));

double _segDist(Offset p, Offset a, Offset b) {
  final d = b - a;
  final l2 = d.dx * d.dx + d.dy * d.dy;
  final t = l2 == 0 ? 0.0 : (((p.dx - a.dx) * d.dx + (p.dy - a.dy) * d.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + d * t)).distance;
}

// Douglas–Peucker: keep only the points needed to stay within eps of the path.
List<Offset> _simplify(List<Offset> pts, double eps) {
  if (pts.length < 3) return List.of(pts);
  var idx = 0;
  var max = 0.0;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = _segDist(pts[i], pts.first, pts.last);
    if (d > max) { max = d; idx = i; }
  }
  if (max <= eps) return [pts.first, pts.last];
  final a = _simplify(pts.sublist(0, idx + 1), eps);
  final b = _simplify(pts.sublist(idx), eps);
  return [...a.sublist(0, a.length - 1), ...b];
}

// Corners of a closed shape (drops vertices lying between their neighbours).
List<Offset> _corners(List<Offset> pts, double eps) {
  var c = _simplify(pts, eps);
  if (c.length > 2 && (c.first - c.last).distance < eps * 2) c = c.sublist(0, c.length - 1);
  var changed = true;
  while (changed && c.length > 3) {
    changed = false;
    for (var i = 0; i < c.length; i++) {
      final prev = c[(i - 1 + c.length) % c.length], next = c[(i + 1) % c.length];
      if (_segDist(c[i], prev, next) < eps) { c.removeAt(i); changed = true; break; }
    }
  }
  return c;
}

// Snap a nearly horizontal/vertical/45° segment exactly onto that angle.
Offset _snapLine(Offset a, Offset b) {
  final ang = math.atan2(b.dy - a.dy, b.dx - a.dx), len = (b - a).distance;
  const step = math.pi / 4;
  final snapped = (ang / step).round() * step;
  if ((ang - snapped).abs() > 5 * math.pi / 180) return b;
  return a + Offset(math.cos(snapped) * len, math.sin(snapped) * len);
}

/// Turns a hand-drawn stroke (board fractions) into a clean shape, or null to
/// keep it as drawn. Same rules as web's sbRecognize().
({String type, List<Offset> pts})? recognizeShape(List<Offset> fracPts) {
  if (fracPts.length < 5) return null;
  final p = fracPts.map(_u).toList();
  final minX = p.map((e) => e.dx).reduce(math.min), maxX = p.map((e) => e.dx).reduce(math.max);
  final minY = p.map((e) => e.dy).reduce(math.min), maxY = p.map((e) => e.dy).reduce(math.max);
  final w = maxX - minX, h = maxY - minY, diag = math.sqrt(w * w + h * h);
  if (diag < 0.03) return null;
  var len = 0.0;
  for (var i = 1; i < p.length; i++) { len += (p[i] - p[i - 1]).distance; }
  final closed = (p.first - p.last).distance < 0.22 * diag && len > 1.8 * diag;
  if (!closed) {
    final s = _simplify(p, math.max(0.012, 0.045 * diag));
    if (s.length == 2) return (type: 'line', pts: [p.first, _snapLine(p.first, p.last)].map(_f).toList());
    if (s.length <= 5) return (type: 'poly', pts: s.map(_f).toList());
    return null;
  }
  final eps = math.max(0.012, 0.07 * diag);
  final corners = _corners(p, eps);
  double edge(Offset q) => [ (q.dx - minX).abs(), (q.dx - maxX).abs(), (q.dy - minY).abs(), (q.dy - maxY).abs() ].reduce(math.min);
  final rectErr = p.fold<double>(0, (a, q) => a + edge(q)) / p.length / math.max(0.001, math.min(w, h));
  if (corners.length == 4 && rectErr < 0.09) {
    return (type: 'rect', pts: [Offset(minX, minY), Offset(maxX, minY), Offset(maxX, maxY), Offset(minX, maxY), Offset(minX, minY)].map(_f).toList());
  }
  final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, rx = w / 2, ry = h / 2;
  if (rx > 0.005 && ry > 0.005) {
    final ellErr = p.fold<double>(0, (a, q) {
      final dx = (q.dx - cx) / rx, dy = (q.dy - cy) / ry;
      return a + (math.sqrt(dx * dx + dy * dy) - 1).abs();
    }) / p.length;
    if (ellErr < 0.13) {
      return (type: 'ellipse', pts: [
        for (var i = 0; i <= 48; i++)
          _f(Offset(cx + rx * math.cos(i / 48 * math.pi * 2), cy + ry * math.sin(i / 48 * math.pi * 2))),
      ]);
    }
  }
  if (corners.length >= 3 && corners.length <= 6) return (type: 'poly', pts: [...corners, corners.first].map(_f).toList());
  return null;
}

// ─── Painter (editor + thumbnails) ────────────────────
class StrategyPainter extends CustomPainter {
  final List<DrawnStroke> strokes;
  final List<BoardRun> runs;
  final Set<int> hidden;
  final List<Offset> routeDots;
  const StrategyPainter({required this.strokes, this.runs = const [], this.hidden = const {}, this.routeDots = const []});

  static bool visible(DrawnStroke s, Set<int> hidden) => s.run == null || !hidden.contains(s.run);

  @override
  void paint(Canvas canvas, Size size) {
    final list = strokes.where((s) => visible(s, hidden)).toList();
    for (final s in list) {
      _paintStroke(canvas, size, s);
    }
    _paintTags(canvas, size, list);
    final dot = Paint()..color = Colors.white;
    for (final d in routeDots) {
      canvas.drawCircle(Offset(d.dx * size.width, d.dy * size.height), math.max(3, size.width * 0.004), dot);
    }
  }

  // Points are fractions of the board; width is ‰ of the board width.
  void _paintStroke(Canvas canvas, Size size, DrawnStroke s) {
    if (s.points.isEmpty) return;
    final pts = s.points.map((p) => Offset(p.x * size.width, p.y * size.height)).toList();
    final lw = math.max(1.0, s.width / 1000 * size.width);
    final color = Color(s.colorValue);
    if (pts.length == 1) {
      canvas.drawCircle(pts.first, lw / 2, Paint()..color = color);
      return;
    }
    // With arrows, the line stops under the last arrowhead so it doesn't poke past the tip.
    final line = List.of(pts);
    if (s.arrows) {
      final a = line[line.length - 2], b = line.last, d = (b - a).distance;
      final back = math.min(d, math.max(lw * 3.2, size.width * 0.016) * 0.6);
      if (d > 0) line[line.length - 1] = b - (b - a) / d * back;
    }
    final path = Path()..moveTo(line.first.dx, line.first.dy);
    for (final q in line.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..strokeWidth = lw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke);
    if (s.arrows) {
      final fill = Paint()..color = color;
      for (var i = 1; i < pts.length; i++) {
        _arrowHead(canvas, pts[i - 1], pts[i], lw, size.width, fill);
      }
    }
  }

  void _arrowHead(Canvas canvas, Offset a, Offset b, double lw, double w, Paint fill) {
    final l = math.max(lw * 3.2, w * 0.016);
    final ang = math.atan2(b.dy - a.dy, b.dx - a.dx);
    canvas.drawPath(Path()
      ..moveTo(b.dx, b.dy)
      ..lineTo(b.dx - l * math.cos(ang - 0.45), b.dy - l * math.sin(ang - 0.45))
      ..lineTo(b.dx - l * math.cos(ang + 0.45), b.dy - l * math.sin(ang + 0.45))
      ..close(), fill);
  }

  // A run's name as a tag at the start of its first stroke.
  void _paintTags(Canvas canvas, Size size, List<DrawnStroke> list) {
    final placed = <Rect>[];
    final fs = math.max(9.0, size.width * 0.02);
    for (final r in runs) {
      final first = list.where((s) => s.run == r.id && s.points.isNotEmpty).firstOrNull;
      if (first == null) continue;
      final bg = Color(r.colorValue);
      final tp = TextPainter(
        text: TextSpan(text: r.name, style: TextStyle(
          fontSize: fs, fontWeight: FontWeight.w700,
          color: bg.computeLuminance() > 0.45 ? const Color(0xFF111111) : Colors.white,
        )),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();
      final tw = tp.width + fs * 0.9, th = fs * 1.5;
      final x = (first.points.first.x * size.width - tw / 2).clamp(2.0, math.max(2.0, size.width - tw - 2)).toDouble();
      var y = (first.points.first.y * size.height - th - fs * 0.5).clamp(2.0, math.max(2.0, size.height - th - 2)).toDouble();
      var rect = Rect.fromLTWH(x, y, tw, th);
      while (placed.any((p) => p.overlaps(rect))) {
        y += th + 2;
        rect = Rect.fromLTWH(x, y, tw, th);
      }
      placed.add(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(th / 2)), Paint()..color = bg);
      tp.paint(canvas, Offset(x + (tw - tp.width) / 2, y + (th - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(StrategyPainter old) => true;
}

// ─── Board editor ─────────────────────────────────────
enum _Tool { pen, line, route, eraser }

class _BoardEditor extends StatefulWidget {
  final StrategyBoard board;
  const _BoardEditor({required this.board});

  @override
  State<_BoardEditor> createState() => _BoardEditorState();
}

class _BoardEditorState extends State<_BoardEditor> {
  static bool _shapes = true; // shape recognition — remembered while the app runs

  late List<DrawnStroke> _strokes;
  late List<BoardRun> _runs;
  List<Offset>? _current;      // stroke being drawn (board fractions)
  List<Offset>? _route;        // route being built, tap by tap
  _Tool _tool = _Tool.pen;
  int? _activeRun;
  final Set<int> _hidden = {};
  final List<(List<DrawnStroke>, List<BoardRun>)> _history = [], _redo = [];
  bool _erasedAny = false;
  bool _dirty = false;
  Color _penColor = const Color(0xFFFF4D6D);
  double _penWidth = 8.0; // ‰ of the board width
  bool _saving = false;
  Uint8List? _bgBytes;

  static const _palette = [
    Color(0xFFFF4D6D), Color(0xFF3D7FFF), Color(0xFF00D4A0),
    Color(0xFFF5C842), Color(0xFFFFFFFF), Color(0xFF111111),
  ];
  static const _runColors = [
    Color(0xFFFF4D6D), Color(0xFF3D7FFF), Color(0xFF00D4A0), Color(0xFFF5C842),
    Color(0xFF9C6FE4), Color(0xFFFF8C42), Color(0xFF00B8D9), Color(0xFFFF66C4),
  ];
  static const _hints = {
    _Tool.pen: 'ציור חופשי — עם 🪄 קו, מלבן, עיגול ומשולש מתיישרים לבד',
    _Tool.line: 'גררו לקו ישר (נצמד לאופקי / אנכי / 45°)',
    _Tool.route: 'הקישו נקודה אחרי נקודה · ✔ או הקשה על הנקודה האחרונה לסיום',
    _Tool.eraser: 'גררו על קו כדי למחוק אותו',
  };

  @override
  void initState() {
    super.initState();
    _strokes = List.of(widget.board.strokes);
    _runs = widget.board.runs.map((r) => BoardRun(id: r.id, name: r.name, colorValue: r.colorValue)).toList();
    if (widget.board.backgroundBase64 != null) {
      _bgBytes = decodeImageDataUrl(widget.board.backgroundBase64!);
    }
  }

  // ── History ──
  void _snapshot() {
    _history.add((List.of(_strokes), _copyRuns(_runs)));
    if (_history.length > 80) _history.removeAt(0);
    _redo.clear();
    _dirty = true;
  }
  List<BoardRun> _copyRuns(List<BoardRun> r) =>
      r.map((x) => BoardRun(id: x.id, name: x.name, colorValue: x.colorValue)).toList();
  void _restore((List<DrawnStroke>, List<BoardRun>) v) {
    _strokes = List.of(v.$1);
    _runs = _copyRuns(v.$2);
    if (_activeRun != null && !_runs.any((r) => r.id == _activeRun)) _activeRun = null;
    _dirty = true;
  }
  void _undo() => setState(() {
    if (_route != null) {
      _route!.removeLast();
      if (_route!.isEmpty) _route = null;
      return;
    }
    if (_history.isEmpty) return;
    _redo.add((List.of(_strokes), _copyRuns(_runs)));
    _restore(_history.removeLast());
  });
  void _redoAction() => setState(() {
    if (_redo.isEmpty) return;
    _history.add((List.of(_strokes), _copyRuns(_runs)));
    _restore(_redo.removeLast());
  });

  DrawnStroke _stroke(List<Offset> pts, {String? type, bool arrows = false}) => DrawnStroke(
    points: pts.map((o) => StrokePoint(o.dx, o.dy)).toList(),
    colorValue: _penColor.toARGB32(),
    width: _penWidth,
    type: type,
    arrows: arrows,
    run: _activeRun,
  );
  void _add(DrawnStroke s) { _snapshot(); _strokes.add(s); }

  // ── Gestures (positions → board fractions) ──
  Offset _norm(Offset p, Size box) =>
      Offset((p.dx / box.width).clamp(0.0, 1.0), (p.dy / box.height).clamp(0.0, 1.0));

  void _eraseAt(Offset frac, Size box) {
    Offset px(StrokePoint q) => Offset(q.x * box.width, q.y * box.height);
    final p = Offset(frac.dx * box.width, frac.dy * box.height);
    final before = _strokes.length;
    _strokes.removeWhere((s) {
      if (!StrategyPainter.visible(s, _hidden) || s.points.isEmpty) return false;
      final reach = 14 + s.width / 1000 * box.width / 2;
      final pts = s.points.map(px).toList();
      if (pts.length == 1) return (p - pts.first).distance <= reach;
      for (var i = 1; i < pts.length; i++) {
        if (_segDist(p, pts[i - 1], pts[i]) <= reach) return true;
      }
      return false;
    });
    if (_strokes.length != before) _erasedAny = true;
  }

  void _panStart(Offset pos, Size box) {
    if (_tool == _Tool.route) return;
    final f = _norm(pos, box);
    setState(() {
      if (_tool == _Tool.eraser) {
        _history.add((List.of(_strokes), _copyRuns(_runs)));
        _erasedAny = false;
        _eraseAt(f, box);
      } else {
        _current = [f];
      }
    });
  }

  void _panUpdate(Offset pos, Size box) {
    final f = _norm(pos, box);
    setState(() {
      if (_tool == _Tool.eraser) {
        _eraseAt(f, box);
      } else if (_current != null) {
        if (_tool == _Tool.line) {
          _current = [_current!.first, _f(_snapLine(_u(_current!.first), _u(f)))];
        } else {
          _current!.add(f);
        }
      }
    });
  }

  void _panEnd() {
    setState(() {
      if (_tool == _Tool.eraser) {
        if (_erasedAny) { _redo.clear(); _dirty = true; } else if (_history.isNotEmpty) { _history.removeLast(); }
        return;
      }
      final pts = _current;
      _current = null;
      if (pts == null) return;
      if (_tool == _Tool.line) {
        if (pts.length >= 2) _add(_stroke(pts, type: 'line'));
        return;
      }
      final shape = _shapes ? recognizeShape(pts) : null;
      _add(shape != null ? _stroke(shape.pts, type: shape.type) : _stroke(pts));
    });
  }

  void _tap(Offset pos, Size box) {
    final f = _norm(pos, box);
    if (_tool == _Tool.eraser) {
      setState(() {
        final snap = (List.of(_strokes), _copyRuns(_runs));
        _erasedAny = false;
        _eraseAt(f, box);
        if (_erasedAny) { _history.add(snap); _redo.clear(); _dirty = true; }
      });
      return;
    }
    if (_tool != _Tool.route) return;
    setState(() {
      if (_route == null) { _route = [f]; return; }
      final last = _route!.last;
      // A tap on the last point finishes the route.
      if (Offset((f.dx - last.dx) * box.width, (f.dy - last.dy) * box.height).distance < 22) {
        _finishRoute();
        return;
      }
      _route!.add(f);
    });
  }

  void _finishRoute() {
    final r = _route;
    _route = null;
    if (r != null && r.length >= 2) _add(_stroke(r, type: 'route', arrows: true));
  }

  void _setTool(_Tool t) => setState(() {
    if (_route != null && t != _Tool.route) _finishRoute();
    _tool = t;
  });

  // ── Runs ──
  Future<String?> _askName(String title, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title, style: TextStyle(color: AppColors.textPrimary)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 30,
          style: TextStyle(color: AppColors.textPrimary),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ביטול')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('אישור')),
        ],
      ),
    );
  }

  Future<void> _addRun() async {
    final name = (await _askName('הרצה חדשה', 'הרצה ${_runs.length + 1}'))?.trim();
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      _snapshot();
      final color = _runColors[_runs.length % _runColors.length];
      final run = BoardRun(id: DateTime.now().millisecondsSinceEpoch, name: name, colorValue: color.toARGB32());
      _runs.add(run);
      _activeRun = run.id;
      _penColor = color;
      if (_tool == _Tool.eraser) _tool = _Tool.pen;
    });
  }

  void _selectRun(BoardRun? r) => setState(() {
    _activeRun = r?.id;
    if (r != null) {
      _penColor = Color(r.colorValue);
      _hidden.remove(r.id);
      if (_tool == _Tool.eraser) _tool = _Tool.pen;
    }
  });

  Future<void> _runMenu(BoardRun r) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(r.name, style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700))),
        ListTile(
          leading: Text(_hidden.contains(r.id) ? '👁' : '🙈', style: const TextStyle(fontSize: 18)),
          title: Text(_hidden.contains(r.id) ? 'הצג' : 'הסתר', style: TextStyle(color: AppColors.textPrimary)),
          onTap: () => Navigator.pop(ctx, 'toggle'),
        ),
        ListTile(
          leading: const Text('✏️', style: TextStyle(fontSize: 18)),
          title: Text('שנה שם', style: TextStyle(color: AppColors.textPrimary)),
          onTap: () => Navigator.pop(ctx, 'rename'),
        ),
        ListTile(
          leading: const Text('🗑️', style: TextStyle(fontSize: 18)),
          title: Text('מחק הרצה', style: TextStyle(color: AppColors.red)),
          onTap: () => Navigator.pop(ctx, 'delete'),
        ),
      ])),
    );
    if (!mounted || action == null) return;
    if (action == 'toggle') {
      setState(() { if (!_hidden.remove(r.id)) _hidden.add(r.id); });
    } else if (action == 'rename') {
      final name = (await _askName('שם ההרצה', r.name))?.trim();
      if (name == null || name.isEmpty || name == r.name || !mounted) return;
      setState(() {
        _snapshot();
        final i = _runs.indexWhere((x) => x.id == r.id);
        if (i >= 0) _runs[i] = BoardRun(id: r.id, name: name, colorValue: r.colorValue);
      });
    } else if (action == 'delete') {
      final count = _strokes.where((s) => s.run == r.id).length;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(count > 0 ? 'למחוק את "${r.name}" ואת $count הקווים שלה?' : 'למחוק את "${r.name}"?',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('מחק', style: TextStyle(color: AppColors.red))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      setState(() {
        _snapshot();
        _runs.removeWhere((x) => x.id == r.id);
        _strokes.removeWhere((s) => s.run == r.id);
        _hidden.remove(r.id);
        if (_activeRun == r.id) _activeRun = null;
      });
    }
  }

  // ── Save / leave ──
  Future<void> _pickBackground() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, maxHeight: 1400, imageQuality: 70);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() { _bgBytes = bytes; _dirty = true; });
  }

  Future<void> _save() async {
    if (_route != null) setState(_finishRoute);
    setState(() => _saving = true);
    final prov = context.read<AppProvider>();
    final updated = StrategyBoard(
      id: widget.board.id,
      title: widget.board.title,
      backgroundBase64: _bgBytes != null ? encodeImageDataUrl(_bgBytes!) : widget.board.backgroundBase64,
      strokes: List.of(_strokes),
      runs: _copyRuns(_runs),
      date: widget.board.date,
      author: widget.board.author,
    );
    await prov.updateStrategyBoard(updated);
    _dirty = false;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _confirmLeave() async {
    if (!_dirty) { Navigator.pop(context); return; }
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('יש שינויים שלא נשמרו', style: TextStyle(color: AppColors.textPrimary)),
        content: Text('לצאת בלי לשמור?', style: TextStyle(color: AppColors.textSecondary)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('הישאר')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('צא בלי לשמור', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (leave == true && mounted) { _dirty = false; Navigator.pop(context); }
  }

  // ── UI ──
  Widget _toolBtn(_Tool t, String icon, String label) {
    final active = _tool == t;
    return Expanded(
      child: GestureDetector(
        onTap: () => _setTool(t),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: active ? AppColors.accent : AppColors.surface2,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(icon, style: const TextStyle(fontSize: 16)),
            Text(label, style: TextStyle(fontSize: 10, color: active ? Colors.white : AppColors.textSecondary)),
          ]),
        ),
      ),
    );
  }

  Widget _chip({required String label, Color? dot, required bool active, required VoidCallback onTap,
      VoidCallback? onLongPress, bool hidden = false, Widget? trailing}) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.accent : AppColors.surface2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: dot ?? AppColors.border, width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot != null) ...[
            Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ],
          Text(label, style: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w600,
            color: active ? Colors.white : (hidden ? AppColors.textTertiary : AppColors.textPrimary),
            decoration: hidden ? TextDecoration.lineThrough : null,
          )),
          if (trailing != null) ...[const SizedBox(width: 4), trailing],
        ]),
      ),
    );
  }

  Widget _runsBar() {
    return Container(
      height: 46,
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: ListView(scrollDirection: Axis.horizontal, children: [
        Center(child: Text('🏁 הרצות:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary))),
        const SizedBox(width: 6),
        _chip(label: 'ללא הרצה', active: _activeRun == null, onTap: () => _selectRun(null)),
        for (final r in _runs)
          _chip(
            label: r.name,
            dot: Color(r.colorValue),
            active: _activeRun == r.id,
            hidden: _hidden.contains(r.id),
            onTap: () => _selectRun(r),
            onLongPress: () => _runMenu(r),
            trailing: GestureDetector(
              onTap: () => _runMenu(r),
              child: Icon(Icons.more_vert, size: 16,
                  color: _activeRun == r.id ? Colors.white : AppColors.textSecondary),
            ),
          ),
        _chip(label: '➕ הרצה', active: false, onTap: _addRun),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.read<AppProvider>().isAdmin;
    final routePreview = _route == null ? <DrawnStroke>[] : [_stroke(_route!, arrows: true)];
    final currentPreview = _current == null ? <DrawnStroke>[] : [_stroke(_current!)];
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _confirmLeave(); },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          leading: IconButton(icon: Icon(Icons.close, color: AppColors.textSecondary), onPressed: _confirmLeave),
          title: Text(widget.board.title, style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          actions: [
            if (isAdmin)
              IconButton(icon: Icon(Icons.image_outlined, color: AppColors.textSecondary), tooltip: 'שנה רקע', onPressed: _pickBackground),
            IconButton(
              icon: Icon(Icons.undo, color: (_history.isEmpty && _route == null) ? AppColors.textTertiary : AppColors.textSecondary),
              tooltip: 'בטל',
              onPressed: (_history.isEmpty && _route == null) ? null : _undo,
            ),
            IconButton(
              icon: Icon(Icons.redo, color: _redo.isEmpty ? AppColors.textTertiary : AppColors.textSecondary),
              tooltip: 'בצע שוב',
              onPressed: _redo.isEmpty ? null : _redoAction,
            ),
            IconButton(
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.red),
              tooltip: 'נקה הכל',
              onPressed: _strokes.isEmpty ? null : () => showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: AppColors.surface,
                  title: Text('לנקות את כל הציור?', style: TextStyle(color: AppColors.textPrimary)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('נקה', style: TextStyle(color: AppColors.red))),
                  ],
                ),
              ).then((ok) { if (ok == true) setState(() { _snapshot(); _strokes.clear(); }); }),
            ),
            _saving
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : TextButton(
                    onPressed: _save,
                    child: Text('שמור', style: TextStyle(color: AppColors.accent2, fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
          ],
        ),
        body: Column(children: [
          _runsBar(),
          // ── Drawing canvas: a fixed 2:1 board, points stored as fractions ──
          Expanded(
            child: Stack(children: [
              Center(
                child: AspectRatio(
                  aspectRatio: strategyBoardAspect,
                  child: LayoutBuilder(builder: (context, box) {
                    final size = Size(box.maxWidth, box.maxHeight);
                    return GestureDetector(
                      onPanStart: (d) => _panStart(d.localPosition, size),
                      onPanUpdate: (d) => _panUpdate(d.localPosition, size),
                      onPanEnd: (_) => _panEnd(),
                      onTapUp: (d) => _tap(d.localPosition, size),
                      child: Stack(fit: StackFit.expand, children: [
                        Container(color: const Color(0xFF1A2235)),
                        if (_bgBytes != null) Image.memory(_bgBytes!, fit: BoxFit.contain),
                        CustomPaint(painter: StrategyPainter(
                          strokes: [..._strokes, ...currentPreview, ...routePreview],
                          runs: _runs,
                          hidden: _hidden,
                          routeDots: _route ?? const [],
                        )),
                      ]),
                    );
                  }),
                ),
              ),
              if (_route != null)
                Positioned(
                  top: 8, left: 0, right: 0,
                  child: Center(child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    elevation: 4,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(onPressed: () => setState(_finishRoute),
                          child: Text('✔ סיים מסלול', style: TextStyle(color: AppColors.accent2, fontWeight: FontWeight.w700))),
                      TextButton(onPressed: _undo, child: Text('↩ נקודה', style: TextStyle(color: AppColors.textSecondary))),
                      TextButton(onPressed: () => setState(() => _route = null),
                          child: Text('✕', style: TextStyle(color: AppColors.red))),
                    ]),
                  )),
                ),
            ]),
          ),
          Container(
            width: double.infinity,
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Text(_hints[_tool] ?? '', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
          ),
          // ── Tools ─────────────────────────────────────
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            color: AppColors.surface,
            child: Row(children: [
              _toolBtn(_Tool.pen, '✏️', 'עט'),
              _toolBtn(_Tool.line, '📏', 'קו'),
              _toolBtn(_Tool.route, '➡️', 'מסלול'),
              _toolBtn(_Tool.eraser, '🧽', 'מחק'),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => setState(() => _shapes = !_shapes),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                  decoration: BoxDecoration(
                    color: _shapes ? AppColors.accent2.withAlpha(60) : AppColors.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _shapes ? AppColors.accent2 : Colors.transparent),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('🪄', style: TextStyle(fontSize: 16)),
                    Text(_shapes ? 'צורות' : 'כבוי', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                  ]),
                ),
              ),
            ]),
          ),
          // ── Colors + width ────────────────────────────
          Container(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
            color: AppColors.surface,
            child: SafeArea(
              top: false,
              child: Row(children: [
                ...List.generate(_palette.length, (i) => GestureDetector(
                  onTap: () => setState(() {
                    _penColor = _palette[i];
                    if (_tool == _Tool.eraser) _tool = _Tool.pen;
                  }),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    width: 26, height: 26,
                    decoration: BoxDecoration(
                      color: _palette[i],
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _penColor == _palette[i] ? AppColors.accent : Colors.white24,
                        width: _penColor == _palette[i] ? 3 : 1,
                      ),
                    ),
                  ),
                )),
                const Spacer(),
                Icon(Icons.brush, color: AppColors.textSecondary, size: 16),
                SizedBox(
                  width: 90,
                  child: Slider(
                    value: _penWidth,
                    min: 4,
                    max: 24,
                    activeColor: _penColor,
                    inactiveColor: AppColors.surface2,
                    onChanged: (v) => setState(() => _penWidth = v),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
