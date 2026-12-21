// ═══════════════════════════════════════════════════════
// § 30 · STRATEGY BOARDS (shared with Android)
// ═══════════════════════════════════════════════════════
// Named boards saved in the /{teamId}/strategy doc as { boards: [...] } — the
// same format Android uses (models.dart StrategyBoard, v2):
//   { id, title, bg: dataURL|null, date, author, v: 2,
//     runs: [{ id, name, color: <ARGB int> }],            (optional)
//     strokes: [{ pts: [{x, y}], color: <ARGB int>, width: <‰ of board width>,
//                 type?, arrows?, run? }] }
// type ('line' | 'poly' | 'rect' | 'ellipse' | 'route') only says how a stroke
// was made — every shape is still stored as its points, so any client can draw
// it; 'arrows' adds an arrowhead at the end of every segment (a route), and
// 'run' ties the stroke to one of the board's named runs.
// Points are fractions (0..1) of a fixed 2:1 board (an FLL table), so a drawing
// looks the same on every screen. Boards saved by older Android versions (no v)
// used raw phone pixels and are converted on load (normalizeStrategyBoard).
// Saves go through a transaction that replaces only the edited board, so two
// people editing different boards don't overwrite each other.
const SB_ASPECT = 2;                 // width : height
const SB_COLORS = ['#ff4d6d', '#3d7fff', '#00d4a0', '#f5c842', '#ffffff', '#111111'];
let _sbBoards = [];                  // loaded from the strategy doc
let _sbEdit = null;                  // board being edited (deep copy) or null
let _sbCanvas = null, _sbCtx = null, _sbBgImg = null;
let _sbColor = '#ff4d6d', _sbWidth = 8, _sbCurrent = null, _sbDirty = false;
let _sbTool = 'pen';                 // pen | line | route | eraser
let _sbShapes = (() => { try { return localStorage.getItem('fll_sb_shapes') !== '0'; } catch (e) { return true; } })();
let _sbActiveRun = null;             // id of the run new strokes belong to
let _sbHidden = new Set();           // run ids hidden on this screen (not saved)
let _sbHistory = [], _sbRedo = [];   // undo / redo snapshots of {strokes, runs}
let _sbRoute = null, _sbHover = null; // route being built (click by click)
let _sbErased = false;
const SB_RUN_COLORS = ['#ff4d6d', '#3d7fff', '#00d4a0', '#f5c842', '#9c6fe4', '#ff8c42', '#00b8d9', '#ff66c4'];

function _sbRef() { return window.db.collection(window.FB_PROJECT).doc('strategy'); }
function _sbHexToInt(hex) { return parseInt('ff' + hex.replace('#', ''), 16); }
function _sbIntToHex(n) { return '#' + ((Number(n) >>> 0) & 0xffffff).toString(16).padStart(6, '0'); }

// Older Android boards: raw pixel coordinates of the drawing phone's canvas.
// Fit their bounding area into the 2:1 board and convert widths to ‰.
function normalizeStrategyBoard(b) {
  if (!b || b.v === 2) return b;
  const pts = (b.strokes || []).flatMap(s => s.pts || []);
  const maxX = Math.max(1, ...pts.map(p => p.x)), maxY = Math.max(1, ...pts.map(p => p.y));
  const W = Math.max(maxX, maxY * SB_ASPECT) * 1.02, H = W / SB_ASPECT;
  return {
    ...b, v: 2,
    strokes: (b.strokes || []).map(s => ({
      ...s,
      pts: (s.pts || []).map(p => ({ x: p.x / W, y: p.y / H })),
      width: (Number(s.width) || 3) / W * 1000,
    })),
  };
}

async function loadStrategyBoards() {
  if (!window.db || !window.FB_PROJECT) return;
  try {
    const snap = await _sbRef().get();
    _sbBoards = ((snap.exists && snap.data().boards) || []).map(normalizeStrategyBoard);
  } catch (e) { console.warn('Strategy boards load:', e); _sbBoards = []; }
  // The old single web board kept only a background image in this browser —
  // turn it into a real shared board once.
  if (state.strategyBoardImage && !_sbBoards.length) {
    const board = { id: Date.now(), title: 'לוח אסטרטגיה', bg: state.strategyBoardImage, strokes: [],
      date: _localIsoToday(), author: state.currentUser?.name || '', v: 2 };
    if (await _sbUpsert(board)) { state.strategyBoardImage = null; saveState(); }
  }
}

