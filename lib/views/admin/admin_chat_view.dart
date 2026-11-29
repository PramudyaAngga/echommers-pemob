import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/refs.dart';
import '../../data/repositories.dart';
import '../../models/message_model.dart';
import '../widgets/common_widgets.dart';

/// Inbox chat admin: SEMUA ruang chat pelanggan (rules mengizinkan admin
/// membaca `chats/{uid}_{room}` milik siapa pun) + layar balas.
class AdminChat extends StatefulWidget {
  const AdminChat({super.key});
  @override
  State<AdminChat> createState() => _AdminChatState();
}

class _AdminChatState extends State<AdminChat> {
  final _repo = ChatRepository();

  /// Nama/ email pemilik ruang — admin boleh membaca semua profil.
  Future<Map<String, String>> _names() async {
    try {
      final s = await Refs.users.get();
      return {
        for (final d in s.docs)
          d.id: ((d.data()['name'] ?? d.data()['email'] ?? '') as String),
      };
    } catch (_) {
      return const {};
    }
  }

  String _label(Map<String, String> names, ChatRoomDoc r) {
    final n = (names[r.userId] ?? '').trim();
    if (n.isNotEmpty) return n;
    final uid = r.userId;
    return 'Pelanggan ${uid.length > 6 ? uid.substring(0, 6) : uid}';
  }

  @override
  Widget build(BuildContext c) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Admin • Chat',
          style: TextStyle(fontWeight: FontWeight.w800, color: pink),
        ),
      ),
      body: FutureBuilder<Map<String, String>>(
        future: _names(),
        builder: (_, snap) {
          final names = snap.data ?? const <String, String>{};
          return StreamBuilder<List<ChatRoomDoc>>(
            stream: _repo.watchAllRooms(),
            builder: (_, s) {
              if (s.hasError) {
                return emptyState(
                  icon: Icons.chat_bubble_outline,
                  title: 'Gagal memuat chat',
                  subtitle: '${s.error}',
                );
              }
              final rooms = s.data;
              if (rooms == null) {
                return const Center(
                  child: CircularProgressIndicator(color: pink),
                );
              }
              if (rooms.isEmpty) {
                return emptyState(
                  icon: Icons.chat_bubble_outline,
                  title: 'Belum ada chat',
                  subtitle:
                      'Pesan dari pelanggan (ruang Penjual & Admin) akan '
                      'muncul di sini.',
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  for (final r in rooms) _tile(c, names, r),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext c, Map<String, String> names, ChatRoomDoc r) {
    final label = _label(names, r);
    return Bouncy(
      onTap: () => open(c, AdminChatRoom(room: r, title: label)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: card(),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: soft,
              child: Text(
                label.isEmpty ? '?' : label[0].toUpperCase(),
                style: const TextStyle(
                  color: pink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        _time(r.updatedAt),
                        style: TextStyle(
                          fontSize: 11,
                          color: ink.withValues(alpha: .5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: soft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          r.room,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: pink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          r.lastMessage.isEmpty
                              ? 'Belum ada pesan'
                              : r.lastMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ink.withValues(alpha: .55),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: ink.withValues(alpha: .35)),
          ],
        ),
      ),
    );
  }

  String _time(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${d.hour.toString().padLeft(2, '0')}:'
          '${d.minute.toString().padLeft(2, '0')}';
    }
    const m = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    return '${d.day} ${m[d.month - 1]}';
  }
}

/// Satu ruang chat — admin membalas dari sini.
class AdminChatRoom extends StatefulWidget {
  final ChatRoomDoc room;
  final String title;
  const AdminChatRoom({super.key, required this.room, required this.title});

  @override
  State<AdminChatRoom> createState() => _AdminChatRoomState();
}

class _AdminChatRoomState extends State<AdminChatRoom> {
  final _repo = ChatRepository();
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    _input.clear();
    try {
      await _repo.sendAsAdmin(widget.room.id, t);
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Gagal terkirim: $e', secs: 3);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        // `widget.room` = objek ChatRoomDoc → ambil nama ruangnya (`room`),
        // jangan di-interpolasi objeknya (jadi "Instance of '...'" ).
        appBar: subBar('${widget.title} • ${widget.room.room}'),
        body: Column(
          children: [
            Expanded(
              child: StreamBuilder<List<Msg>>(
                stream: _repo.watchRoomById(widget.room.id),
                builder: (_, s) {
                  if (s.hasError) {
                    return emptyState(
                      icon: Icons.chat_bubble_outline,
                      title: 'Gagal memuat pesan',
                      subtitle: '${s.error}',
                    );
                  }
                  final msgs = s.data;
                  if (msgs == null) {
                    return const Center(
                      child: CircularProgressIndicator(color: pink),
                    );
                  }
                  if (msgs.isEmpty) {
                    return emptyState(
                      icon: Icons.chat_bubble_outline,
                      title: 'Belum ada pesan',
                      subtitle:
                          'Pesan pertama dari pelanggan akan muncul di sini.',
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    children: [for (final m in msgs) _bubble(m)],
                  );
                },
              ),
            ),
            SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: ink.withValues(alpha: .08)),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: field(_input, hint: 'Tulis balasan untuk pelanggan...'),
                    ),
                    const SizedBox(width: 10),
                    Bouncy(
                      onTap: _send,
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: const BoxDecoration(
                          color: pink,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  /// `Msg.me == true` berarti `from: 'user'` → milik PELANGGAN (kiri);
  /// `false` = `from: 'support'` → balasan admin (kanan).
  Widget _bubble(Msg m) {
    final fromCustomer = m.me;
    return Align(
      alignment: fromCustomer ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: fromCustomer ? lav : pink,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(fromCustomer ? 4 : 16),
            bottomRight: Radius.circular(fromCustomer ? 16 : 4),
          ),
        ),
        child: Text(
          m.text,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: fromCustomer ? ink : Colors.white,
          ),
        ),
      ),
    );
  }
}
