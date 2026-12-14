/// ค่าตั้งค่าของแอป ส่งเข้ามาตอนรัน/build ด้วย --dart-define
///
///   flutter run -d chrome \
///     --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///     --dart-define=SUPABASE_ANON_KEY=eyJ...
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project.supabase.co',
  );
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'your-anon-key',
  );

  /// อีเมลจริงของร้าน ใช้สร้างอีเมลภายในให้แต่ละบัญชีแบบ ชื่อ+uXXXX@โดเมน
  /// (Supabase ยอมรับเฉพาะโดเมนที่มีอยู่จริง; ผู้ใช้ล็อกอินด้วยชื่อผู้ใช้ ไม่ต้องรู้อีเมลนี้
  /// และเมื่อปิด Confirm email ระบบจะไม่ส่งอีเมลไปหา)
  static const authEmail = String.fromEnvironment('AUTH_EMAIL', defaultValue: '');

  static String accountEmail(String tag) {
    final at = authEmail.indexOf('@');
    if (at <= 0) {
      throw Exception('ยังไม่ได้ตั้งค่า AUTH_EMAIL ในไฟล์ env.json');
    }
    return '${authEmail.substring(0, at)}+u$tag${authEmail.substring(at)}';
  }

  /// ที่เก็บไฟล์ใน Supabase Storage
  static const bucket = 'hr-files';

  static bool get isConfigured => !supabaseUrl.contains('your-project');
}