async function _sbUpsert(board) {
  try {
    await window.db.runTransaction(async tx => {
      const snap = await tx.get(_sbRef());
      const boards = ((snap.exists && snap.data().boards) || []).filter(b => b.id !== board.id);
      const i = ((snap.exists && snap.data().boards) || []).findIndex(b => b.id === board.id);
      if (i >= 0) boards.splice(i, 0, board); else boards.push(board);
      tx.set(_sbRef(), { boards });
    });
    const i = _sbBoards.findIndex(b => b.id === board.id);
    if (i >= 0) _sbBoards[i] = board; else _sbBoards.push(board);
    return true;
  } catch (e) {
    console.error('Strategy board save:', e);
    notify('❌ השמירה נכשלה' + (String(e.message || e).includes('exceeds') ? ' — תמונת הרקע גדולה מדי' : ''), 'error');
    return false;
  }
}

async function _sbDelete(id) {
  try {
    await window.db.runTransaction(async tx => {
      const snap = await tx.get(_sbRef());
      tx.set(_sbRef(), { boards: ((snap.exists && snap.data().boards) || []).filter(b => b.id !== id) });
    });
    _sbBoards = _sbBoards.filter(b => b.id !== id);
    return true;
  } catch (e) { notify('❌ המחיקה נכשלה', 'error'); return false; }
}

// ── Geometry (shared with Android: strategy_board_screen.dart) ──
// Work in "board units": x scaled by the aspect ratio, so distances and angles
// are the same in both directions.
function _sbU(p) { return { x: p.x * SB_ASPECT, y: p.y }; }
function _sbF(p) { return { x: Math.min(1, Math.max(0, p.x / SB_ASPECT)), y: Math.min(1, Math.max(0, p.y)) }; }
function _sbDist(a, b) { return Math.hypot(a.x - b.x, a.y - b.y); }
function _sbSegDist(p, a, b) {
  const dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy;
  const t = l2 ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0;
  return Math.hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy));
}
// Douglas–Peucker: keep only the points needed to stay within eps of the path.
function _sbSimplify(P, eps) {
  if (P.length < 3) return P.slice();
  let idx = 0, max = 0;
  for (let i = 1; i < P.length - 1; i++) {
    const d = _sbSegDist(P[i], P[0], P[P.length - 1]);
    if (d > max) { max = d; idx = i; }
  }
  if (max <= eps) return [P[0], P[P.length - 1]];
  const a = _sbSimplify(P.slice(0, idx + 1), eps), b = _sbSimplify(P.slice(idx), eps);
  return a.slice(0, -1).concat(b);
}
// Corners of a closed shape: simplify, then drop vertices that lie on the
// line between their neighbours (the start point usually falls mid-edge).
function _sbCorners(P, eps) {
  let c = _sbSimplify(P, eps);
  if (c.length > 2 && _sbDist(c[0], c[c.length - 1]) < eps * 2) c = c.slice(0, -1);
  let changed = true;
  while (changed && c.length > 3) {
    changed = false;
    for (let i = 0; i < c.length; i++) {
      const prev = c[(i - 1 + c.length) % c.length], next = c[(i + 1) % c.length];
      if (_sbSegDist(c[i], prev, next) < eps) { c.splice(i, 1); changed = true; break; }
    }
  }
  return c;
}
// Snap a nearly horizontal/vertical/45° segment exactly onto that angle.
function _sbSnapLine(a, b) {
  const ang = Math.atan2(b.y - a.y, b.x - a.x), len = _sbDist(a, b);
  const step = Math.PI / 4, snapped = Math.round(ang / step) * step;
  if (Math.abs(ang - snapped) > 5 * Math.PI / 180) return b;
  return { x: a.x + Math.cos(snapped) * len, y: a.y + Math.sin(snapped) * len };
}
// Turn a hand-drawn stroke into a clean shape, or null to keep it as drawn.
// Returns { type, pts } with pts in board fractions.
function sbRecognize(pts) {
  if (!pts || pts.length < 5) return null;
  const P = pts.map(_sbU);
  const xs = P.map(p => p.x), ys = P.map(p => p.y);
  const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
  const w = maxX - minX, h = maxY - minY, diag = Math.hypot(w, h);
  if (diag < 0.03) return null;
  let len = 0;
  for (let i = 1; i < P.length; i++) len += _sbDist(P[i - 1], P[i]);
  const closed = _sbDist(P[0], P[P.length - 1]) < 0.22 * diag && len > 1.8 * diag;
  if (!closed) {
    const s = _sbSimplify(P, Math.max(0.012, 0.045 * diag));
    if (s.length === 2) return { type: 'line', pts: [P[0], _sbSnapLine(P[0], P[P.length - 1])].map(_sbF) };
    if (s.length <= 5) return { type: 'poly', pts: s.map(_sbF) };
    return null;
  }
  const eps = Math.max(0.012, 0.07 * diag);
  const corners = _sbCorners(P, eps);
  const edge = p => Math.min(Math.abs(p.x - minX), Math.abs(p.x - maxX), Math.abs(p.y - minY), Math.abs(p.y - maxY));
  const rectErr = P.reduce((a, p) => a + edge(p), 0) / P.length / Math.max(0.001, Math.min(w, h));
  if (corners.length === 4 && rectErr < 0.09) {
    return { type: 'rect', pts: [{ x: minX, y: minY }, { x: maxX, y: minY }, { x: maxX, y: maxY }, { x: minX, y: maxY }, { x: minX, y: minY }].map(_sbF) };
  }
  const cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, rx = w / 2, ry = h / 2;
  if (rx > 0.005 && ry > 0.005) {
    const ellErr = P.reduce((a, p) => a + Math.abs(Math.hypot((p.x - cx) / rx, (p.y - cy) / ry) - 1), 0) / P.length;
    if (ellErr < 0.13) {
      const out = [];
      for (let i = 0; i <= 48; i++) { const t = i / 48 * Math.PI * 2; out.push({ x: cx + rx * Math.cos(t), y: cy + ry * Math.sin(t) }); }
      return { type: 'ellipse', pts: out.map(_sbF) };
    }
  }
  if (corners.length >= 3 && corners.length <= 6) return { type: 'poly', pts: [...corners, corners[0]].map(_sbF) };
  return null;
}

