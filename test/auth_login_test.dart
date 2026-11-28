import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sandalbarunofb/controllers/auth_controller.dart';
import 'package:sandalbarunofb/models/user_model.dart';
import 'package:sandalbarunofb/views/auth/login_view.dart';
import 'package:sandalbarunofb/views/auth/register_view.dart';

/// Regresi buat masalah "login gagal terus tapi nggak tahu kenapa":
/// layar login harus jujur soal mode koneksi, dan pesan errornya harus
/// kepakai (bukan cuma "Gagal: ...").
///
/// Di test `Auth.firebaseOn` selalu false (nggak ada Firebase), jadi yang
/// diuji di sini adalah tampilan mode lokal + jalur validasi.
void main() {
  setUp(() {
    Auth.firebaseOn = false;
    Auth.user.value = null;
  });

  testWidgets('layar login nampilin mode koneksi yang lagi dipakai',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: Login()));
    await tester.pumpAndSettle();

    // Tanpa Firebase = mode lokal, dan itu HARUS kelihatan di layar.
    expect(find.textContaining('Mode lokal'), findsOneWidget);
    expect(Auth.modeLabel, contains('Mode lokal'));

    // Field & tombol utama ada.
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Kata Sandi'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
  });

  testWidgets('Masuk dengan email kosong kasih pesan jelas, bukan crash',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: Login()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Masuk'));
    await tester.pump(); // snackbar muncul
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Isi email dan kata sandi.'), findsOneWidget);
  });

  testWidgets('layar daftar juga nampilin mode koneksi', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: Register()));
    await tester.pumpAndSettle();

    // Halaman daftar itu tempat user paling sering bingung — harus jelas juga.
    expect(find.textContaining('Mode lokal'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Daftar'), findsOneWidget);
  });

  group('validasi di controller', () {
    test('register nolak username < 3 karakter', () {
      expect(
        () => Auth.register('ab', 'uji@contoh.test', 'rahasia123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Username minimal 3'),
          ),
        ),
      );
    });

    test('register nolak email tanpa domain', () {
      expect(
        () => Auth.register('Uji', 'uji@contoh', 'rahasia123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Format email tidak valid'),
          ),
        ),
      );
    });

    test('register nolak password < 6 karakter', () {
      expect(
        () => Auth.register('Uji', 'uji@contoh.test', '123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('minimal 6 karakter'),
          ),
        ),
      );
    });

    test('login akun yang belum terdaftar (mode lokal) kasih pesan jelas', () {
      expect(
        () => Auth.login('gak-ada@contoh.test', 'rahasia123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Email atau kata sandi salah'),
          ),
        ),
      );
    });

    test('daftar lalu masuk di mode lokal jalan', () async {
      const mail = 'regresi_login@contoh.test';
      await Auth.register('Regresi', mail, 'rahasia123');
      expect(Auth.user.value?.email, mail);
      expect(Auth.user.value?.name, 'Regresi');

      Auth.user.value = null;
      await Auth.login(mail, 'rahasia123');
      expect(Auth.user.value?.email, mail);
    });
  });
}