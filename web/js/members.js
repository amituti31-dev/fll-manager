// ═══════════════════════════════════════════════════════
// § 09 · MEMBERS
// ═══════════════════════════════════════════════════════
// Member types: 'admin' (מנטור), 'student' (תלמיד), 'junior' (מנטור צעיר — exactly
// a student's permissions, different label; in the registry/rules it's 'student').
// The type is chosen once, when a mentor adds the member, and isn't changed later.
const MEMBER_TYPE_LABELS = { admin: '👑 מנטור', student: '🎓 תלמיד', junior: '🌱 מנטור צעיר' };
function memberTypeLabel(m) { return MEMBER_TYPE_LABELS[m.role] || MEMBER_TYPE_LABELS.student; }

function renderMembers() {
  const el = document.getElementById('members-list');
  el.innerHTML = state.members.map(m => {
    const tasks = (state.memberTasks || []).filter(t => !t.done && taskAppliesTo(t, m));
    const pending = tasks.length;
    return `
    <div class="member-card" style="flex-direction:column;align-items:stretch${state.isAdmin && String(m.id) !== String(state.currentUser?.id) ? ';cursor:pointer' : ''}"
      ${state.isAdmin && String(m.id) !== String(state.currentUser?.id) ? `data-action="open-private-chat" data-id="${sanitize(String(m.id))}" data-name="${sanitize(m.name)}"` : ''}>
      <div style="display:flex;align-items:center;gap:12px">
        <div class="member-avatar" style="background:${sanitize(memberColor(m))}">${sanitize(m.name ? m.name[0] : '?')}</div>
        <div class="member-info" style="flex:1">
          <div class="member-name">${sanitize(m.name)}</div>
          <div class="member-role"><span class="badge badge-${m.role === 'admin' ? 'admin' : 'student'}">${memberTypeLabel(m)}</span></div>
          <div style="font-size:11px;color:var(--text3)">${sanitize(m.email || '')}</div>
        </div>
        ${pending > 0 ? `<span style="background:var(--accent3);color:#fff;border-radius:20px;padding:2px 8px;font-size:11px;font-weight:700;white-space:nowrap">${pending} משימות</span>` : ''}
        ${state.isAdmin && String(m.id) !== String(state.currentUser?.id) ? `
          <button class="btn btn-ghost btn-icon" style="font-size:14px;padding:4px" data-action="open-private-chat" data-id="${sanitize(String(m.id))}" data-name="${sanitize(m.name)}" title="צ'אט פרטי">💬</button>` : ''}
        ${state.isAdmin && String(m.id) !== String(state.currentUser?.id) ? `
          <button class="btn btn-ghost btn-icon" style="font-size:13px;padding:4px" data-action="show-add-member-task-modal" data-id="${sanitize(String(m.id))}" title="הוסף משימה">📋</button>` : ''}
        ${state.isAdmin && String(m.id) !== String(state.currentUser?.id) ? `
          <button class="btn btn-ghost btn-icon" style="color:var(--accent);font-size:12px;padding:4px" data-action="admin-change-name" data-id="${sanitize(String(m.id))}" title="שנה שם">✏️</button>
          <button class="btn btn-ghost btn-icon" style="color:var(--red)" data-action="remove-member" data-id="${sanitize(String(m.id))}" title="הסר">✕</button>` : ''}
      </div>
      ${tasks.length ? `
      <div style="margin-top:10px;border-top:1px solid var(--border);padding-top:8px">
        ${tasks.map(t => `
          <div style="display:flex;align-items:center;gap:8px;padding:4px 0;font-size:12px">
            <input type="checkbox" ${t.done ? 'checked' : ''} data-onchange="toggle-member-task" data-id="${t.id}" style="accent-color:var(--accent2);width:16px;height:16px">
            <span style="${t.done ? 'text-decoration:line-through;color:var(--text3)' : ''};flex:1">${sanitize(t.desc)}</span>
            ${taskGroupBadge(t)}
            ${t.due ? `<span style="color:var(--text3);font-size:11px">${sanitize(taskDueLabel(t.due))}</span>` : ''}
            ${state.isAdmin ? `<button data-action="delete-member-task" data-id="${t.id}" style="background:none;border:none;color:var(--red);cursor:pointer;font-size:11px;padding:0 4px">✕</button>` : ''}
          </div>
        `).join('')}
      </div>` : ''}
    </div>`;
  }).join('');
  document.getElementById('team-count').textContent = (state.members || []).length;
}