// ── Drawing ──
function _sbRunOf(id, runs) { return (runs || []).find(r => String(r.id) === String(id)); }
function _sbVisible(s) { return s.run == null || !_sbHidden.has(String(s.run)); }

function _sbArrowHead(ctx, a, b, lw, w) {
  const L = Math.max(lw * 3.2, w * 0.016);
  const ang = Math.atan2(b.y - a.y, b.x - a.x);
  ctx.beginPath();
  ctx.moveTo(b.x, b.y);
  ctx.lineTo(b.x - L * Math.cos(ang - 0.45), b.y - L * Math.sin(ang - 0.45));
  ctx.lineTo(b.x - L * Math.cos(ang + 0.45), b.y - L * Math.sin(ang + 0.45));
  ctx.closePath();
  ctx.fill();
}

function _sbDrawStroke(ctx, w, h, s) {
  const pts = (s.pts || []).map(p => ({ x: p.x * w, y: p.y * h }));
  if (!pts.length) return;
  ctx.strokeStyle = ctx.fillStyle = _sbIntToHex(s.color);
  const lw = Math.max(1, (Number(s.width) || 6) / 1000 * w);
  ctx.lineWidth = lw;
  ctx.lineCap = ctx.lineJoin = 'round';
  if (pts.length === 1) {
    ctx.beginPath(); ctx.arc(pts[0].x, pts[0].y, lw / 2, 0, Math.PI * 2); ctx.fill(); return;
  }
  // With arrows, the line stops under the last arrowhead so it doesn't poke past the tip.
  const line = pts.slice();
  if (s.arrows) {
    const a = line[line.length - 2], b = line[line.length - 1], d = Math.hypot(b.x - a.x, b.y - a.y);
    const back = Math.min(d, Math.max(lw * 3.2, w * 0.016) * 0.6);
    if (d > 0) line[line.length - 1] = { x: b.x - (b.x - a.x) / d * back, y: b.y - (b.y - a.y) / d * back };
  }
  ctx.beginPath();
  ctx.moveTo(line[0].x, line[0].y);
  line.slice(1).forEach(p => ctx.lineTo(p.x, p.y));
  ctx.stroke();
  if (s.arrows) for (let i = 1; i < pts.length; i++) _sbArrowHead(ctx, pts[i - 1], pts[i], lw, w);
}

// A run's name as a tag at the start of its first stroke.
function _sbDrawRunTags(ctx, w, h, strokes, runs) {
  const placed = [];
  (runs || []).forEach(r => {
    const first = strokes.find(s => String(s.run) === String(r.id) && (s.pts || []).length);
    if (!first) return;
    const fs = Math.max(10, Math.round(w * 0.02));
    ctx.font = `700 ${fs}px Heebo, Arial, sans-serif`;
    ctx.direction = 'rtl';
    const tw = ctx.measureText(r.name || '').width + fs * 0.9, th = fs * 1.5;
    let x = Math.min(w - tw - 2, Math.max(2, first.pts[0].x * w - tw / 2));
    let y = Math.min(h - th - 2, Math.max(2, first.pts[0].y * h - th - fs * 0.5));
    while (placed.some(p => x < p.x + p.w && x + tw > p.x && y < p.y + p.h && y + th > p.y)) y += th + 2;
    placed.push({ x, y, w: tw, h: th });
    ctx.fillStyle = _sbIntToHex(r.color);
    ctx.beginPath();
    if (ctx.roundRect) ctx.roundRect(x, y, tw, th, th / 2); else ctx.rect(x, y, tw, th);
    ctx.fill();
    ctx.fillStyle = _sbTagText(r.color);
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillText(r.name || '', x + tw / 2, y + th / 2 + 1);
  });
  ctx.textAlign = 'start'; ctx.textBaseline = 'alphabetic'; ctx.direction = 'inherit';
}
function _sbTagText(color) {
  const n = (Number(color) >>> 0) & 0xffffff;
  const lum = 0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255);
  return lum > 160 ? '#111' : '#fff';
}

