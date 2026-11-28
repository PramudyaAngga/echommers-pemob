import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../controllers/app_controller.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/order_model.dart';
import '../widgets/common_widgets.dart';
import '../widgets/proof_image.dart';

class PaymentPage extends StatefulWidget {
  final Order o;
  const PaymentPage(this.o, {super.key});
  @override
  State<PaymentPage> createState() => _PayState();
}

class _PayState extends State<PaymentPage> {
  Order get o => widget.o;

  Future<void> expire() async {
    if (o.status != 'Menunggu Pembayaran') return;
    try {
      await app.cancelOrder(o.id);
    } catch (_) {
      // Server menolak/mati: biarkan status apa adanya, user lihat dialog di bawah.
    }
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Pembayaran Dibatalkan'),
        content: const Text(
          'Batas waktu 30 menit habis, pesanan otomatis dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> openWallet() async {
    if (kIsWeb) {
      toast(
        context,
        'Di browser aplikasi ${o.method} nggak bisa dibuka. Bayar lewat '
        'transfer/QRIS, lalu unggah buktinya di bawah.',
        secs: 4,
      );
      return;
    }
    const links = {'GoPay': 'gojek://', 'OVO': 'ovo://', 'DANA': 'dana://'};
    try {
      final ok = await launchUrl(
        Uri.parse(links[o.method]!),
        mode: LaunchMode.externalApplication,
      );
      if (!ok) throw 'gagal';
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Aplikasi ${o.method} belum terpasang')),
        );
      }
    }
  }

  /// Pelanggan mengunggah bukti bayar; Admin yang memverifikasi (bukan otomatis).
  ///
  /// Bukti disimpan sebagai **data URL** di dokumen pesanan (bukan path file
  /// lokal — di web `Image.file` tidak ada, dan admin biasanya memverifikasi
  /// dari perangkat lain), lalu status dipindahkan Functions `setOrderStatus`.
  /// Semua di-`await`: kalau gagal, user dapat pesan error, bukan dialog
  /// "terkirim" padahal tidak ada yang tersimpan.
  Future<bool> confirm() async {
    if (o.status != 'Menunggu Pembayaran') {
      toast(context, 'Status pesanan sudah berubah (${o.status}).', secs: 3);
      return false;
    }
    final f = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
      maxWidth: 1280,
    );
    if (f == null || !mounted) return false;

    final bytes = await f.readAsBytes();
    final proof = proofDataUrl(bytes, mime: f.mimeType);
    if (proof == null) {
      if (mounted) {
        toast(
          context,
          'Fotonya kebesaran (${(bytes.length / 1024).round()} KB, maks '
          '${kProofMaxBytes ~/ 1024} KB). Screenshot bukti transfernya aja.',
          secs: 4,
        );
      }
      return false;
    }

    try {
      await app.submitPayProof(o.id, proof);
    } catch (e) {
      if (mounted) toast(context, 'Gagal kirim bukti bayar: $e', secs: 4);
      return false;
    }
    if (!mounted) return false;

    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Bukti Pembayaran Terkirim'),
        content: const Text(
          'Admin akan memeriksa pembayaranmu. Status pesanan otomatis berubah setelah terverifikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    return true;
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: Text('Bayar via ${o.method}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(child: Countdown(1800, expire)),
            const SizedBox(height: 6),
            const Center(
              child: Text(
                'Selesaikan pembayaran maks. 30 menit',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                rp(o.total),
                style: const TextStyle(
                  color: pink,
                  fontWeight: FontWeight.w800,
                  fontSize: 32,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (o.method == 'QRIS')
              Container(
                padding: const EdgeInsets.all(16),
                decoration: card(),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/images/qris.png',
                      height: 300,
                      errorBuilder: (_, _, _) => Container(
                        height: 240,
                        width: 240,
                        decoration: BoxDecoration(
                          color: soft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.qr_code_2, size: 150, color: pink),
                            SizedBox(height: 6),
                            Text(
                              'QRIS $storeName',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: pink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Scan dengan GoPay, OVO, DANA, atau m-banking',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else if (o.method == 'Transfer ke Admin')
              Container(
                padding: const EdgeInsets.all(16),
                decoration: card(),
                child: Text(
                  'Transfer ke rekening Admin\n$adminBank\nLalu unggah bukti transfer di bawah.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              )
            else ...[
              PButton(
                'Buka aplikasi ${o.method}',
                openWallet,
                icon: Icons.open_in_new,
              ),
              if (kIsWeb)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Dari browser, aplikasi ${o.method} nggak bisa dibuka. '
                    'Transfer ke $adminBank, lalu unggah buktinya di bawah.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            PButton(
              'Unggah Bukti Pembayaran',
              confirm,
              icon: Icons.upload_file,
            ),
          ],
        ),
      );
}
