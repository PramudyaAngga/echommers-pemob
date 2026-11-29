import 'package:flutter/material.dart';

import '../../controllers/app_controller.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../widgets/common_widgets.dart';

/// Riwayat poin — semua mutasi di `users/{uid}/pointsTx`.
///
/// Koleksi ini hanya ditulis Functions (rules `write: if false`), jadi layar
/// ini murni baca: saldo tidak bisa dimanipulasi dari klien.
class PointsPage extends StatefulWidget {
  const PointsPage({super.key});
  @override
  State<PointsPage> createState() => _PointsPageState();
}

class _PointsPageState extends State<PointsPage> {
  final _repo = UserRepository();

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: subBar('Riwayat Poin'),
        body: StreamBuilder<List<PointTx>>(
          stream: _repo.watchPointsTx(),
          builder: (_, s) {
            if (s.hasError) {
              return emptyState(
                icon: Icons.stars_outlined,
                title: 'Gagal memuat riwayat',
                subtitle: '${s.error}',
              );
            }
            final list = s.data;
            if (list == null) {
              return const Center(
                child: CircularProgressIndicator(color: pink),
              );
            }
            if (list.isEmpty) {
              return emptyState(
                icon: Icons.stars_outlined,
                title: 'Belum ada aktivitas poin',
                subtitle:
                    'Poin dari pesanan dan penukaran voucher kamu akan '
                    'muncul di sini.',
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _saldo(),
                const SizedBox(height: 8),
                for (final t in list) _row(t),
              ],
            );
          },
        ),
      );

  /// Kartu saldo di atas daftar — angka yang sama dengan header profil.
  Widget _saldo() => ListenableBuilder(
        listenable: app,
        builder: (_, _) => Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [pink, pink2]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saldo poin sekarang',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    SizedBox(height: 4),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${app.points}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'total didapat ${app.earned}',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _row(PointTx t) {
    final masuk = t.delta >= 0;
    final judul = masuk
        ? 'Poin dari pesanan${t.orderId != null ? ' ${t.orderId}' : ''}'
        : 'Tukar poin → voucher${t.code != null ? ' ${t.code}' : ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: card(),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: soft,
            child: Icon(
              masuk ? Icons.add_rounded : Icons.redeem_outlined,
              color: pink,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  judul,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  _time(t.at),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: ink.withValues(alpha: .5),
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${masuk ? '+' : ''}${t.delta}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: masuk ? pink : ink,
                ),
              ),
              if (t.balanceAfter != null)
                Text(
                  'sisa ${t.balanceAfter}',
                  style: TextStyle(
                    fontSize: 11,
                    color: ink.withValues(alpha: .5),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _time(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    const m = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final jam =
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return '${d.day} ${m[d.month - 1]} ${d.year} • $jam';
  }
}