function _sbDrawStrokes(ctx, w, h, strokes, runs, hideHidden) {
  const list = hideHidden ? strokes.filter(_sbVisible) : strokes;
  list.forEach(s => _sbDrawStroke(ctx, w, h, s));
  _sbDrawRunTags(ctx, w, h, list, runs);
}

function _sbDrawBg(ctx, w, h, img) {
  ctx.fillStyle = '#1a2235';
  ctx.fillRect(0, 0, w, h);
  if (!img || !img.width) return;
  const scale = Math.min(w / img.width, h / img.height);
  const dw = img.width * scale, dh = img.height * scale;
  ctx.drawImage(img, (w - dw) / 2, (h - dh) / 2, dw, dh);
}

function _sbRender() {
  if (!_sbCanvas || !_sbEdit) return;
  const w = _sbCanvas.width, h = _sbCanvas.height;
  _sbDrawBg(_sbCtx, w, h, _sbBgImg);
  const extra = [];
  if (_sbCurrent) extra.push(_sbCurrent);
  if (_sbRoute) {
    const pts = _sbHover ? [..._sbRoute.pts, _sbHover] : _sbRoute.pts;
    extra.push({ ..._sbRoute, pts });
  }
  _sbDrawStrokes(_sbCtx, w, h, [..._sbEdit.strokes, ...extra], _sbEdit.runs, true);
  if (_sbRoute) {  // the route's points so far
    _sbCtx.fillStyle = '#fff';
    _sbRoute.pts.forEach(p => { _sbCtx.beginPath(); _sbCtx.arc(p.x * w, p.y * h, Math.max(3, w * 0.004), 0, Math.PI * 2); _sbCtx.fill(); });
  }
}

function _sbSizeCanvas() {
  const wrap = document.getElementById('sb-canvas-wrap');
  if (!wrap || !_sbCanvas) return;
  const cssW = wrap.clientWidth || 600;
  const dpr = window.devicePixelRatio || 1;
  _sbCanvas.style.width = cssW + 'px';
  _sbCanvas.style.height = (cssW / SB_ASPECT) + 'px';
  _sbCanvas.width = Math.round(cssW * dpr);
  _sbCanvas.height = Math.round(cssW / SB_ASPECT * dpr);
  _sbRender();
}

// ── Editing (undo/redo keeps whole snapshots — boards are small) ──
function _sbSnapshot() {
  _sbHistory.push(JSON.stringify({ strokes: _sbEdit.strokes, runs: _sbEdit.runs || [] }));
  if (_sbHistory.length > 80) _sbHistory.shift();
  _sbRedo = [];
  _sbDirty = true;
}
function _sbRestore(json) {
  const v = JSON.parse(json);
  _sbEdit.strokes = v.strokes; _sbEdit.runs = v.runs;
  if (_sbActiveRun != null && !_sbRunOf(_sbActiveRun, _sbEdit.runs)) _sbActiveRun = null;
  _sbDirty = true;
  renderSbRuns(); _sbRender();
}
function _sbState() { return JSON.stringify({ strokes: _sbEdit.strokes, runs: _sbEdit.runs || [] }); }
function sbUndo() {
  if (!_sbEdit) return;
  if (_sbRoute) {  // while building a route, undo removes its last point
    _sbRoute.pts.pop();
    if (!_sbRoute.pts.length) _sbRoute = null;
    _sbUpdateToolUI(); _sbRender(); return;
  }
  if (!_sbHistory.length) return;
  _sbRedo.push(_sbState());
  _sbRestore(_sbHistory.pop());
}
function sbRedo() {
  if (!_sbEdit || !_sbRedo.length) return;
  _sbHistory.push(_sbState());
  _sbRestore(_sbRedo.pop());
}
function _sbAddStroke(s) {
  _sbSnapshot();
  if (_sbActiveRun != null) s.run = _sbActiveRun;
  _sbEdit.strokes.push(s);
}
function _sbNewStroke(pts) { return { pts, color: _sbHexToInt(_sbColor), width: _sbWidth }; }

