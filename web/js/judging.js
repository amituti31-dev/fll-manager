// ═══════════════════════════════════════════════════════
// § 28 · JUDGING Q&A
// ═══════════════════════════════════════════════════════

const DEFAULT_JUDGING_QS = {
  robot: [
    'כיצד הגדרתם את בעיית המשימה שבחרתם לפתור?',
    'תארו את תהליך עיצוב הזרוע — כמה גרסאות בניתם?',
    'מה הייתה הסיבה העיקרית לשינוי בין גרסה לגרסה?',
    'כיצד מאורגן הקוד שלכם? האם יש פונקציות / בלוקים?',
    'אילו משימות הרובוט מבצע בריצה אחת ובאיזה סדר?',
    'מה הייתה האתגר הגדול ביותר בתכנון הרובוט?',
  ],
  innovation: [
    'מה הבעיה שבחרתם ומדוע היא חשובה?',
    'ממי ראיינתם ומה למדתם מהם?',
    'כיצד הפתרון שלכם שונה ממה שקיים כיום?',
    'מה השלב הבא בפיתוח הפתרון?',
    'כיצד בדקתם שהפתרון אכן פותר את הבעיה?',
    'כיצד שיתפתם את הפתרון עם הקהילה?',
  ],
  values: [
    'תנו דוגמה לרגע שבו הצוות התמודד עם אתגר יחד.',
    'כיצד מחליטים בצוות כשיש חילוקי דעות?',
    'מה כל חבר תורם ייחודית לקבוצה?',
    'כיצד הצוות מוודא שכולם מרגישים שייכים?',
    'מהי הגאווה הגדולה ביותר שלכם כצוות השנה?',
    'כיצד הפרויקט שלכם משפיע על הקהילה מחוץ לתחרות?',
  ],
};

let _judgingTab = 'robot';

function _getJudgingQs() {
  if (!state.judgingQs) {
    state.judgingQs = {
      robot:      DEFAULT_JUDGING_QS.robot.map((q, i) => ({ id: Date.now() + i, category: 'robot', question: q, answer: '' })),
      innovation: DEFAULT_JUDGING_QS.innovation.map((q, i) => ({ id: Date.now() + 100 + i, category: 'innovation', question: q, answer: '' })),
      values:     DEFAULT_JUDGING_QS.values.map((q, i) => ({ id: Date.now() + 200 + i, category: 'values', question: q, answer: '' })),
    };
  }
  return state.judgingQs;
}

function switchJudgingTab(cat) {
  _judgingTab = cat;
  ['robot', 'innovation', 'values'].forEach(c => {
    const tab = document.getElementById('judg-tab-' + c);
    if (tab) tab.classList.toggle('active', c === cat);
  });
  renderJudging();
}

function renderJudging() {
  renderJudgingDoc();
  const el = document.getElementById('judging-content');
  if (!el) return;
  const qs = _getJudgingQs()[_judgingTab] || [];
  const answered = qs.filter(q => q.answer && q.answer.trim()).length;
  const pct = qs.length ? Math.round(answered / qs.length * 100) : 0;

  const adminBtns = state.isAdmin
    ? `<button class="btn btn-ghost" style="font-size:12px" data-action="add-judging-question">＋ הוסף שאלה</button>`
    : '';

  el.innerHTML = `
    <div class="judging-progress-wrap">
      <div class="judging-progress-track">
        <div class="judging-progress-fill" style="width:${pct}%"></div>
      </div>
      <span class="judging-progress-label">${answered}/${qs.length} נענו</span>
      ${adminBtns}
    </div>
    ${qs.length === 0
      ? `<div style="text-align:center;color:var(--text3);padding:40px">אין שאלות. לחץ + להוסיף.</div>`
      : qs.map((q, i) => {
          const hasAns = q.answer && q.answer.trim();
          return `
            <div class="judging-q-card ${hasAns ? 'answered' : ''}" data-action="edit-judging-answer" data-id="${q.id}">
              <div class="judging-q-header">
                <div class="judging-q-num">${i + 1}</div>
                <div class="judging-q-text">${sanitize(q.question)}</div>
                ${state.isAdmin ? `<button data-action="delete-judging-question" data-id="${q.id}" style="background:none;border:none;cursor:pointer;color:var(--text3);font-size:14px;padding:2px 4px" title="מחק">🗑️</button>` : ''}
                <span style="font-size:14px;margin-right:2px">${hasAns ? '✅' : '✏️'}</span>
              </div>
              <div class="judging-q-answer">
                ${hasAns
                  ? `<span>${sanitize(q.answer)}</span>`
                  : `<span class="judging-q-empty">לחץ לכתיבת תשובה...</span>`}
              </div>
            </div>
          `;
        }).join('')
    }
  `;
}

