import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/models.dart';

class FirebaseService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const String _registry = 'fll-teams-registry';

  static User? get currentUser => _auth.currentUser;
  static Stream<User?> get authStateChanges => _auth.authStateChanges();

  // ─── Auth ──────────────────────────────────────────

  static const _webClientId =
      '493332319136-09vu4i13ufiiomc1beiv6bee6if1qc70.apps.googleusercontent.com';

  static Future<UserCredential> signInWithGoogle() async {
    await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
    final googleUser = await GoogleSignIn.instance.authenticate();
    final googleAuth = googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
    );
    return _auth.signInWithCredential(credential);
  }

  static Future<UserCredential> signInWithEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);

  static Future<UserCredential> registerWithEmail(String email, String password) =>
      _auth.createUserWithEmailAndPassword(email: email, password: password);

  static Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  static bool get isEmailUser =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  static Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) throw Exception('לא מחובר');
    final cred = EmailAuthProvider.credential(email: user.email!, password: currentPassword);
    await user.reauthenticateWithCredential(cred);
    await user.updatePassword(newPassword);
  }

  static Future<void> signOut() async {
    await GoogleSignIn.instance.signOut();
    await _auth.signOut();
  }

  static Future<void> unregisterUserFromTeam(String email) async {
    final key = email.replaceAll(RegExp(r'[.@]'), '_');
    await _db.collection(_registry).doc(key).delete();
  }

  static Future<void> reauthAndDeleteUser({String? password}) async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') rethrow;
      final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
      if (isGoogle) {
        await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
        final googleUser = await GoogleSignIn.instance.authenticate();
        final cred = GoogleAuthProvider.credential(idToken: googleUser.authentication.idToken);
        await user.reauthenticateWithCredential(cred);
      } else if (password != null && user.email != null) {
        final cred = EmailAuthProvider.credential(email: user.email!, password: password);
        await user.reauthenticateWithCredential(cred);
      } else {
        throw Exception('נדרשת כניסה מחדש. התנתק והתחבר שוב לפני מחיקת החשבון.');
      }
      await user.delete();
    }
  }

  // ─── Team Registry ─────────────────────────────────

  static Future<String?> findTeamForUser(String email) async {
    final key = email.replaceAll(RegExp(r'[.@]'), '_');
    final snap = await _db.collection(_registry).doc(key).get();
    if (snap.exists) return snap.data()?['teamId'] as String?;
    return null;
  }

  static Future<void> registerUserToTeam(String email, String teamId, String role) async {
    final key = email.replaceAll(RegExp(r'[.@]'), '_');
    await _db.collection(_registry).doc(key).set({'teamId': teamId, 'email': email, 'role': role});
  }

  /// Students can't write admin-data, but firestore.rules (isSelfJoin) let a
  /// registered member append exactly one entry — themselves, as a student —
  /// to admin-data.members. The transaction keeps the existing list identical
  /// and writes only that field, which is what the rule checks.
  static Future<bool> addSelfToMembers(String teamId, Map<String, dynamic> member) async {
    final ref = _db.collection(teamId).doc('admin-data');
    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        final members = List<dynamic>.from((snap.data()?['members'] as List?) ?? const []);
        // Dedupe by id, not email — several people may share one login (group email).
        if (members.any((m) => m is Map && m['id'] == member['id'])) return;
        tx.set(ref, {'members': [...members, member]}, SetOptions(merge: true));
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The role recorded in this user's own registry entry, if it points at [teamId].
  static Future<String?> getOwnRegistryRole(String email, String teamId) async {
    final key = email.replaceAll(RegExp(r'[.@]'), '_');
    final snap = await _db.collection(_registry).doc(key).get();
    final data = snap.data();
    if (data == null || data['teamId'] != teamId) return null;
    return data['role'] as String?;
  }

  static Future<String?> findTeamByJoinCode(String code) async {
    final mentorSnap = await _db.collection(_registry).doc('mentor_$code').get();
    if (mentorSnap.exists) {
      return mentorSnap.data()?['teamId'] as String?;
    }
    final studentSnap = await _db.collection(_registry).doc('student_$code').get();
    if (studentSnap.exists) {
      return studentSnap.data()?['teamId'] as String?;
    }
    final juniorSnap = await _db.collection(_registry).doc('junior_$code').get();
    if (juniorSnap.exists) {
      return juniorSnap.data()?['teamId'] as String?;
    }
    return null;
  }

  /// Member type for a join code: 'admin' | 'junior' | 'student'.
  static Future<String> getRoleByCode(String code) async {
    final mentorSnap = await _db.collection(_registry).doc('mentor_$code').get();
    if (mentorSnap.exists) return 'admin';
    final juniorSnap = await _db.collection(_registry).doc('junior_$code').get();
    if (juniorSnap.exists) return 'junior';
    return 'student';
  }

  /// Junior-mentor join code: registry doc junior_<code> (role 'student' there —
  /// the registry/rules only know admin|student).
  static Future<void> saveJuniorCode({required String teamId, required String teamName, required String code}) =>
      _db.collection(_registry).doc('junior_$code').set({
        'teamId': teamId, 'joinCode': code, 'role': 'student', 'kind': 'junior', 'teamName': teamName,
        'createdAt': DateTime.now().toIso8601String(),
      });

  static Future<void> saveJoinCodes({
    required String teamId,
    required String teamName,
    required String mentorCode,
    required String studentCode,
  }) async {
    await Future.wait([
      _db.collection(_registry).doc('mentor_$mentorCode').set({
        'teamId': teamId, 'joinCode': mentorCode, 'role': 'admin', 'teamName': teamName,
        'createdAt': DateTime.now().toIso8601String(),
      }),
      _db.collection(_registry).doc('student_$studentCode').set({
        'teamId': teamId, 'joinCode': studentCode, 'role': 'student', 'teamName': teamName,
        'createdAt': DateTime.now().toIso8601String(),
      }),
    ]);
  }

  // ─── Team Data ─────────────────────────────────────

  static Future<bool> teamExists(String teamId) async {
    try {
      final snap = await _db.collection(teamId).doc('settings').get();
      return snap.exists;
    } on FirebaseException catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> loadSettings(String teamId) async {
    final snap = await _db.collection(teamId).doc('settings').get();
    return snap.exists ? snap.data() : null;
  }

  static Future<Map<String, dynamic>?> loadData(String teamId) async {
    final snap = await _db.collection(teamId).doc('data').get();
    return snap.exists ? snap.data() : null;
  }

  // "admin-data" — mentor-only per Firestore rules (members, scores,
  // checklist, missionChecks, missions, rubrics, judgingQuestions).
  static Future<Map<String, dynamic>?> loadAdminData(String teamId) async {
    final snap = await _db.collection(teamId).doc('admin-data').get();
    return snap.exists ? snap.data() : null;
  }

  static Future<void> saveSettings(String teamId, Map<String, dynamic> data) async {
    await _db.collection(teamId).doc('settings').set(data, SetOptions(merge: true));
  }

  static Future<void> saveData(String teamId, Map<String, dynamic> data) async {
    await _db.collection(teamId).doc('data').set(data, SetOptions(merge: true));
  }

  static Future<void> saveAdminData(String teamId, Map<String, dynamic> data) async {
    await _db.collection(teamId).doc('admin-data').set(data, SetOptions(merge: true));
  }

  // Full overwrite — used on team creation to wipe any stale data at that ID
  static Future<void> initTeamData(
    String teamId,
    Map<String, dynamic> settings,
    Map<String, dynamic> data,
    Map<String, dynamic> adminData,
  ) async {
    await Future.wait([
      _db.collection(teamId).doc('settings').set(settings),
      _db.collection(teamId).doc('data').set(data),
      _db.collection(teamId).doc('admin-data').set(adminData),
    ]);
  }

  static Future<void> deleteTeam({
    required String teamId,
    required String? mentorCode,
    required String? studentCode,
    required List<String> memberEmails,
  }) async {
    // Subcollections aren't removed when their parent doc is deleted, so the
    // per-photo docs need an explicit sweep.
    final gallerySnap = await _galleryPhotosRef(teamId).get();
    final improvementsSnap = await _improvementPhotosRef(teamId).get();
    // The judging PDF's extra parts (judging_pdf_1, _2, …) before the rest.
    try { await deleteJudgingPdf(teamId); } catch (_) {}

    final futures = <Future>[
      _db.collection(teamId).doc('settings').delete(),
      _db.collection(teamId).doc('data').delete(),
      _db.collection(teamId).doc('admin-data').delete(),
      _db.collection(teamId).doc('chats').delete(),
      _db.collection(teamId).doc('archives').delete(),
      _db.collection(teamId).doc('gallery').delete(),
      _db.collection(teamId).doc('improvements').delete(),
      _db.collection(teamId).doc('links').delete(),
      _db.collection(teamId).doc('strategy').delete(),
      _db.collection(teamId).doc('ai-config').delete(),
      for (final doc in gallerySnap.docs) doc.reference.delete(),
      for (final doc in improvementsSnap.docs) doc.reference.delete(),
    ];
    await Future.wait(futures);
    // Registry entries last — the rules check them to let a mentor delete the
    // team's documents above, so removing them in parallel could refuse some.
    await Future.wait([
      if (mentorCode != null)
        _db.collection(_registry).doc('mentor_$mentorCode').delete(),
      if (studentCode != null)
        _db.collection(_registry).doc('student_$studentCode').delete(),
      for (final email in memberEmails)
        _db.collection(_registry).doc(email.replaceAll(RegExp(r'[.@]'), '_')).delete(),
    ]);
  }

  // ─── Chat Realtime ─────────────────────────────────

  static Stream<DocumentSnapshot<Map<String, dynamic>>> chatStream(String teamId) =>
      _db.collection(teamId).doc('chats').snapshots();

  static Future<void> clearChat(String teamId) =>
      _db.collection(teamId).doc('chats').delete();

  static Future<void> sendChatMessage({
    required String teamId,
    required String channel,
    required ChatMessage message,
    String? privateKey,
  }) async {
    final docRef = _db.collection(teamId).doc('chats');
    final snap = await docRef.get();
    final data = snap.exists ? snap.data()! : <String, dynamic>{};

    if (channel == 'private' && privateKey != null) {
      final pvt = Map<String, dynamic>.from(data['private'] as Map? ?? {});
      final msgs = List<dynamic>.from(pvt[privateKey] as List? ?? []);
      msgs.add(message.toMap());
      if (msgs.length > 100) msgs.removeRange(0, msgs.length - 100);
      pvt[privateKey] = msgs;
      await docRef.set({'private': pvt}, SetOptions(merge: true));
    } else {
      final msgs = List<dynamic>.from(data[channel] as List? ?? []);
      msgs.add(message.toMap());
      if (msgs.length > 100) msgs.removeRange(0, msgs.length - 100);
      await docRef.set({channel: msgs}, SetOptions(merge: true));
    }
  }

  // ─── Archives ──────────────────────────────────────

  static Future<List<Map<String, dynamic>>> loadArchives(String teamId) async {
    final snap = await _db.collection(teamId).doc('archives').get();
    if (!snap.exists) return [];
    final raw = snap.data()?['list'] as List?;
    if (raw == null) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveArchives(String teamId, List<Map<String, dynamic>> archives) async {
    await _db.collection(teamId).doc('archives').set({'list': archives});
  }

  // ─── Gallery / improvement photos (per-photo subcollections) ───────
  //
  // Each photo is its own document, in a "photos" subcollection under a
  // small 'gallery' / 'improvements' anchor doc — keeps every document well
  // under Firestore's 1MB cap no matter how many photos a team accumulates.
  // Legacy source: 'gallery' used to be a single doc holding {items: [...]}
  // (still read here for a lazy one-time migration); 'improvements' used to
  // be a field embedded in the "data" doc (migrated from AppProvider, since
  // that's where "data" is already loaded).

  // ─── AI key (mentor-only ai-config doc; see firestore.rules isMentorOnlyDoc) ───
  // The team's Gemini key, saved once by a mentor and usable by every mentor on
  // every device. A student's read is rejected by the rules → returns null.
  static Future<String?> getAiKey(String teamId) async {
    try {
      final snap = await _db.collection(teamId).doc('ai-config').get();
      final key = snap.data()?['geminiKey'] as String?;
      return (key == null || key.isEmpty) ? null : key;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setAiKey(String teamId, String key, String setBy) =>
      _db.collection(teamId).doc('ai-config').set({
        'geminiKey': key,
        'setBy': setBy,
        'setAt': DateTime.now().toUtc().toIso8601String(),
      });

  static Future<void> deleteAiKey(String teamId) => _db.collection(teamId).doc('ai-config').delete();

  // ─── Full backup (same format as web's backup.js) ─────────────────
  // ('ai-config' is deliberately not backed up — no secrets in backup files.)
  //   { format: 'fll-manager-backup', version: 1, createdAt, teamId, teamName,
  //     docs: { <docId>: {...} }, photos: { gallery: [...], improvements: [...] } }
  // The team's Firestore documents verbatim, Timestamps as { __ts: millis }.
  // Restoring is done from web/desktop.

  static Object? _encFs(Object? v) {
    if (v is Timestamp) return {'__ts': v.millisecondsSinceEpoch};
    if (v is List) return v.map(_encFs).toList();
    if (v is Map) return v.map((k, val) => MapEntry(k.toString(), _encFs(val)));
    return v;
  }

  static Future<Map<String, dynamic>> exportRawBackup(String teamId, String teamName) async {
    final team = _db.collection(teamId);
    final ids = <String>{
      'settings', 'data', 'admin-data', 'archives', 'gallery', 'improvements',
      'links', 'strategy', 'chats', 'judging_pdf',
    };
    final docs = <String, dynamic>{};
    Future<void> grab(String id) async {
      try {
        final snap = await team.doc(id).get();
        if (snap.exists) docs[id] = _encFs(snap.data());
      } catch (_) {
        // e.g. 'chats' is mentor-only — skip what this user can't read.
      }
    }
    await Future.wait(ids.map(grab));
    // The judging PDF's extra parts (judging_pdf_1, _2, …).
    final pdfParts = ((docs['judging_pdf'] as Map?)?['parts'] as num?)?.toInt() ?? 1;
    await Future.wait([for (var i = 1; i < pdfParts; i++) grab('judging_pdf_$i')]);
    // One archive_<season> doc per archived season (written by web's "new season").
    final seasons = (docs['admin-data'] as Map?)?['seasons'];
    if (seasons is List) {
      await Future.wait(seasons
          .whereType<Map>()
          .map((s) => s['name']?.toString() ?? '')
          .where((n) => n.isNotEmpty)
          .map((n) => grab('archive_${n.replaceAll(RegExp(r'\s+'), '-')}')));
    }
    final photos = <String, dynamic>{};
    for (final anchor in ['gallery', 'improvements']) {
      final snap = await team.doc(anchor).collection('photos').get();
      photos[anchor] = snap.docs.map((d) => {'id': d.id, 'data': _encFs(d.data())}).toList();
    }
    return {
      'format': 'fll-manager-backup',
      'version': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'teamId': teamId,
      'teamName': teamName,
      'docs': docs,
      'photos': photos,
    };
  }

  static CollectionReference<Map<String, dynamic>> _galleryPhotosRef(String teamId) =>
      _db.collection(teamId).doc('gallery').collection('photos');

  static Future<List<Map<String, dynamic>>> loadGalleryPhotos(String teamId) async {
    final snap = await _galleryPhotosRef(teamId).get();
    return snap.docs.map((d) => d.data()).toList();
  }

  static Future<void> saveGalleryPhoto(String teamId, Map<String, dynamic> item) =>
      _galleryPhotosRef(teamId).doc(item['id'].toString()).set(item);

  static Future<void> deleteGalleryPhoto(String teamId, int id) =>
      _galleryPhotosRef(teamId).doc(id.toString()).delete();

  static Future<void> updateGalleryPhotoCaption(String teamId, int id, String caption) =>
      _galleryPhotosRef(teamId).doc(id.toString()).update({'caption': caption});

  static Future<List<Map<String, dynamic>>?> loadLegacyGalleryItems(String teamId) async {
    final snap = await _db.collection(teamId).doc('gallery').get();
    if (!snap.exists) return null;
    final raw = snap.data()?['items'] as List?;
    if (raw == null) return null;
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> clearLegacyGalleryItems(String teamId) =>
      _db.collection(teamId).doc('gallery').set({'items': FieldValue.delete()}, SetOptions(merge: true));

  static Future<void> clearAllGalleryPhotos(String teamId) async {
    final snap = await _galleryPhotosRef(teamId).get();
    await Future.wait(snap.docs.map((d) => d.reference.delete()));
  }

  static CollectionReference<Map<String, dynamic>> _improvementPhotosRef(String teamId) =>
      _db.collection(teamId).doc('improvements').collection('photos');

  static Future<List<Map<String, dynamic>>> loadImprovementPhotos(String teamId) async {
    final snap = await _improvementPhotosRef(teamId).get();
    return snap.docs.map((d) => d.data()).toList();
  }

  static Future<void> saveImprovementPhoto(String teamId, Map<String, dynamic> item) =>
      _improvementPhotosRef(teamId).doc(item['id'].toString()).set(item);

  static Future<void> deleteImprovementPhoto(String teamId, int id) =>
      _improvementPhotosRef(teamId).doc(id.toString()).delete();

  static Future<void> clearAllImprovementPhotos(String teamId) async {
    final snap = await _improvementPhotosRef(teamId).get();
    await Future.wait(snap.docs.map((d) => d.reference.delete()));
  }

  static Future<void> clearLegacyImprovementsField(String teamId) =>
      _db.collection(teamId).doc('data').set({'improvements': FieldValue.delete()}, SetOptions(merge: true));

  static Future<List<Map<String, dynamic>>> loadLinks(String teamId) async {
    final snap = await _db.collection(teamId).doc('links').get();
    if (!snap.exists) return [];
    final raw = snap.data()?['items'] as List?;
    if (raw == null) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveLinks(String teamId, List<Map<String, dynamic>> items) async {
    await _db.collection(teamId).doc('links').set({'items': items});
  }

  static Future<void> voteChatPoll({
    required String teamId,
    required String channel,
    required int messageId,
    required String memberId,
    required int optionIndex,
  }) async {
    final docRef = _db.collection(teamId).doc('chats');
    final snap = await docRef.get();
    if (!snap.exists) return;
    final data = snap.data()!;
    final msgs = List<dynamic>.from(data[channel] as List? ?? []);
    final idx = msgs.indexWhere((m) => (m as Map)['id'] == messageId);
    if (idx == -1) return;
    final msg = Map<String, dynamic>.from(msgs[idx] as Map);
    final votes = Map<String, dynamic>.from(msg['pollVotes'] as Map? ?? {});
    votes[memberId] = optionIndex;
    msg['pollVotes'] = votes;
    msgs[idx] = msg;
    await docRef.set({channel: msgs}, SetOptions(merge: true));
  }

  static Future<void> closeChatPoll({
    required String teamId,
    required String channel,
    required int messageId,
  }) async {
    final docRef = _db.collection(teamId).doc('chats');
    final snap = await docRef.get();
    if (!snap.exists) return;
    final data = snap.data()!;
    final msgs = List<dynamic>.from(data[channel] as List? ?? []);
    final idx = msgs.indexWhere((m) => (m as Map)['id'] == messageId);
    if (idx == -1) return;
    final msg = Map<String, dynamic>.from(msgs[idx] as Map);
    msg['pollClosed'] = true;
    msgs[idx] = msg;
    await docRef.set({channel: msgs}, SetOptions(merge: true));
  }

  /// Replaces (or adds) just this board inside the shared 'strategy' doc, in a
  /// transaction — so people editing different boards don't overwrite each other.
  static Future<void> upsertStrategyBoard(String teamId, Map<String, dynamic> board) async {
    final ref = _db.collection(teamId).doc('strategy');
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final boards = List<dynamic>.from((snap.data()?['boards'] as List?) ?? const []);
      final i = boards.indexWhere((b) => b is Map && b['id'] == board['id']);
      if (i >= 0) {
        boards[i] = board;
      } else {
        boards.add(board);
      }
      tx.set(ref, {'boards': boards});
    });
  }

  static Future<void> deleteStrategyBoardDoc(String teamId, int id) async {
    final ref = _db.collection(teamId).doc('strategy');
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final boards = List<dynamic>.from((snap.data()?['boards'] as List?) ?? const [])
        ..removeWhere((b) => b is Map && b['id'] == id);
      tx.set(ref, {'boards': boards});
    });
  }

  // Live sync streams (AppProvider._startLiveSync).
  static Stream<DocumentSnapshot<Map<String, dynamic>>> teamDocStream(String teamId, String docId) =>
      _db.collection(teamId).doc(docId).snapshots();
  static Stream<QuerySnapshot<Map<String, dynamic>>> photosStream(String teamId, String anchorDoc) =>
      _db.collection(teamId).doc(anchorDoc).collection('photos').snapshots();

  static Future<List<Map<String, dynamic>>> loadStrategyBoards(String teamId) async {
    final snap = await _db.collection(teamId).doc('strategy').get();
    if (!snap.exists) return [];
    final raw = snap.data()?['boards'] as List?;
    if (raw == null) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveStrategyBoards(String teamId, List<Map<String, dynamic>> boards) async {
    await _db.collection(teamId).doc('strategy').set({'boards': boards});
  }

  // ─── Judging PDF ───────────────────────────────────

  // A Firestore document is capped at 1MB, so the PDF (as base64) is split over
  // judging_pdf (details + part 0 + 'parts') and judging_pdf_1, _2, … — the
  // same layout as web (judging.js). A document without 'parts' is an older
  // single-document upload.
  static const judgingPdfPart = 700000;            // base64 chars per document
  static const judgingPdfMaxBytes = 5 * 1024 * 1024;

  static Future<int> _judgingPdfParts(String teamId) async {
    final snap = await _db.collection(teamId).doc('judging_pdf').get();
    if (!snap.exists) return 0;
    return (snap.data()?['parts'] as num?)?.toInt() ?? 1;
  }

  static Future<void> saveJudgingPdf(String teamId, Uint8List bytes, String name,
      {String uploadedBy = ''}) async {
    final col = _db.collection(teamId);
    final b64 = base64Encode(bytes);
    var oldParts = 0;
    try { oldParts = await _judgingPdfParts(teamId); } catch (_) {}
    final parts = max(1, (b64.length / judgingPdfPart).ceil());
    String chunk(int i) => b64.substring(i * judgingPdfPart, min(b64.length, (i + 1) * judgingPdfPart));
    // Extra parts first: readers go by the main document's 'parts'.
    for (var i = 1; i < parts; i++) {
      await col.doc('judging_pdf_$i').set({'data': chunk(i)});
    }
    await col.doc('judging_pdf').set({
      'name': name,
      'uploadedBy': uploadedBy,
      'date': DateTime.now().toIso8601String().split('T')[0],
      'parts': parts,
      'data': chunk(0),
    });
    for (var i = parts; i < oldParts; i++) {
      try { await col.doc('judging_pdf_$i').delete(); } catch (_) {}
    }
  }

  /// The whole PDF as base64, or null when there's none.
  static Future<String?> loadJudgingPdf(String teamId) async {
    final col = _db.collection(teamId);
    final snap = await col.doc('judging_pdf').get();
    if (!snap.exists) return null;
    final main = snap.data()!;
    final parts = (main['parts'] as num?)?.toInt() ?? 1;
    final rest = await Future.wait([for (var i = 1; i < parts; i++) col.doc('judging_pdf_$i').get()]);
    if (rest.any((r) => !r.exists)) throw Exception('חלק מהמסמך חסר — העלה אותו מחדש');
    return (main['data'] as String? ?? '') + rest.map((r) => r.data()?['data'] as String? ?? '').join();
  }

  static Future<void> deleteJudgingPdf(String teamId) async {
    var parts = 1;
    try { parts = await _judgingPdfParts(teamId); } catch (_) {}
    for (var i = 1; i < parts; i++) {
      try { await _db.collection(teamId).doc('judging_pdf_$i').delete(); } catch (_) {}
    }
    await _db.collection(teamId).doc('judging_pdf').delete();
  }

  // ─── Utils ─────────────────────────────────────────

  static String generateJoinCode() {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const digits = '23456789';
    final rng = Random.secure();
    final code = List.generate(4, (_) => letters[rng.nextInt(letters.length)]).join();
    final nums = List.generate(4, (_) => digits[rng.nextInt(digits.length)]).join();
    return '$code-$nums';
  }

  static String generateTeamId(String teamName) {
    final slug = teamName.toLowerCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^a-z0-9֐-׿-]'), '');
    const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
    final rng = Random.secure();
    final suffix = List.generate(10, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'team-$slug-$suffix';
  }
}