function _sbPos(e) {
  const r = _sbCanvas.getBoundingClientRect();
  return { x: Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)), y: Math.min(1, Math.max(0, (e.clientY - r.top) / r.height)) };
}
// Erase every visible stroke passing within reach of the pointer.
function _sbEraseAt(p) {
  const r = _sbCanvas.getBoundingClientRect();
  const px = q => ({ x: q.x * r.width, y: q.y * r.height });
  const P = px(p);
  const before = _sbEdit.strokes.length;
  _sbEdit.strokes = _sbEdit.strokes.filter(s => {
    if (!_sbVisible(s)) return true;
    const pts = (s.pts || []).map(px);
    const reach = 10 + (Number(s.width) || 6) / 1000 * r.width / 2;
    if (pts.length === 1) return _sbDist(P, pts[0]) > reach;
    for (let i = 1; i < pts.length; i++) if (_sbSegDist(P, pts[i - 1], pts[i]) <= reach) return false;
    return true;
  });
  if (_sbEdit.strokes.length !== before) { _sbErased = true; _sbRender(); }
}

function _sbStart(e) {
  e.preventDefault();
  const p = _sbPos(e);
  if (_sbTool === 'route') {
    if (!_sbRoute) _sbRoute = _sbNewStroke([p]);
    else {
      const last = _sbRoute.pts[_sbRoute.pts.length - 1];
      const r = _sbCanvas.getBoundingClientRect();
      // A click on the last point (or a double click) finishes the route.
      if (Math.hypot((p.x - last.x) * r.width, (p.y - last.y) * r.height) < 12) { sbFinishRoute(); return; }
      _sbRoute.pts.push(p);
    }
    _sbUpdateToolUI(); _sbRender();
    return;
  }
  _sbCanvas.setPointerCapture?.(e.pointerId);
  if (_sbTool === 'eraser') {
    _sbHistory.push(_sbState()); _sbErased = false;
    _sbCurrent = { eraser: true };
    _sbEraseAt(p);
    return;
  }
  _sbCurrent = _sbNewStroke([p]);
  _sbRender();
}
function _sbMove(e) {
  const p = _sbPos(e);
  if (_sbTool === 'route') { if (_sbRoute) { _sbHover = p; _sbRender(); } return; }
  if (!_sbCurrent) return;
  e.preventDefault();
  if (_sbCurrent.eraser) { _sbEraseAt(p); return; }
  if (_sbTool === 'line') _sbCurrent.pts = [_sbCurrent.pts[0], _sbF(_sbSnapLine(_sbU(_sbCurrent.pts[0]), _sbU(p)))];
  else _sbCurrent.pts.push(p);
  _sbRender();
}
function _sbEnd() {
  if (!_sbCurrent) return;
  const s = _sbCurrent;
  _sbCurrent = null;
  if (s.eraser) {
    if (_sbErased) { _sbRedo = []; _sbDirty = true; } else _sbHistory.pop();
    return;
  }
  if (_sbTool === 'line') {
    if (s.pts.length < 2) { _sbRender(); return; }  // a tap isn't a line
    s.type = 'line';
  } else if (_sbShapes) {
    const shape = sbRecognize(s.pts);
    if (shape) { s.type = shape.type; s.pts = shape.pts; }
  }
  _sbAddStroke(s);
  _sbRender();
}
function sbFinishRoute() {
  if (!_sbRoute) return;
  if (_sbRoute.pts.length >= 2) {
    _sbRoute.type = 'route';
    _sbRoute.arrows = true;
    _sbAddStroke(_sbRoute);
  }
  _sbRoute = null; _sbHover = null;
  _sbUpdateToolUI(); _sbRender();
}
function sbCancelRoute() { _sbRoute = null; _sbHover = null; _sbUpdateToolUI(); _sbRender(); }

