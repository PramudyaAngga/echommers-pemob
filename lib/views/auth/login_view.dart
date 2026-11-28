import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../core/constants.dart';
import '../../core/env.dart';
import '../../core/theme.dart';
import '../../models/user_model.dart';
import '../widgets/common_widgets.dart';
import 'phone_login_view.dart';
import 'register_view.dart';

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final mail = TextEditingController(), pass = TextEditingController();
  bool hide = true;

  @override
  void dispose() {
    mail.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> forgot() async {
    final t = TextEditingController(text: mail.text.trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Reset kata sandi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Kami kirim tautan reset ke emailmu.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            field(t, hint: 'nama@email.com', kb: TextInputType.emailAddress),
          ],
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
    final emailText = t.text;
    t.dispose();
    if (ok != true || !mounted) return;
    try {
      await Auth.resetPassword(emailText);
      if (mounted) {
        toast(
          context,
          'Tautan reset dikirim. Cek emailmu (termasuk folder spam).',
          secs: 4,
        );
      }
    } on AuthException catch (e) {
      if (mounted) toast(context, e.message, secs: 4);
    }
  }

  /// Emulator sering di-restart → akun uji lama hilang dan login jadi gagal
  /// terus. Tombol ini bikin akun baru sekaligus langsung masuk.
  Future<void> _quickTest(BuildContext c) async {
    final n = DateTime.now().millisecondsSinceEpoch % 100000;
    final em = 'uji$n@contoh.test';
    const pw = 'rahasia123';
    mail.text = em;
    pass.text = pw;
    setState(() {});
    await authRun(c, () async {
      try {
        await Auth.register('Uji $n', em, pw);
      } on AuthException {
        await Auth.login(em, pw); // emailnya sudah ada → langsung masuk
      }
    });
  }

  /// Satu pintu buat login: dipakai tombol "Masuk" maupun tombol Enter di
  /// keyboard. Balikin `false` kalau gagal → tombol berhenti loading (lihat PButton).
  Future<bool> _submit(BuildContext c) =>
      authRun(c, () => Auth.login(mail.text, pass.text));

  // ───────────── tampilan ─────────────

  /// Nama toko yang tenang di atas — login itu pintu masuk, bukan etalase.
  Widget _brand() => Row(
    children: [
      Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: soft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pink.withValues(alpha: .14)),
        ),
        child: const Icon(Icons.storefront, color: pink, size: 24),
      ),
      const SizedBox(width: 12),
      // Dinamakan Expanded: tanpa ini barisnya meluber 60px di layar sempit
      // (lebar konten cuma 400px) dan test langsung gagal.
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              storeName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: ink,
                letterSpacing: -.3,
              ),
            ),
            Text(
              'Sandal Crocs & Jibbitz',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: ink.withValues(alpha: .45),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: pink.withValues(alpha: .2)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.verified, size: 12, color: pink),
            SizedBox(width: 4),
            Text(
              'Toko resmi',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: pink,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _label(String t) => Text(
    t,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: ink.withValues(alpha: .62),
      letterSpacing: .3,
    ),
  );

  Widget _field(
    TextEditingController t,
    String hint,
    IconData i, {
    bool pw = false,
    bool hide = true,
    VoidCallback? toggle,
    TextInputType? kb,
    TextInputAction? action,
    String? autofill,
    ValueChanged<String>? onSubmitted,
  }) {
    final faint = ink.withValues(alpha: .38);
    final line = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: ink.withValues(alpha: .08)),
    );
    return TextField(
      controller: t,
      obscureText: pw && hide,
      keyboardType: kb,
      autocorrect: !pw,
      enableSuggestions: !pw,
      textInputAction: action,
      autofillHints: autofill == null ? null : [autofill],
      onSubmitted: onSubmitted,
      cursorColor: pink,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: ink.withValues(alpha: .32),
        ),
        prefixIcon: Icon(i, size: 20, color: faint),
        suffixIcon: pw
            ? IconButton(
                onPressed: toggle,
                tooltip: hide ? 'Tampilkan kata sandi' : 'Sembunyikan kata sandi',
                icon: Icon(
                  hide
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                  color: faint,
                ),
              )
            : null,
        filled: true,
        fillColor: lav,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 18),
        border: line,
        enabledBorder: line,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: pink, width: 1.4),
        ),
      ),
    );
  }

  Widget _form(BuildContext c) => Container(
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: ink.withValues(alpha: .06)),
      boxShadow: [
        BoxShadow(
          color: pink.withValues(alpha: .07),
          blurRadius: 24,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('Email'),
        const SizedBox(height: 8),
        _field(
          mail,
          'nama@email.com',
          Icons.alternate_email,
          kb: TextInputType.emailAddress,
          action: TextInputAction.next,
          autofill: AutofillHints.email,
          onSubmitted: (_) => FocusScope.of(c).nextFocus(),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            // Expanded, bukan Flexible: label ambil SISA ruang persis sampai
            // tepi kanan field, jadi "Lupa sandi?" selalu mentok kanan dan
            // barisnya nggak pernah overflow di layar sempit.
            Expanded(child: _label('Kata Sandi')),
            Bouncy(
              onTap: forgot,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Lupa sandi?',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: pink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _field(
          pass,
          'Masukkan kata sandi',
          Icons.lock_outline,
          pw: true,
          hide: hide,
          toggle: () => setState(() => hide = !hide),
          action: TextInputAction.done,
          autofill: AutofillHints.password,
          onSubmitted: (_) => _submit(c),
        ),
        const SizedBox(height: 18),
        PButton(
          'Masuk',
          () => _submit(c),
          icon: Icons.login,
        ),
        if (Env.useEmulator) ...[
          const SizedBox(height: 12),
          Center(
            child: Bouncy(
              onTap: () => _quickTest(c),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.science_outlined,
                        size: 15,
                        color: ink.withValues(alpha: .45),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Bikin akun uji & masuk (emulator)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ink.withValues(alpha: .5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _or() => Row(
    children: [
      Expanded(child: Divider(height: 1, color: ink.withValues(alpha: .08))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'atau masuk dengan',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: ink.withValues(alpha: .38),
            letterSpacing: .2,
          ),
        ),
      ),
      Expanded(child: Divider(height: 1, color: ink.withValues(alpha: .08))),
    ],
  );

  Widget _perks() => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: soft.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.workspace_premium_outlined,
              size: 14,
              color: pink.withValues(alpha: .75),
            ),
            const SizedBox(width: 6),
            Text(
              'Poin · Voucher · Wishlist · Lacak pesanan',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: ink.withValues(alpha: .5),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _footer(BuildContext c) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      // Flexible: teks "Belum punya akun?" dipotong, bukan meluber, kalau
      // lebar layar nggak cukup (font test pakai kotak penuh → gampang lebih lebar).
      Flexible(
        child: Text(
          'Belum punya akun?',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: ink.withValues(alpha: .55)),
        ),
      ),
      Bouncy(
        onTap: () => Navigator.push(
          c,
          MaterialPageRoute(builder: (_) => const Register()),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(
            'Daftar sekarang',
            style: TextStyle(
              fontSize: 13,
              color: pink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: bg,
    // Wash tipis dari warna tema yang sudah ada (soft → bg): kasih kedalaman
    // di area atas tanpa memperkenalkan warna baru.
    body: Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [soft.withValues(alpha: .55), bg, bg],
          stops: const [0, .26, 1],
        ),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                pop(0, _brand()),
                const SizedBox(height: 28),
                pop(
                  1,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Masuk ke akunmu',
                        style: TextStyle(
                          fontSize: 28,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          letterSpacing: -.7,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 330),
                        child: Text(
                          'Sandal & charms favoritmu masih nungguin. Masuk buat '
                          'lanjut belanja dan lihat pesananmu.',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: ink.withValues(alpha: .5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                pop(2, _form(c)),
                const SizedBox(height: 22),
                pop(3, _or()),
                const SizedBox(height: 14),
                pop(
                  4,
                  Row(
                    children: [
                      Expanded(
                        child: PButton(
                          'Google',
                          () => authRun(c, Auth.google),
                          icon: Icons.g_mobiledata,
                          outline: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PButton(
                          'Nomor HP',
                          () => Navigator.push(
                            c,
                            MaterialPageRoute(builder: (_) => const PhoneLogin()),
                          ),
                          icon: Icons.sms_outlined,
                          outline: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                pop(5, _perks()),
                const SizedBox(height: 16),
                pop(6, _footer(c)),
                // Banner status server dipindah ke bawah: informasi dev nggak
                // boleh motong alur baca hero → form.
                const SizedBox(height: 16),
                pop(7, authModeNotice(margin: EdgeInsets.zero)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
