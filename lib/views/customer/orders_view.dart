import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../controllers/app_controller.dart';
import '../../core/theme.dart';
import '../../models/order_model.dart';
import '../widgets/common_widgets.dart';
import '../widgets/proof_image.dart';
import 'payment_view.dart';

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});
  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(
          title: const Text(
            'Pesanan Saya',
            style: TextStyle(fontWeight: FontWeight.w800, color: pink),
          ),
        ),
        body: ListenableBuilder(
          listenable: app,
          builder: (_, _) => app.orders.isEmpty
              ? emptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Belum ada pesanan',
                  subtitle:
                      'Pesanan yang kamu buat akan muncul di sini, lengkap '
                      'dengan status pembayaran dan pengirimannya.',
                  cta: 'Mulai belanja',
                  onCta: () {
                    Navigator.pop(c);
                    tab.value = 0;
                  },
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: app.orders.length,
                  itemBuilder: (_, i) => pop(i, OrderCard(app.orders[i])),
                ),
        ),
      );
}

class OrderCard extends StatelessWidget {
  final Order o;
  const OrderCard(this.o, {super.key});

  Future<void> receive(BuildContext c) async {
    // Kamera tidak ada di web → jatuh ke pemilih berkas.
    final f = await ImagePicker().pickImage(
      source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
      imageQuality: 70,
      maxWidth: 1280,
    );
    if (f == null) return;

    final proof = proofDataUrl(await f.readAsBytes(), mime: f.mimeType);
    if (!c.mounted) return;
    if (proof == null) {
      toast(c, 'Fotonya kebesaran (maks ${kProofMaxBytes ~/ 1024} KB).', secs: 4);
      return;
    }
    try {
      // Poin & escrow diberi server saat status jadi 'Selesai' — jangan
      // ditambah lokal, field poin ditolak rules kalau ditulis dari klien.
      await app.confirmReceived(o.id, proof);
    } catch (e) {
      if (c.mounted) toast(c, 'Gagal konfirmasi terima: $e', secs: 4);
    }
  }

  Future<void> complain(BuildContext c) async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('Komplen pesanan'),
        content: TextField(
          controller: t,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Jelaskan masalahnya...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
    final msg = t.text.trim();
    t.dispose();
    if (ok == true && msg.isNotEmpty) {
      app.update(() {
        o.complaint = msg;
        o.status = 'Komplain';
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final rated = o.status == 'Diterima' || o.status == 'Selesai';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${o.id}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Container(
                  key: ValueKey(o.status),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: sc(o.status).withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    o.status,
                    style: TextStyle(
                      color: sc(o.status),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            o.items.map((p) => p.name).join(', '),
            style: const TextStyle(color: Colors.black54),
          ),
          Text(
            '${o.method} • ${rp(o.total)}',
            style: const TextStyle(color: pink, fontWeight: FontWeight.bold),
          ),
          if (o.proof != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: proofImage(o.proof, height: 90),
              ),
            ),
          if (o.complaint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Komplen: ${o.complaint}'),
            ),
          const SizedBox(height: 10),
          if (o.status == 'Menunggu Pembayaran')
            PButton(
              'Lanjut Bayar',
              () => Navigator.push(
                c,
                MaterialPageRoute(builder: (_) => PaymentPage(o)),
              ),
              icon: Icons.payments_outlined,
            ),
          if (o.status == 'Menunggu Verifikasi')
            const Row(
              children: [
                Icon(Icons.schedule, size: 15, color: Colors.black54),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Menunggu verifikasi pembayaran oleh Admin',
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
              ],
            ),
          if (o.status == 'Dikemas')
            const Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 15,
                  color: Colors.black54,
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pesanan sedang dikemas, menunggu diserahkan ke kurir',
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
              ],
            ),
          if (o.resi != null &&
              (o.status == 'Dikirim' ||
                  o.status == 'Diterima' ||
                  o.status == 'Selesai'))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_shipping_outlined,
                    size: 16,
                    color: pink,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${o.courier} • Resi ${o.resi}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  sbtn('Salin', () {
                    Clipboard.setData(ClipboardData(text: o.resi!));
                    toast(c, 'Nomor resi disalin');
                  }),
                ],
              ),
            ),
          if (o.status == 'Dikirim')
            PButton('Terima Pesanan + Foto', () => receive(c),
                icon: Icons.camera_alt),
          if (rated) ...[
            Row(
              children: [
                const Text('Rating: '),
                for (var s = 1; s <= 5; s++)
                  Bouncy(
                    onTap: () => app.update(() => o.rating = s),
                    child: AnimatedScale(
                      scale: o.rating >= s ? 1.2 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        o.rating >= s ? Icons.star : Icons.star_border,
                        color: Colors.amber,
                        size: 32,
                      ),
                    ),
                  ),
              ],
            ),
            if (o.status == 'Diterima') ...[
              const SizedBox(height: 8),
              PButton(
                'Ajukan Komplen',
                () => complain(c),
                icon: Icons.report_problem,
                outline: true,
              ),
            ],
          ],
        ],
      ),
    );
  }
}