// ── Runs ──
function renderSbRuns() {
  const el = document.getElementById('sb-runs');
  if (!el || !_sbEdit) return;
  const runs = _sbEdit.runs || [];
  const chip = (active, inner, attrs) => `<span class="sb-run-chip${active ? ' active' : ''}" ${attrs}>${inner}</span>`;
  el.innerHTML = `<span style="font-size:12px;color:var(--text2);font-weight:700">🏁 הרצות:</span>` +
    chip(_sbActiveRun == null, 'ללא הרצה', 'data-action="sb-select-run" data-id=""') +
    runs.map(r => {
      const id = sanitize(String(r.id)), hidden = _sbHidden.has(String(r.id));
      return chip(String(_sbActiveRun) === String(r.id), `
        <span class="sb-run-dot" style="background:${_sbIntToHex(r.color)}"></span>
        <span style="${hidden ? 'opacity:.45;text-decoration:line-through' : ''}">${sanitize(r.name || '')}</span>
        <button class="sb-run-btn" data-action="sb-toggle-run" data-id="${id}" title="${hidden ? 'הצג' : 'הסתר'}">${hidden ? '🙈' : '👁'}</button>
        <button class="sb-run-btn" data-action="sb-rename-run" data-id="${id}" title="שנה שם">✏️</button>
        <button class="sb-run-btn" data-action="sb-delete-run" data-id="${id}" title="מחק הרצה">✕</button>`,
        `data-action="sb-select-run" data-id="${id}" style="border-color:${_sbIntToHex(r.color)}"`);
    }).join('') +
    `<button class="btn btn-ghost" style="font-size:12px;padding:3px 10px" data-action="sb-add-run">➕ הרצה</button>`;
}
function sbAddRun() {
  if (!_sbEdit) return;
  const runs = _sbEdit.runs || [];
  const name = prompt('שם ההרצה:', `הרצה ${runs.length + 1}`);
  if (!name || !name.trim()) return;
  _sbSnapshot();
  const color = SB_RUN_COLORS[runs.length % SB_RUN_COLORS.length];
  const run = { id: Date.now(), name: name.trim().slice(0, 30), color: _sbHexToInt(color) };
  _sbEdit.runs = [...runs, run];
  _sbActiveRun = run.id;
  _sbColor = color;
  renderSbRuns(); _sbUpdateToolUI();
}
function sbSelectRun(id) {
  if (!_sbEdit) return;
  if (!id) { _sbActiveRun = null; renderSbRuns(); return; }
  const r = _sbRunOf(id, _sbEdit.runs);
  if (!r) return;
  _sbActiveRun = r.id;
  _sbColor = _sbIntToHex(r.color);
  _sbHidden.delete(String(r.id));
  renderSbRuns(); _sbUpdateToolUI(); _sbRender();
}
function sbToggleRun(id) {
  const k = String(id);
  if (_sbHidden.has(k)) _sbHidden.delete(k); else _sbHidden.add(k);
  renderSbRuns(); _sbRender();
}
function sbRenameRun(id) {
  const r = _sbRunOf(id, _sbEdit?.runs);
  if (!r) return;
  const name = prompt('שם ההרצה:', r.name || '');
  if (!name || !name.trim() || name.trim() === r.name) return;
  _sbSnapshot();
  r.name = name.trim().slice(0, 30);
  renderSbRuns(); _sbRender();
}
function sbDeleteRun(id) {
  const r = _sbRunOf(id, _sbEdit?.runs);
  if (!r) return;
  const count = _sbEdit.strokes.filter(s => String(s.run) === String(r.id)).length;
  if (!confirm(count ? `למחוק את "${r.name}" ואת ${count} הקווים שלה?` : `למחוק את "${r.name}"?`)) return;
  _sbSnapshot();
  _sbEdit.runs = _sbEdit.runs.filter(x => String(x.id) !== String(r.id));
  _sbEdit.strokes = _sbEdit.strokes.filter(s => String(s.run) !== String(r.id));
  if (String(_sbActiveRun) === String(r.id)) _sbActiveRun = null;
  _sbHidden.delete(String(r.id));
  renderSbRuns(); _sbRender();
}

// ── Screens ──
function initStrategyBoard() {
  loadStrategyBoards().then(() => { if (!_sbEdit) renderStrategyList(); });
  renderStrategyList();
}

function renderStrategyList() {
  document.getElementById('sb-list-view').style.display = '';
  document.getElementById('sb-editor-view').style.display = 'none';
  const grid = document.getElementById('sb-board-grid');
  if (!_sbBoards.length) {
    grid.innerHTML = `<div style="grid-column:1/-1;text-align:center;color:var(--text3);padding:40px">
      <div style="font-size:40px">🗺️</div><div style="margin-top:8px">אין לוחות אסטרטגיה — לחצו "➕ לוח חדש"</div></div>`;
    return;
  }
  grid.innerHTML = _sbBoards.map(b => `
    <div class="card" style="padding:0;overflow:hidden;cursor:pointer" data-action="sb-open-board" data-id="${b.id}">
      <canvas class="sb-thumb" data-board="${b.id}" width="400" height="200" style="width:100%;display:block"></canvas>
      <div style="padding:8px 12px">
        <div style="font-weight:700;font-size:14px">${sanitize(b.title || 'לוח')}</div>
        <div style="font-size:11px;color:var(--text3)">${sanitize(b.author || '')} · ${b.date ? formatDate(b.date) : ''}${(b.runs || []).length ? ` · 🏁 ${(b.runs || []).length} הרצות` : ''}</div>
      </div>
    </div>`).join('');
  grid.querySelectorAll('canvas.sb-thumb').forEach(c => {
    const b = _sbBoards.find(x => String(x.id) === c.dataset.board);
    const ctx = c.getContext('2d');
    const draw = img => { _sbDrawBg(ctx, c.width, c.height, img); _sbDrawStrokes(ctx, c.width, c.height, b.strokes || [], b.runs, false); };
    if (b.bg) { const img = new Image(); img.onload = () => draw(img); img.src = b.bg; } else draw(null);
  });
}