function showAddMemberModal() { openModal('modal-member'); }
async function saveMember() {
  const name = document.getElementById('member-name').value.trim().slice(0, 100);
  const email = document.getElementById('member-email').value.trim().toLowerCase();
  if (!name) { notify('נדרש שם מלא', 'error'); return; }
  if (!email) { notify('נדרש אימייל', 'error'); return; }
  // Validate email format
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { notify('אימייל לא תקין', 'error'); return; }
  const role = document.getElementById('member-role').value;
  // אימייל משותף: כמה חברים יכולים להיכנס עם אותו אימייל — בשם שונה, ובאותה
  // רמת הרשאה (ההרשאה בשרת נקבעת לפי האימייל, לא לפי החבר)
  const sharing = membersForEmail(email);
  if (sharing.some(m => _normName(m.name) === _normName(name))) { notify('חבר בשם הזה כבר קיים עם האימייל הזה', 'error'); return; }
  if (sharing.length && sharing.some(m => (m.role === 'admin') !== (role === 'admin'))) {
    notify('באימייל משותף כל החברים צריכים להיות מנטורים, או כולם תלמידים', 'error'); return;
  }
  const colors = ['#3d7fff','#00d4a0','#ff6b35','#f5c842','#ff4d6d','#9c6fe4'];
  state.members.push({
    id: Date.now().toString(),
    name,
    role,
    email,
    color: colors[state.members.length % colors.length],
  });
  await saveState(); closeModal('modal-member'); renderMembers();

  // רשום את החבר החדש ב-registry כדי שיוכל למצוא את הקבוצה
  if (sharing.length) {
    notify(`✅ ${name} נוסף — נכנס עם האימייל המשותף ובוחר את שמו`, 'success');
  } else if (window.FB_PROJECT) {
    try {
      await registerUserToTeam(email, window.FB_PROJECT, role === 'admin' ? 'admin' : 'student');
      notify(`✅ ${name} נוסף לקבוצה — יכול להתחבר עם האימייל הזה`, 'success');
    } catch(e) {
      notify(`✅ ${name} נוסף, אך ההרשמה לרשת נכשלה — שלח לו את קוד ההצטרפות`, 'warning');
    }
  } else {
    notify(`✅ ${name} נוסף לקבוצה`, 'success');
  }
}
async function removeMember(id) {
  if (!state.isAdmin) { notify('רק מנטור יכול להסיר חברים', 'error'); return; }
  if (!confirm('להסיר את החבר מהקבוצה לצמיתות?')) return;
  const member = state.members.find(m => String(m.id) === String(id));
  // הסר מהרשימה
  state.members = state.members.filter(m => String(m.id) !== String(id));
  // מחק מרגיסטרי
  // מחק מרגיסטרי — רק אם אף חבר אחר לא נכנס עם אותו אימייל (חשבון משותף)
  if (member?.email) await unregisterEmailIfUnused(member.email);
  saveState(); renderMembers();
  notify('✅ חבר הוסר מהקבוצה ומבסיס הנתונים', 'success');
}

// מחיקת חשבון עצמי
async function deleteMyAccount() {
  if (!state.currentUser) return;
  const confirmed = confirm(`למחוק את החשבון שלך (${state.currentUser.name}) לצמיתות?

הפעולה לא ניתנת לביטול!`);
  if (!confirmed) return;
  try {
    const email = state.currentUser.email;
    const id    = state.currentUser.id;
    // הסר מרשימת חברים
    state.members = state.members.filter(m => String(m.id) !== String(id));
    await saveState();
    // מחק מרגיסטרי — רק אם אף חבר אחר לא נכנס עם אותו אימייל (חשבון משותף)
    await unregisterEmailIfUnused(email);
    // התנתק
    forgetMemberId();
    if (window.auth) await window.auth.signOut();
    try { localStorage.removeItem('fll_team_id'); } catch(e) {}
    notify('✅ החשבון נמחק', 'success');
    setTimeout(() => location.reload(), 1500);
  } catch(e) {
    notify('שגיאה במחיקה: ' + e.message, 'error');
  }
}