function editJudgingAnswer(id) {
  const qs = _getJudgingQs();
  const all = [...(qs.robot || []), ...(qs.innovation || []), ...(qs.values || [])];
  const q = all.find(x => x.id === id);
  if (!q) return;
  const ans = prompt(q.question + '\n\nתשובה נוכחית: ' + (q.answer || '(ריק)') + '\n\nהכנס תשובה חדשה:', q.answer || '');
  if (ans === null) return;
  q.answer = ans.trim();
  saveState(); renderJudging();
}

function addJudgingQuestion() {
  if (!state.isAdmin) { notify('🚫 רק מנטורים יכולים להוסיף שאלות', 'error'); return; }
  const text = prompt('טקסט השאלה החדשה:');
  if (!text || !text.trim()) return;
  const qs = _getJudgingQs();
  if (!qs[_judgingTab]) qs[_judgingTab] = [];
  qs[_judgingTab].push({ id: Date.now(), category: _judgingTab, question: text.trim(), answer: '' });
  saveState(); renderJudging();
  notify('✅ שאלה נוספה', 'success');
}

function deleteJudgingQuestion(id) {
  if (!state.isAdmin) return;
  if (!confirm('למחוק שאלה זו?')) return;
  const qs = _getJudgingQs();
  ['robot', 'innovation', 'values'].forEach(cat => {
    if (qs[cat]) qs[cat] = qs[cat].filter(q => q.id !== id);
  });
  saveState(); renderJudging();
  notify('🗑️ שאלה נמחקה', 'success');
}

// ─── Judging Document ────────────────────────────────
// The uploaded document's details: web keeps them in admin-data.judgingDoc,
// Android in settings.judgingPdfName — either one means there's a document.
function judgingDocMeta() {
  if (state.judgingDoc) return state.judgingDoc;
  if (state.judgingPdfName) return { name: state.judgingPdfName, uploadedBy: '', date: '' };
  return null;
}
function _judgingDocSub(doc) {
  return [doc.uploadedBy, doc.date].filter(Boolean).map(sanitize).join(' · ');
}

function renderJudgingDoc() {
  const el = document.getElementById('judging-doc-card');
  if (!el) return;
  const doc = judgingDocMeta();

  if (!doc) {
    el.innerHTML = `
      <div class="card-header" style="margin-bottom:10px"><span class="card-icon">📄</span><span class="card-title">מסמך חדר שיפוט</span></div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:12px">
        <span style="color:var(--text3);font-size:13px">אין מסמך מצורף עדיין</span>
        ${state.isAdmin ? `<label class="btn btn-primary" style="cursor:pointer;font-size:13px;padding:8px 14px">
          📤 העלה PDF
          <input type="file" accept="application/pdf" style="display:none" data-onchange="upload-judging-doc">
        </label>` : ''}
      </div>`;
  } else {
    el.innerHTML = `
      <div class="card-header" style="margin-bottom:10px"><span class="card-icon">📄</span><span class="card-title">מסמך חדר שיפוט</span></div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap">
        <div style="flex:1;min-width:0">
          <div style="font-weight:600;font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="${sanitize(doc.name)}">${sanitize(doc.name)}</div>
          <div style="color:var(--text3);font-size:11px;margin-top:3px">${_judgingDocSub(doc)}</div>
        </div>
        <div style="display:flex;gap:8px;flex-shrink:0;align-items:center">
          <button class="btn btn-primary" style="font-size:13px;padding:8px 14px" data-action="open-judging-doc">📂 פתח מסמך</button>
          ${state.isAdmin ? `
            <label class="btn btn-ghost" style="cursor:pointer;font-size:13px;padding:8px 12px" title="החלף מסמך">
              ↺ החלף
              <input type="file" accept="application/pdf" style="display:none" data-onchange="upload-judging-doc">
            </label>
            <button class="btn btn-ghost" style="color:var(--accent3);font-size:13px;padding:8px 10px" data-action="delete-judging-doc" title="מחק מסמך">🗑️</button>
          ` : ''}
        </div>
      </div>`;
  }
}

