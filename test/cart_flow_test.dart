import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sandalbarunofb/main.dart';

/// Test alur keranjang & wishlist: klik tombol di UI harus benar-benar
/// menulis dokumen ke Firestore (backend palsu), bukan cuma mengubah
/// list di memori.
void main() {
  late FakeFirebaseFirestore fake;

  setUp(() async {
    fake = FakeFirebaseFirestore();
    Refs.useTestBackend(fake, 'u1');

    await fake.collection('products').doc('1').set({
      'name': 'Clogs',
      'emoji': '🩴',
      'price': 350000,
      'rating': 4.6,
      'stock': 5,
      'active': true,
    });

    app.resetPersonal();
    app.attach('u1', isAdmin: false);
  });

  tearDown(() {
    app.detach();
    Refs.resetTestBackend();
  });

  /// Beri kesempatan stream Firestore palsu mengirim snapshot: koneksi
  /// dibuka di luar zona fake-async, jadi butuh async nyata.
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: Shell()));
    await flush(tester);
  }

  testWidgets('tombol "+ Tambah" di beranda menulis dokumen cart',
      (tester) async {
    await pumpHome(tester);

    expect(find.text('+ Tambah'), findsWidgets);

    await tester.tap(find.text('+ Tambah').first);
    await flush(tester);

    final docs =
        (await fake.collection('users').doc('u1').collection('cart').get())
            .docs;
    expect(docs.length, 1, reason: 'klik + Tambah harus menulis ke Firestore');
    expect(docs.first.data()['productId'], '1');
    expect(docs.first.data()['price'], 350000);
    expect(app.cart.length, 1, reason: 'cache lokal ikut terisi');
  });

  testWidgets('tab Keranjang menampilkan isi cart dari server', (tester) async {
    await fake.collection('users').doc('u1').collection('cart').doc('c1').set({
      'productId': '1',
      'name': 'Clogs',
      'emoji': '🩴',
      'price': 350000,
      'qty': 1,
      'addedAt': '2026-01-01T00:00:00.000Z',
    });

    await pumpHome(tester);
    await tester.tap(find.text('Keranjang').first);
    await flush(tester);

    expect(find.textContaining('Keranjang Belanja'), findsOneWidget);
    expect(find.text('Clogs'), findsWidgets);
    expect(app.cartTotal, 350000);
  });

  testWidgets('stepper minus di keranjang menghapus dokumennya',
      (tester) async {
    await fake.collection('users').doc('u1').collection('cart').doc('c1').set({
      'productId': '1',
      'name': 'Clogs',
      'emoji': '🩴',
      'price': 350000,
      'qty': 1,
      'addedAt': '2026-01-01T00:00:00.000Z',
    });

    await pumpHome(tester);
    await tester.tap(find.text('Keranjang').first);
    await flush(tester);

    await tester.tap(find.byIcon(Icons.remove).first);
    await flush(tester);

    final docs =
        (await fake.collection('users').doc('u1').collection('cart').get())
            .docs;
    expect(docs, isEmpty, reason: 'minus harus menghapus dokumen cart');
    expect(app.cart.length, 0);
  });

  test('mutasi langsung app.add juga tersimpan (write-through)', () async {
    app.add(const Product('1', 'Clogs', '🩴', 350000, 4.6));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final docs =
        (await fake.collection('users').doc('u1').collection('cart').get())
            .docs;
    expect(docs.length, 1);
  });
}
