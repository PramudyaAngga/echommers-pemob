import 'package:flutter/material.dart';
import '../../controllers/app_controller.dart';
import '../../core/theme.dart';
import '../../models/order_model.dart';
import '../widgets/common_widgets.dart';
import '../widgets/proof_image.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  /// Nggak ada satu pun pesanan yang lagi di tahap admin → tampilkan empty
  /// state, bukan layar cuma berisi kartu saldo yang menggantung.
  bool get _nonePending => !app.orders.any(
        (o) =>
            o.status == 'Menunggu Verifikasi' ||
            o.status == 'Dikemas' ||
            o.status == 'Diterima' ||
            o.status == 'Komplain',
      );

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(
          title: const Text(
            'Admin • Pembayaran',
            style: TextStyle(fontWeight: FontWeight.w800, color: pink),
          ),
        ),
        body: ListenableBuilder(
          listenable: app,
          builder: (_, _) {
            final escrow = _escrowCard();

            // Layar kosong: kartu saldo di atas, empty state di-center di
            // sisa ruang — bukan nempel langsung di bawah kartu, biar nggak
            // ada "lubang" besar di bawah isinya.
            if (_nonePending) {
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: escrow,
                  ),
                  Expanded(
                    child: emptyState(
                      icon: Icons.payments_outlined,
                      title: 'Belum ada pembayaran masuk',
                      subtitle:
                          'Pesanan yang menunggu verifikasi, dikemas, atau siap '
                          'dicairkan akan muncul di sini.',
                    ),
                  ),
                ],
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              children: [
                escrow,
                for (final o in app.orders
                    .where((o) => o.status == 'Menunggu Verifikasi'))
                  VerifyTile(o),
                for (final o in app.orders.where((o) => o.status == 'Dikemas'))
                  ShipTile(o),
                for (final o in app.orders.where(
                  (o) => o.status == 'Diterima' || o.status == 'Komplain',
                ))
                  Container(
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: card(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#${o.id} • ${rp(o.total)} • ${o.status}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (o.complaint != null)
                          Text('Komplen: ${o.complaint}'),
                        const SizedBox(height: 10),
                        if (o.status == 'Diterima')
                          PButton(
                            'Cairkan ke Seller',
                            () => app.update(() {
                              app.escrow -= o.total;
                              app.paidSeller += o.total;
                              o.status = 'Selesai';
                            }),
                            icon: Icons.storefront,
                          ),
                        if (o.status == 'Komplain')
                          PButton(
                            'Refund ke Customer',
                            () => app.update(() {
                              app.escrow -= o.total;
                              app.refunded += o.total;
                              o.status = 'Refund';
                            }),
                            icon: Icons.undo,
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );

  /// Kartu saldo escrow: angka besar di atas, dipisah garis tipis dari dua
  /// metrik operasional supaya nggak kelihatan satu blok sama saldo utama.
  Widget _escrowCard() => Container(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [pink, pink2]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Saldo Escrow Admin',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 4),
            TweenAnimationBuilder<double>(
              tween: Tween(end: app.escrow.toDouble()),
              duration: const Duration(milliseconds: 700),
              builder: (_, v, _) => Text(
                rp(v.round()),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(height: 1, color: Colors.white24),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _escrowStat('Cair ke seller', rp(app.paidSeller)),
                ),
                Expanded(
                  child: _escrowStat('Refund ke customer', rp(app.refunded)),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _escrowStat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
}

class VerifyTile extends StatelessWidget {
  final Order o;
  const VerifyTile(this.o, {super.key});
  @override
  Widget build(BuildContext c) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(16),
        decoration: card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Verifikasi bayar #${o.id} • ${rp(o.total)} • ${o.method}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              o.items.map((p) => p.name).join(', '),
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
            if (o.payProof != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: proofImage(o.payProof),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: PButton(
                    'Verifikasi',
                    () => app.update(() {
                      app.escrow += o.total;
                      o.status = 'Dikemas';
                    }),
                    icon: Icons.check_circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PButton(
                    'Tolak',
                    () => app.update(() {
                      o.payProof = null;
                      o.status = 'Menunggu Pembayaran';
                    }),
                    icon: Icons.close,
                    outline: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

class ShipTile extends StatefulWidget {
  final Order o;
  const ShipTile(this.o, {super.key});
  @override
  State<ShipTile> createState() => _ShipState();
}

class _ShipState extends State<ShipTile> {
  static const couriers = [
    'JNE',
    'J&T',
    'SiCepat',
    'AnterAja',
    'Pos Indonesia',
  ];
  String courier = couriers.first;
  final resi = TextEditingController();

  @override
  void dispose() {
    resi.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final o = widget.o;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kirim pesanan #${o.id} • ${rp(o.total)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            o.items.map((p) => p.name).join(', '),
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in couriers)
                pill(
                  k,
                  sel: courier == k,
                  onTap: () => setState(() => courier = k),
                ),
            ],
          ),
          const SizedBox(height: 10),
          field(resi, hint: 'Nomor resi'),
          const SizedBox(height: 10),
          PButton('Tandai Dikirim', () {
            final r = resi.text.trim();
            if (r.length < 6) {
              toast(c, 'Isi nomor resi yang valid');
              return false;
            }
            app.update(() {
              o.courier = courier;
              o.resi = r;
              o.status = 'Dikirim';
            });
          }, icon: Icons.local_shipping),
        ],
      ),
    );
  }
}
