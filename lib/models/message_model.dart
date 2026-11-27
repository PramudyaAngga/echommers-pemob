/// Satu pesan di ruang chat (Penjual / Admin).
class Msg {
  final String text;

  /// true = dikirim pengguna, false = dari lawan bicara.
  final bool me;

  final DateTime createdAt;

  Msg(this.text, this.me, {DateTime? createdAt})
      : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap(String uid) => {
        'text': text,
        'from': me ? 'user' : 'support',
        'senderId': uid,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  static Msg fromMap(Map<String, dynamic> m) {
    final created = m['createdAt'];
    return Msg(
      (m['text'] ?? '') as String,
      (m['from'] ?? 'support') == 'user',
      createdAt: created is String ? (DateTime.tryParse(created) ?? DateTime.now()) : null,
    );
  }
}