import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../widgets/common_widgets.dart';

/// Kelola voucher katalog (`vouchers/{code}`) — sebelumnya hanya bisa lewat
/// seed/REST emulator. Rules: `allow write: if admin()` ✓.
class AdminVouchers extends StatefulWidget {
  const AdminVouchers({super.key});
  @override
  State<AdminVouchers> createState() => _AdminVouchersState();
}

class _AdminVouchersState extends State<AdminVouchers> {
  final _cat = CatalogRepository();

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: subBar('Kelola Voucher'),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: pink,
          foregroundColor: Colors.white,
          onPressed: () => _dialog(c),
          icon: const Icon(Icons.add),
          label: const Text('Tambah'),
        ),
        body: StreamBuilder<List<VoucherEntry>>(
          stream: _cat.watchVoucherCatalog(),
          builder: (_, s) {
            if (s.hasError) {
              return emptyState(
                icon: Icons.confirmation_number_outlined,
                title: 'Gagal memuat voucher',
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
                icon: Icons.confirmation_number_outlined,
                title: 'Belum ada voucher',
                subtitle:
                    'Voucher yang dibuat di sini langsung bisa dipakai '
                    'pelanggan saat checkout.',
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
              children: [for (final v in list) _tile(c, v)],
            );
          },
        ),
      );

  Widget _tile(BuildContext c, VoucherEntry v) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: card(),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          v.code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: .3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!v.isActive)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: .1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'Nonaktif',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.red,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Potongan ${rp(v.value)}'
                    '${v.minSpend > 0 ? ' • min. belanja ${rp(v.minSpend)}' : ''}'
                    ' • ${v.perUserLimit}x per akun',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: ink.withValues(alpha: .6),
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: v.isActive,
              activeThumbColor: pink,
              onChanged: (val) async {
                try {
                  await _cat.upsertVoucher(v.code, {'isActive': val});
                } catch (e) {
                  if (!c.mounted) return;
                  toast(c, 'Gagal: $e', secs: 3);
                }
              },
            ),
            IconButton(
              tooltip: 'Hapus voucher',
              onPressed: () => _confirmDelete(c, v.code),
              icon: Icon(
                Icons.delete_outline,
                color: Colors.red.withValues(alpha: .75),
              ),
            ),
          ],
        ),
      );

  Future<void> _confirmDelete(BuildContext c, String code) async {
    final yes = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('Hapus voucher?'),
        content: Text(
          'Kode $code akan dihapus dan tidak bisa dipakai lagi '
          'saat checkout.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true || !c.mounted) return;
    try {
      await _cat.deleteVoucher(code);
      if (c.mounted) toast(c, 'Voucher $code dihapus');
    } catch (e) {
      if (c.mounted) toast(c, 'Gagal: $e', secs: 3);
    }
  }

  /// Tambah / edit voucher. Field angka disaring dulu supaya `value` tidak
  /// pernah tersimpan 0 (voucher tanpa potongan tidak ada gunanya).
  Future<void> _dialog(BuildContext c, [VoucherEntry? edit]) async {
    final code = TextEditingController(text: edit?.code ?? '');
    final value = TextEditingController(text: '${edit?.value ?? 0}');
    final minSpend = TextEditingController(text: '${edit?.minSpend ?? 0}');
    final limit = TextEditingController(text: '${edit?.perUserLimit ?? 1}');

    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(edit == null ? 'Tambah Voucher' : 'Edit ${edit.code}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(code, hint: 'Kode (mis. LEBARAN10)'),
            const SizedBox(height: 10),
            field(value, hint: 'Potongan rupiah', kb: TextInputType.number),
            const SizedBox(height: 10),
            field(
              minSpend,
              hint: 'Minimal belanja (0 = tanpa syarat)',
              kb: TextInputType.number,
            ),
            const SizedBox(height: 10),
            field(
              limit,
              hint: 'Batas pemakaian per akun',
              kb: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    final cCode = code.text.trim().toUpperCase();
    final cValue = int.tryParse(value.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final cMin = int.tryParse(minSpend.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final cLimit = int.tryParse(limit.text.replaceAll(RegExp(r'\D'), '')) ?? 1;
    code.dispose();
    value.dispose();
    minSpend.dispose();
    limit.dispose();

    if (ok != true || !c.mounted) return;
    if (cCode.isEmpty) {
      toast(c, 'Kode voucher wajib diisi');
      return;
    }
    if (cValue <= 0) {
      toast(c, 'Potongan wajib lebih dari 0');
      return;
    }
    try {
      await _cat.upsertVoucher(cCode, {
        'code': cCode,
        'type': 'fixed',
        'value': cValue,
        'minSpend': cMin,
        'perUserLimit': cLimit < 1 ? 1 : cLimit,
        'isActive': edit?.isActive ?? true,
      });
      if (c.mounted) toast(c, 'Voucher $cCode tersimpan');
    } catch (e) {
      if (c.mounted) toast(c, 'Gagal: $e', secs: 3);
    }
  }
}