// יציאה מהקבוצה — החשבון נשמר, המשתמש מוסר מהקבוצה
async function leaveTeam() {
  if (!state.currentUser) return;
  const adminCount = state.members.filter(m => m.role === 'admin').length;
  if (state.isAdmin && adminCount === 1) {
    notify('⚠️ אתה המנטור היחיד — מנה מנטור אחר לפני היציאה, או מחק את הקבוצה.', 'error');
    return;
  }
  if (!confirm(`לצאת מהקבוצה "${state.teamName}"?\n\nתוכל להצטרף מחדש עם קוד הצטרפות.`)) return;
  const { email, id } = state.currentUser;
  state.members = state.members.filter(m => String(m.id) !== String(id));
  await saveState();
  await unregisterEmailIfUnused(email);
  forgetMemberId();
  if (window.auth) await window.auth.signOut();
  try { localStorage.removeItem('fll_team_id'); } catch(e) {}
  notify('✅ יצאת מהקבוצה', 'success');
  setTimeout(() => location.reload(), 1500);
}

// איפוס נתוני קבוצה — Admin only, חברים נשמרים
async function resetTeamData() {
  if (!state.isAdmin) return;
  if (!confirm('לאפס את כל נתוני הקבוצה?\n\nיומנים, שיפורים, ממצאים, ראיונות, ניקוד, מחוונים, פתקים, מפגשים ואבני דרך יימחקו לצמיתות.\nחברי הקבוצה ישמרו.')) return;
  state.logs = [];
  state.improvements = [];
  await deleteAllImprovementPhotos();
  state.findings = [];
  state.interviews = [];
  state.rubrics = { values: [], robot: [], innovation: [] };
  state.officialRubric = { marks: { innovation: {}, robot: {} }, notes: { innovation: {}, robot: {} }, feedback: {} };
  state.scores = [];
  state.missionChecks = {};
  state.precisionTokens = 6;
  state.innovationProblem = '';
  state.innovationSolution = '';
  state.innovationSharing = '';
  state.seasonStory = null;
  state.stickies = [];
  state.memberTasks = [];
  state.checklist = state.checklist.map(c => ({ ...c, done: false }));
  state.milestones = [];
  state.meetingPlans = [];
  await saveState();
  populateAll();
  notify('✅ הנתונים אופסו בהצלחה', 'success');
}

// מחיקת קבוצה — Admin only, מוחק הכל
async function deleteTeam() {
  if (!state.isAdmin) return;
  if (!confirm(`למחוק את הקבוצה "${state.teamName}" לצמיתות?\n\nכל הנתונים יימחקו ולא ניתן לשחזרם!\nכל חברי הקבוצה יאבדו גישה.`)) return;
  if (!confirm('אישור סופי — מחיקת הקבוצה אינה ניתנת לביטול. להמשיך?')) return;
  try {
    const teamId = window.FB_PROJECT;
    if (window.db && teamId) {
      const team = window.db.collection(teamId);
      // Photos and the judging PDF's parts first — subcollections and extra
      // docs aren't removed with their parent, and need settings/the
      // registry (deleted below) for the rules to still let us in.
      try { const g = await _photoCollRef('gallery').get(); await Promise.all(g.docs.map(d => d.ref.delete())); } catch (e) {}
      try { await deleteAllImprovementPhotos(); } catch (e) {}
      try { await _deleteJudgingPdfDocs(); } catch (e) {}
      const otherDocs = ['data', 'admin-data', 'archives', 'gallery', 'improvements', 'links',
        'strategy', 'chats', 'ai-config',
        ...(state.seasons || []).filter(x => x.name).map(x => 'archive_' + String(x.name).replace(/\s+/g, '-'))];
      await Promise.all(otherDocs.map(id => team.doc(id).delete().catch(() => {})));
      await team.doc('settings').delete().catch(() => {});
      // Registry entries last — the rules check them to allow the deletes above.
      const deletions = [];
      if (state.juniorCode) deletions.push(window.db.collection(window.FB_REGISTRY).doc('junior_' + state.juniorCode).delete().catch(() => {}));
      if (state.mentorCode)  deletions.push(window.db.collection(window.FB_REGISTRY).doc('mentor_'  + state.mentorCode).delete().catch(() => {}));
      if (state.studentCode) deletions.push(window.db.collection(window.FB_REGISTRY).doc('student_' + state.studentCode).delete().catch(() => {}));
      state.members.forEach(m => {
        if (m.email) deletions.push(window.db.collection(window.FB_REGISTRY).doc(m.email.replace(/[.@]/g, '_')).delete().catch(() => {}));
      });
      await Promise.all(deletions);
    }
    if (window.auth) await window.auth.signOut();
    try { localStorage.removeItem('fll_team_id'); localStorage.removeItem('fll_app_v1'); } catch(e) {}
    notify('✅ הקבוצה נמחקה', 'success');
    setTimeout(() => location.reload(), 1500);
  } catch(e) {
    notify('שגיאה במחיקה: ' + e.message, 'error');
  }
}