function showNewStrategyBoardModal() {
  if (!state.isAdmin) { notify('רק מנטור יכול ליצור לוח אסטרטגיה', 'error'); return; }
  document.getElementById('sb-new-title').value = '';
  const bg = document.getElementById('sb-new-bg');
  if (bg) bg.value = '';
  openModal('modal-sb-new');
}

async function createStrategyBoard() {
  if (!state.isAdmin) return;
  const title = document.getElementById('sb-new-title').value.trim().slice(0, 80);
  if (!title) { notify('נדרש שם ללוח', 'error'); return; }
  const file = document.getElementById('sb-new-bg')?.files?.[0];
  let bg = null;
  if (file && state.isAdmin) {
    try { bg = await compressImage(file, { maxDim: 1400, quality: 0.7 }); } catch (e) { notify('❌ שגיאה בעיבוד התמונה', 'error'); return; }
  }
  const board = { id: Date.now(), title, bg, strokes: [], runs: [], date: _localIsoToday(), author: state.currentUser?.name || '', v: 2 };
  if (!(await _sbUpsert(board))) return;
  closeModal('modal-sb-new');
  openStrategyBoard(board.id);
}

function openStrategyBoard(id) {
  const b = _sbBoards.find(x => String(x.id) === String(id));
  if (!b) return;
  _sbEdit = JSON.parse(JSON.stringify(b));
  if (!Array.isArray(_sbEdit.runs)) _sbEdit.runs = [];
  _sbDirty = false;
  _sbHistory = []; _sbRedo = []; _sbRoute = null; _sbHover = null; _sbCurrent = null;
  _sbActiveRun = null; _sbHidden = new Set();
  document.getElementById('sb-list-view').style.display = 'none';
  document.getElementById('sb-editor-view').style.display = '';
  document.getElementById('sb-editor-title').textContent = _sbEdit.title || 'לוח';
  document.getElementById('sb-delete-board').style.display = state.isAdmin ? '' : 'none';
  _sbCanvas = document.getElementById('strategy-canvas');
  _sbCtx = _sbCanvas.getContext('2d');
  if (!_sbCanvas._sbBound) {
    _sbCanvas.addEventListener('pointerdown', _sbStart);
    _sbCanvas.addEventListener('pointermove', _sbMove);
    ['pointerup', 'pointercancel'].forEach(ev => _sbCanvas.addEventListener(ev, _sbEnd));
    _sbCanvas.addEventListener('pointerleave', () => { if (_sbHover) { _sbHover = null; _sbRender(); } _sbEnd(); });
    _sbCanvas.addEventListener('dblclick', e => { e.preventDefault(); if (_sbTool === 'route') sbFinishRoute(); });
    _sbCanvas.addEventListener('contextmenu', e => e.preventDefault());
    window.addEventListener('resize', () => { if (_sbEdit) _sbSizeCanvas(); });
    document.addEventListener('keydown', _sbKey);
    _sbCanvas._sbBound = true;
  }
  _sbBgImg = null;
  if (_sbEdit.bg) { const img = new Image(); img.onload = () => { _sbBgImg = img; _sbRender(); }; img.src = _sbEdit.bg; }
  renderSbRuns();
  _sbUpdateToolUI();
  setTimeout(_sbSizeCanvas, 30);
}

// Shortcuts while the editor is open (not while typing in a field).
function _sbKey(e) {
  if (!_sbEdit || document.getElementById('sb-editor-view')?.style.display === 'none') return;
  const t = e.target;
  if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return;
  const k = e.key.toLowerCase();
  if ((e.ctrlKey || e.metaKey) && k === 'z' && !e.shiftKey) { e.preventDefault(); sbUndo(); return; }
  if ((e.ctrlKey || e.metaKey) && (k === 'y' || (k === 'z' && e.shiftKey))) { e.preventDefault(); sbRedo(); return; }
  if (e.ctrlKey || e.metaKey || e.altKey) return;
  if (e.key === 'Enter' && _sbRoute) { e.preventDefault(); sbFinishRoute(); return; }
  if (e.key === 'Escape' && _sbRoute) { e.preventDefault(); sbCancelRoute(); return; }
  const tools = { p: 'pen', l: 'line', r: 'route', e: 'eraser' };
  if (tools[k]) { e.preventDefault(); sbSetTool(tools[k]); }
}

function closeStrategyBoard() {
  if (_sbDirty && !confirm('יש שינויים שלא נשמרו. לצאת בלי לשמור?')) return;
  _sbEdit = null; _sbCurrent = null; _sbRoute = null;
  renderStrategyList();
}