async function uploadJudgingDoc(event) {
  if (!state.isAdmin) { notify('🚫 רק מנטורים יכולים להעלות מסמכים', 'error'); return; }
  const file = event.target.files[0];
  if (!file) return;
  event.target.value = '';

  if (!file.name.toLowerCase().endsWith('.pdf')) { notify('רק קבצי PDF מותרים', 'error'); return; }
  if (file.size > JUDGING_PDF_MAX_BYTES) { notify('הקובץ גדול מדי (מקסימום 5MB)', 'error'); return; }
  if (!window.db || !window.FB_PROJECT) { notify('נדרש חיבור למסד הנתונים', 'error'); return; }

  notify('⏳ מעלה מסמך...', 'success');
  try {
    const base64 = await _fileToBase64(file);
    const meta = { name: file.name, uploadedBy: state.currentUser?.name || 'מנטור', date: new Date().toISOString().split('T')[0] };
    await _writeJudgingPdf(base64, meta);
    state.judgingDoc = meta;
    state.judgingPdfName = file.name;
    // Android shows the document by settings.judgingPdfName.
    await window.db.collection(window.FB_PROJECT).doc('settings').set({ judgingPdfName: file.name }, { merge: true });
    await saveState();
    renderJudgingDoc();
    renderScoringJudgingDoc();
    notify('📄 מסמך הועלה בהצלחה!', 'success');
  } catch(e) {
    console.error('Upload error:', e);
    notify('שגיאה בהעלאת המסמך — בדוק את החיבור לאינטרנט ונסה שוב', 'error');
  }
}

// A Firestore document is capped at 1MB, so the PDF (as base64) is split over
// judging_pdf (details + part 0 + parts count) and judging_pdf_1, _2, … —
// the same layout Android's FirebaseService.saveJudgingPdf writes. A document
// without 'parts' is an older single-document upload.
const JUDGING_PDF_PART = 700000;              // base64 chars per document
const JUDGING_PDF_MAX_BYTES = 5 * 1024 * 1024;

async function _judgingPdfParts(col) {
  const snap = await col.doc('judging_pdf').get();
  return snap.exists ? (snap.data().parts || 1) : 0;
}
async function _writeJudgingPdf(base64, meta) {
  const col = window.db.collection(window.FB_PROJECT);
  const oldParts = await _judgingPdfParts(col).catch(() => 0);
  const parts = Math.max(1, Math.ceil(base64.length / JUDGING_PDF_PART));
  const chunk = i => base64.slice(i * JUDGING_PDF_PART, (i + 1) * JUDGING_PDF_PART);
  // Extra parts first: readers go by the main document's 'parts'.
  for (let i = 1; i < parts; i++) await col.doc('judging_pdf_' + i).set({ data: chunk(i) });
  await col.doc('judging_pdf').set({ ...meta, parts, data: chunk(0) });
  for (let i = parts; i < oldParts; i++) await col.doc('judging_pdf_' + i).delete().catch(() => {});
}
async function _readJudgingPdf() {
  const col = window.db.collection(window.FB_PROJECT);
  const snap = await col.doc('judging_pdf').get();
  if (!snap.exists) return null;
  const main = snap.data();
  const parts = main.parts || 1;
  const rest = await Promise.all(Array.from({ length: parts - 1 }, (_, i) => col.doc('judging_pdf_' + (i + 1)).get()));
  if (rest.some(r => !r.exists)) throw new Error('missing judging_pdf part');
  return (main.data || '') + rest.map(r => r.data().data || '').join('');
}
async function _deleteJudgingPdfDocs() {
  const col = window.db.collection(window.FB_PROJECT);
  const parts = await _judgingPdfParts(col).catch(() => 1);
  for (let i = 1; i < parts; i++) await col.doc('judging_pdf_' + i).delete().catch(() => {});
  await col.doc('judging_pdf').delete();
}

