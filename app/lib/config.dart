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

  /// อีเมลภายในที่ระบบสร้างให้แต่ละบัญชี (ผู้ใช้ล็อกอินด้วยชื่อผู้ใช้ ไม่ต้องรู้อีเมลนี้)
  static const emailDomain = 'users.leadboon.app';

  /// ที่เก็บไฟล์ใน Supabase Storage
  static const bucket = 'hr-files';

  static bool get isConfigured => !supabaseUrl.contains('your-project');
}
