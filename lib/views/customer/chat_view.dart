import 'package:flutter/material.dart';
import '../../controllers/app_controller.dart';
import '../../core/theme.dart';
import '../../models/message_model.dart';
import '../widgets/common_widgets.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  String room = 'Penjual';
  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(
          title: const Text(
            'Chat',
            style: TextStyle(fontWeight: FontWeight.w800, color: pink),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: Row(
              children: [
                const SizedBox(width: 12),
                for (final r in app.chats.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(r),
                      selected: room == r,
                      onSelected: (_) => setState(() => room = r),
                    ),
                  ),
              ],
            ),
          ),
        ),
        body: ChatRoom(room, key: ValueKey(room)),
      );
}

class ChatRoom extends StatefulWidget {
  final String room;
  const ChatRoom(this.room, {super.key});
  @override
  State<ChatRoom> createState() => _ChatState();
}

class _ChatState extends State<ChatRoom> {
  final t = TextEditingController();

  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  void send() {
    final s = t.text.trim();
    if (s.isEmpty) return;
    t.clear();
    final l = app.chats[widget.room]!;
    app.update(() => l.add(Msg(s, true)));
    Future.delayed(
      const Duration(seconds: 1),
      () => app.update(
        () => l.add(
          Msg(
            'Terima kasih, pesan Anda telah kami terima dan akan segera dibalas.',
            false,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
        listenable: app,
        builder: (_, _) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final m in app.chats[widget.room]!)
                    Align(
                      alignment:
                          m.me ? Alignment.centerRight : Alignment.centerLeft,
                      child: pop(
                        0,
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          constraints: const BoxConstraints(maxWidth: 260),
                          decoration: BoxDecoration(
                            color: m.me ? pink : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            m.text,
                            style: TextStyle(
                              color: m.me ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: t,
                        onSubmitted: (_) => send(),
                        decoration: InputDecoration(
                          hintText: 'Tulis pesan...',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Bouncy(
                      onTap: send,
                      child: const CircleAvatar(
                        backgroundColor: pink,
                        child: Icon(Icons.send, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}