async function sbSaveBoard() {
  if (!_sbEdit) return;
  if (_sbRoute) sbFinishRoute();
  const btn = document.getElementById('sb-save-btn');
  btn.disabled = true;
  const ok = await _sbUpsert(JSON.parse(JSON.stringify(_sbEdit)));
  btn.disabled = false;
  if (ok) { _sbDirty = false; notify('💾 הלוח נשמר — זמין לכל הקבוצה', 'success'); }
}

async function sbDeleteBoard() {
  if (!state.isAdmin) return;
  if (!_sbEdit || !confirm(`למחוק את הלוח "${_sbEdit.title}"?`)) return;
  if (await _sbDelete(_sbEdit.id)) { _sbEdit = null; renderStrategyList(); }
}

function sbSetTool(tool) {
  if (_sbRoute && tool !== 'route') sbFinishRoute();
  _sbTool = tool;
  _sbUpdateToolUI();
}
function sbToggleShapes() {
  _sbShapes = !_sbShapes;
  try { localStorage.setItem('fll_sb_shapes', _sbShapes ? '1' : '0'); } catch (e) {}
  _sbUpdateToolUI();
}
function sbSetColor(color) {
  _sbColor = color;
  if (_sbTool === 'eraser') _sbTool = 'pen';
  if (_sbRoute) { _sbRoute.color = _sbHexToInt(color); _sbRender(); }
  _sbUpdateToolUI();
}
function sbSetWidth(w) {
  _sbWidth = Number(w) || 8;
  if (_sbRoute) { _sbRoute.width = _sbWidth; _sbRender(); }
  _sbUpdateToolUI();
}
const SB_HINTS = {
  pen: 'ציור חופשי — עם 🪄 קו, מלבן, עיגול ומשולש מתיישרים לבד',
  line: 'גררו לקו ישר (נצמד לאופקי / אנכי / 45°)',
  route: 'לחצו נקודה אחרי נקודה · לחיצה כפולה, Enter או ✔ לסיום · ↩ מוחק נקודה',
  eraser: 'גררו על קו כדי למחוק אותו',
};
function _sbUpdateToolUI() {
  document.querySelectorAll('#sb-colors .sb-color').forEach(el =>
    el.style.boxShadow = el.dataset.arg === _sbColor ? '0 0 0 3px var(--accent)' : 'none');
  document.querySelectorAll('.sb-width-btn').forEach(el => el.classList.toggle('active', Number(el.dataset.w) === _sbWidth));
  document.querySelectorAll('.sb-tool').forEach(el => el.classList.toggle('active', el.dataset.arg === _sbTool));
  const shapesBtn = document.getElementById('sb-shapes-btn');
  if (shapesBtn) shapesBtn.classList.toggle('active', _sbShapes);
  const custom = document.getElementById('sb-custom-color');
  if (custom && /^#[0-9a-f]{6}$/i.test(_sbColor)) custom.value = _sbColor;
  const hint = document.getElementById('sb-hint');
  if (hint) hint.textContent = SB_HINTS[_sbTool] || '';
  const fin = document.getElementById('sb-route-actions');
  if (fin) fin.style.display = _sbRoute ? '' : 'none';
  if (_sbCanvas) _sbCanvas.style.cursor = _sbTool === 'eraser' ? 'cell' : 'crosshair';
}
function sbClearDrawing() {
  if (!_sbEdit || !_sbEdit.strokes.length || !confirm('לנקות את כל הציור בלוח?')) return;
  _sbSnapshot();
  _sbEdit.strokes = []; _sbRender();
}
function sbUploadBackground(event) {
  const file = event.target.files[0];
  if (!file || !_sbEdit || !state.isAdmin) return;
  compressImage(file, { maxDim: 1400, quality: 0.7 }).then(dataUrl => {
    _sbEdit.bg = dataUrl; _sbDirty = true;
    const img = new Image(); img.onload = () => { _sbBgImg = img; _sbRender(); }; img.src = dataUrl;
  }).catch(() => notify('❌ שגיאה בעיבוד התמונה', 'error'));
  event.target.value = '';
}
function sbClearBackground() {
  if (!_sbEdit || !state.isAdmin) return;
  _sbEdit.bg = null; _sbBgImg = null; _sbDirty = true; _sbRender();
}
// Download the board as a PNG.
function sbSaveImage() {
  if (!_sbCanvas) return;
  const a = document.createElement('a');
  a.download = `${(_sbEdit?.title || 'strategy').replace(/[^\w֐-׿-]+/g, '_')}.png`;
  a.href = _sbCanvas.toDataURL('image/png');
  a.click();
}
