import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import 'models.dart';

/// สถานะกลางของแอป: บัญชีที่ล็อกอิน สิทธิ์ และข้อมูลที่โหลดมา
class AppState extends ChangeNotifier {
  SupabaseClient get sb => Supabase.instance.client;

  bool ready = false;
  bool loading = false;
  String? loadError;

  int year = DateTime.now().year;
  DateTime today = DateTime.now();

  Map<String, dynamic> access = {};
  List<Team> teams = [];
  List<LeaveType> types = [];
  List<Person> people = [];
  List<Balance> balances = [];
  List<LeaveRequest> leaves = [];
  Map<String, double> law = {};
  Set<String> canApproveIds = {};
  Set<String> canViewLeaveIds = {};
  Set<String> canViewEmployeeIds = {};
  Set<String> canManageEmployeeIds = {};
  bool canAddEmployee = false;
  String companyName = '';

  StreamSubscription<AuthState>? _sub;
  int _loadSeq = 0;

  void start() {
    _sub = sb.auth.onAuthStateChange.listen((e) {
      if (e.event == AuthChangeEvent.signedIn ||
          e.event == AuthChangeEvent.signedOut ||
          e.event == AuthChangeEvent.initialSession) {
        reload();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- บัญชี
  bool get signedIn => sb.auth.currentSession != null;
  Map<String, dynamic>? get profile => access['profile'] as Map<String, dynamic>?;
  String get profileStatus => (profile?['status'] ?? '') as String;
  String get displayName => (profile?['display_name'] ?? '') as String;
  String get username => (profile?['username'] ?? '') as String;
  String? get myEmployeeId => access['employee_id'] as String?;
  bool get isOwner => access['is_owner'] == true;
  Map<String, dynamic> get perms => (access['perms'] as Map<String, dynamic>?) ?? {};
  bool can(String perm) => isOwner || perms.containsKey(perm);
  bool get canAdmin => isOwner || perms['roles.manage'] == 'all';

  Person? person(String? id) {
    if (id == null) return null;
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  Person? get me => person(myEmployeeId);
  Team? team(String? id) {
    for (final t in teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  String teamName(String? id) => team(id)?.name ?? '-';
  LeaveType? type(String id) {
    for (final t in types) {
      if (t.id == id) return t;
    }
    return null;
  }

  LeaveType? typeByCode(String code) {
    for (final t in types) {
      if (t.code == code) return t;
    }
    return null;
  }

  Balance? balance(String employeeId, String code) {
    for (final b in balances) {
      if (b.employeeId == employeeId && b.code == code) return b;
    }
    return null;
  }

  List<Person> get activePeople => people.where((p) => p.active).toList();

  /// เรียงตามลำดับทีม แล้วตามชื่อเล่น
  List<Person> sortByTeam(Iterable<Person> list) {
    final order = {for (var i = 0; i < teams.length; i++) teams[i].id: i};
    final l = list.toList()
      ..sort((a, b) {
        final c = (order[a.teamId] ?? 999).compareTo(order[b.teamId] ?? 999);
        return c != 0 ? c : a.nickname.compareTo(b.nickname);
      });
    return l;
  }

  bool canDecide(LeaveRequest l) => l.status == LeaveStatus.pending && canApproveIds.contains(l.employeeId);

  bool canCancel(LeaveRequest l) =>
      (l.status == LeaveStatus.pending && (l.employeeId == myEmployeeId || l.requestedBy == myEmployeeId)) ||
      (canApproveIds.contains(l.employeeId) &&
          (l.status == LeaveStatus.pending || l.status == LeaveStatus.approved));

  // ---------------------------------------------------------------- โหลดข้อมูล
  Future<void> reload() async {
    final seq = ++_loadSeq;
    if (!signedIn) {
      access = {};
      ready = true;
      notifyListeners();
      return;
    }
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final b = Map<String, dynamic>.from(await sb.rpc('app_bootstrap', params: {'p_year': year}) as Map);
      if (seq != _loadSeq) return;
      access = Map<String, dynamic>.from(b['access'] as Map);
      if (myEmployeeId != null) {
        today = dateOnly(b['today'] as String);
        companyName = ((b['company'] as Map?)?['name'] ?? '') as String;
        law = (b['law'] as Map).map((k, v) => MapEntry(k as String, toD(v)));
        teams = (b['teams'] as List).map((e) => Team.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        types = (b['leave_types'] as List).map((e) => LeaveType.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        people = (b['directory'] as List).map((e) => Person.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        balances = (b['balances'] as List).map((e) => Balance.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        canApproveIds = toStrList(b['can_approve']).toSet();
        canViewLeaveIds = toStrList(b['can_view_leave']).toSet();
        canViewEmployeeIds = toStrList(b['can_view_employee']).toSet();
        canManageEmployeeIds = toStrList(b['can_manage_employee']).toSet();
        canAddEmployee = b['can_add_employee'] == true;
        leaves = await _fetchLeaves();
      }
    } catch (e) {
      loadError = e.toString();
    } finally {
      if (seq == _loadSeq) {
        loading = false;
        ready = true;
        notifyListeners();
      }
    }
  }

  Future<List<LeaveRequest>> _fetchLeaves() async {
    final rows = await sb
        .from('leave_requests')
        .select('id, request_no, employee_id, leave_type_id, start_date, end_date, half_day, days, reason, '
            'attachment, status, decided_by, decided_at, decision_note, requested_by, created_at')
        .lte('start_date', '${year + 1}-12-31')
        .gte('end_date', '${year - 1}-01-01')
        .order('created_at', ascending: false);
    return rows.map((r) => LeaveRequest.fromJson(r)).toList();
  }

  Future<void> setYear(int y) async {
    year = y;
    await reload();
  }

  // ---------------------------------------------------------------- ล็อกอิน / สมัคร
  Future<Map<String, dynamic>> setupStatus() async =>
      Map<String, dynamic>.from(await sb.rpc('setup_status') as Map);

  Future<String?> _emailFor(String username) async =>
      await sb.rpc('login_email', params: {'p_username': username.trim()}) as String?;

  Future<void> login(String username, String password) async {
    final email = await _emailFor(username);
    if (email == null) throw Exception('ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง');
    await sb.auth.signInWithPassword(email: email, password: password);
    try {
      await sb.rpc('touch_login');
    } catch (_) {}
  }

  Future<void> register({
    required String username,
    required String password,
    required String displayName,
    String? employeeId,
  }) async {
    final u = username.trim();
    if (u.length < 3) throw Exception('ชื่อผู้ใช้ต้องมีอย่างน้อย 3 ตัวอักษร');
    if (password.length < 6) throw Exception('รหัสผ่านต้องมีอย่างน้อย 6 ตัวอักษร');
    if (await _emailFor(u) != null) throw Exception('ชื่อผู้ใช้นี้มีคนใช้แล้ว');
    final rnd = Random.secure();
    final tag = List.generate(12, (_) => rnd.nextInt(16).toRadixString(16)).join();
    final res = await sb.auth.signUp(
      email: AppConfig.accountEmail(tag),
      password: password,
      data: {
        'username': u,
        'display_name': displayName.trim().isEmpty ? u : displayName.trim(),
        if (employeeId != null) 'employee_id': employeeId,
      },
    );
    if (res.session == null) {
      throw Exception('สร้างบัญชีแล้ว แต่ยังเข้าระบบไม่ได้ เพราะ Supabase ยังเปิด "Confirm email" อยู่ '
          '— ให้ผู้ดูแลปิดที่ Authentication → Sign In / Providers → Email');
    }
  }

  Future<void> logout() async {
    await sb.auth.signOut();
  }

  Future<void> changePassword(String oldPw, String newPw) async {
    if (newPw.length < 6) throw Exception('รหัสผ่านใหม่ต้องมีอย่างน้อย 6 ตัวอักษร');
    final email = sb.auth.currentUser?.email;
    if (email == null) throw Exception('กรุณาเข้าสู่ระบบ');
    try {
      await sb.auth.signInWithPassword(email: email, password: oldPw);
    } on AuthException {
      throw Exception('รหัสผ่านเดิมไม่ถูกต้อง');
    }
    await sb.auth.updateUser(UserAttributes(password: newPw));
  }

  // ---------------------------------------------------------------- การลา
  Future<Map<String, dynamic>> requestLeave({
    required String employeeId,
    required String typeCode,
    required DateTime start,
    required DateTime end,
    required bool halfDay,
    String? reason,
    String? attachment,
    bool approveNow = false,
    bool force = false,
  }) async {
    final r = await sb.rpc('request_leave', params: {
      'p_employee': employeeId,
      'p_type_code': typeCode,
      'p_start': isoDate(start),
      'p_end': isoDate(end),
      'p_half_day': halfDay,
      'p_reason': reason,
      'p_attachment': attachment,
      'p_approve_now': approveNow,
      'p_force': force,
    });
    return Map<String, dynamic>.from(r as Map);
  }

  Future<void> decide(String id, bool approve, String? note) async {
    await sb.rpc('decide_leave', params: {'p_id': id, 'p_decision': approve ? 'approved' : 'rejected', 'p_note': note});
    await reload();
  }

  Future<void> cancel(String id) async {
    await sb.rpc('cancel_leave', params: {'p_id': id});
    await reload();
  }

  // ---------------------------------------------------------------- ไฟล์
  Future<String> uploadFile(String employeeId, String folder, String name, List<int> bytes, String? mime) async {
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '$employeeId/$folder/${DateTime.now().millisecondsSinceEpoch}_$safe';
    await sb.storage.from(AppConfig.bucket).uploadBinary(
          path,
          bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
    return path;
  }

  Future<String> fileUrl(String path) => sb.storage.from(AppConfig.bucket).createSignedUrl(path, 300);
}

/// ให้ทุกหน้าดึง AppState ได้ด้วย AppState.of(context)
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState super.notifier, required super.child});

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