function _fileToBase64(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload  = e => resolve(e.target.result.split(',')[1]);
    reader.onerror = reject;
    reader.readAsDataURL(file);
  });
}

async function openJudgingDoc() {
  if (!window.db || !window.FB_PROJECT) { notify('נדרש חיבור לאינטרנט', 'error'); return; }
  // The desktop app hands new windows to the OS, which can't open a blob: URL —
  // there the file is downloaded. In a browser the tab is opened right away,
  // while this is still the user's click (opened after the await below, mobile
  // browsers block it as a popup), and pointed at the PDF once it's loaded.
  const isDesktopApp = /Electron/i.test(navigator.userAgent);
  const win = isDesktopApp ? null : window.open('', '_blank');
  try {
    const data = await _readJudgingPdf();
    if (!data) { if (win) win.close(); notify('המסמך לא נמצא', 'error'); return; }
    const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0));
    const url   = URL.createObjectURL(new Blob([bytes], { type: 'application/pdf' }));
    if (win) {
      win.location.href = url;
    } else {
      const a = document.createElement('a');
      a.href = url;
      a.download = judgingDocMeta()?.name || 'judging.pdf';
      document.body.appendChild(a); a.click(); a.remove();
      if (isDesktopApp) notify('📥 המסמך הורד — פתח אותו מתיקיית ההורדות', 'success');
    }
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  } catch(e) {
    if (win) win.close();
    console.error('Open error:', e);
    notify('שגיאה בפתיחת המסמך', 'error');
  }
}

// ─── Doc card in scoring panel ───────────────────────
function renderScoringJudgingDoc() {
  const el  = document.getElementById('sq-doc-card');
  if (!el) return;
  const doc = judgingDocMeta();
  if (!doc) {
    el.innerHTML = `
      <div class="card-header" style="margin-bottom:10px"><span class="card-icon">📄</span><span class="card-title">מסמך חדר שיפוט</span></div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:12px">
        <span style="color:var(--text3);font-size:13px">אין מסמך מצורף עדיין</span>
        ${state.isAdmin ? `<label class="btn btn-primary" style="cursor:pointer;font-size:13px;padding:8px 14px">📤 העלה PDF<input type="file" accept="application/pdf" style="display:none" data-onchange="upload-judging-doc"></label>` : ''}
      </div>`;
  } else {
    el.innerHTML = `
      <div class="card-header" style="margin-bottom:10px"><span class="card-icon">📄</span><span class="card-title">מסמך חדר שיפוט</span></div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap">
        <div style="flex:1;min-width:0">
          <div style="font-weight:600;font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${sanitize(doc.name)}</div>
          <div style="color:var(--text3);font-size:11px;margin-top:3px">${_judgingDocSub(doc)}</div>
        </div>
        <div style="display:flex;gap:8px;flex-shrink:0;align-items:center">
          <button class="btn btn-primary" style="font-size:13px;padding:8px 14px" data-action="open-judging-doc">📂 פתח מסמך</button>
          ${state.isAdmin ? `
            <label class="btn btn-ghost" style="cursor:pointer;font-size:13px;padding:8px 12px">↺ החלף<input type="file" accept="application/pdf" style="display:none" data-onchange="upload-judging-doc"></label>
            <button class="btn btn-ghost" style="color:var(--accent3);font-size:13px;padding:8px 10px" data-action="delete-judging-doc" title="מחק">🗑️</button>
          ` : ''}
        </div>
      </div>`;
  }
}

async function deleteJudgingDoc() {
  if (!state.isAdmin) return;
  if (!confirm('למחוק את המסמך?')) return;
  if (window.db && window.FB_PROJECT) {
    try { await _deleteJudgingPdfDocs(); } catch(e) {}
    try { await window.db.collection(window.FB_PROJECT).doc('settings').set({ judgingPdfName: null }, { merge: true }); } catch(e) {}
  }
  state.judgingDoc = null;
  state.judgingPdfName = null;
  await saveState();
  renderJudgingDoc();
  renderScoringJudgingDoc();
  notify('🗑️ מסמך נמחק', 'success');
}
