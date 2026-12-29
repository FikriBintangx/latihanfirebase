/// Utilitas format jam & tanggal Indonesia tanpa package eksternal.
class ChatFormat {
  ChatFormat._();

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Recognize supported image encodings from bytes, not a misleading filename.
  static String? imageExtension(List<int> bytes) {
    bool at(int offset, List<int> prefix) =>
        bytes.length >= offset + prefix.length &&
        List.generate(
          prefix.length,
          (i) => bytes[offset + i] == prefix[i],
        ).every((v) => v);
    if (at(0, [0xff, 0xd8, 0xff])) return 'jpg';
    if (at(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return 'png';
    if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) {
      return 'webp';
    }
    return null;
  }

  /// Format jam HH:mm (contoh: 14:05).
  static String time(DateTime dt) => '${_two(dt.hour)}:${_two(dt.minute)}';

  /// Cek apakah dua DateTime berada di hari yang sama.
  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Label tanggal untuk daftar chat (jam jika hari ini, Kemarin, atau dd/MM/yy).
  static String chatListTime(DateTime dt) {
    final now = DateTime.now();
    if (isSameDay(dt, now)) return time(dt);
    final yesterday = now.subtract(const Duration(days: 1));
    if (isSameDay(dt, yesterday)) return 'Kemarin';
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '${_two(dt.day)}/${_two(dt.month)}/$yy';
  }

  /// Label pemisah tanggal di dalam ruang chat.
  static String dateSeparator(DateTime dt) {
    final now = DateTime.now();
    if (isSameDay(dt, now)) return 'Hari ini';
    final yesterday = now.subtract(const Duration(days: 1));
    if (isSameDay(dt, yesterday)) return 'Kemarin';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  /// Format status "terakhir dilihat ...".
  static String lastSeen(DateTime? dt, {required bool isOnline}) {
    if (isOnline) return 'Online';
    if (dt == null) return 'Offline';
    final now = DateTime.now();
    if (isSameDay(dt, now)) {
      return 'terakhir dilihat hari ini ${time(dt)}';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (isSameDay(dt, yesterday)) {
      return 'terakhir dilihat kemarin ${time(dt)}';
    }
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return 'terakhir dilihat ${_two(dt.day)}/${_two(dt.month)}/$yy';
  }
}
