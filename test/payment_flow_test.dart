import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sandalbarunofb/models/order_model.dart';
import 'package:sandalbarunofb/models/product_model.dart';
import 'package:sandalbarunofb/views/customer/payment_view.dart';
import 'package:sandalbarunofb/views/widgets/proof_image.dart';

/// Payment dulu kelihatan "berhasil" padahal tidak ada yang tersimpan: bukti
/// bayar disimpan sebagai path file lokal (`XFile.path` = blob URL di web) dan
/// status ditulis lewat setter model yang menembak tanpa di-`await`.
///
/// Sekarang bukti disimpan sebagai data URL base64 (bisa dibuka admin dari
/// perangkat mana pun) dan pengirimannya di-`await`. Test ini menjaga dua hal
/// itu: konversi bukti + tampilannya di layar pelanggan.
void main() {
  group('proofDataUrl', () {
    test('byte gambar jadi data URL yang bisa dibaca balik', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final url = proofDataUrl(bytes);

      expect(url, isNotNull);
      expect(url, startsWith('data:image/jpeg;base64,'));
      expect(base64Decode(url!.split(',').last), bytes);
    });

    test('gambar kebesaran / kosong ditolak, bukan dipotong diam-diam', () {
      expect(proofDataUrl(Uint8List(kProofMaxBytes + 1)), isNull);
      expect(proofDataUrl(Uint8List(0)), isNull);
    });

    test('jenis gambar ditebak dari magic bytes kalau mime kosong', () {
      final png = Uint8List.fromList(
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9, 9],
      );
      expect(proofDataUrl(png), startsWith('data:image/png;base64,'));
      expect(
        proofDataUrl(png, mime: 'image/webp'),
        startsWith('data:image/webp;base64,'),
      );
    });
  });

  group('proofImage', () {
    // PNG 1x1 transparan.
    const png1x1 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/'
        'q842iQAAAABJRU5ErkJggg==';

    testWidgets('data URL dirender sebagai gambar', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: proofImage('data:image/png;base64,$png1x1'))),
      );
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('data URL rusak tidak bikin crash, cuma pesan', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: proofImage('data:image/png;base64,%%rusak'))),
      );
      expect(find.textContaining('rusak'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('path file lokal lama dijelaskan, bukan dirender', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: proofImage('/data/user/0/cache/IMG_01.jpg')),
        ),
      );
      expect(find.textContaining('file lokal'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  });

  group('PaymentPage', () {
    final order = Order(
      'ord-1',
      [Product('1', 'Cloud Slide', '🩴', 350000, 1)],
      380000,
      'Transfer ke Admin',
    );

    testWidgets('layar bayar nampilin total + tombol unggah bukti', (tester) async {
      await tester.pumpWidget(MaterialApp(home: PaymentPage(order)));

      expect(find.textContaining('Transfer ke rekening Admin'), findsOneWidget);
      expect(find.text('Unggah Bukti Pembayaran'), findsOneWidget);
      expect(find.textContaining('Rp'), findsWidgets);

      await tester.pumpWidget(const SizedBox()); // lepas timer countdown
    });

    testWidgets('metode QRIS nampilin instruksi scan', (tester) async {
      final qris = Order('ord-2', const [], 100000, 'QRIS');
      await tester.pumpWidget(MaterialApp(home: PaymentPage(qris)));

      expect(find.textContaining('Scan dengan'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}