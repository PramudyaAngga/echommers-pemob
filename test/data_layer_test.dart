import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sandalbarunofb/data/sync.dart';
import 'package:sandalbarunofb/models/address_model.dart';
import 'package:sandalbarunofb/models/message_model.dart';
import 'package:sandalbarunofb/models/notification_model.dart';
import 'package:sandalbarunofb/models/order_model.dart';
import 'package:sandalbarunofb/models/product_model.dart';
import 'package:sandalbarunofb/models/store_config.dart';

/// Test data layer fase 1: konversi model ↔ Firestore dan hook write-through.
void main() {
  group('Product', () {
    test('toMap/fromMap bolak-balik utuh', () {
      const p = Product('7', 'Uji Slide', '🩴', 123000, 4.5,
          stock: 9, desc: 'empuk', category: 'sandal');
      final back = Product.fromMap('7', p.toMap());
      expect(back.id, '7');
      expect(back.name, 'Uji Slide');
      expect(back.price, 123000);
      expect(back.rating, 4.5);
      expect(back.stock, 9);
      expect(back.desc, 'empuk');
      expect(back.active, isTrue);
    });

    test('fromMap tahan data kosong/partial', () {
      final p = Product.fromMap('9', const {});
      expect(p.name, isEmpty);
      expect(p.price, 0);
      expect(p.emoji, '🩴');
    });

    test('harga integer & double sama-sama diterima', () {
      expect(Product.fromMap('1', {'price': 350000}).price, 350000);
      expect(Product.fromMap('1', {'price': 350000.0, 'rating': 5}).rating, 5.0);
    });
  });

  group('Order', () {
    test('status/rating/proof tersimpan di map', () {
      final o = Order('SL-1', const [Product('1', 'A', '🩴', 1000, 0)], 1000, 'GoPay',
          userId: 'uid1', createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5));
      o.status = 'Dikirim';
      o.rating = 5;
      o.resi = 'JP123';

      final m = o.toMap();
      expect(m['status'], 'Dikirim');
      expect(m['rating'], 5);
      expect(m['resi'], 'JP123');
      expect(m['userId'], 'uid1');
      expect(m['createdAt'], '2026-01-02T03:04:05.000Z');
      expect((m['items'] as List).first['productId'], '1');
    });

    test('fromMap memulihkan item & status', () {
      final o = Order.fromMap({
        'id': 'SL-2',
        'userId': 'uid2',
        'method': 'QRIS',
        'total': 410000,
        'status': 'Selesai',
        'rating': 4,
        'items': [
          {'productId': '3', 'name': 'Sunshine', 'emoji': '🩴', 'price': 410000, 'qty': 1}
        ],
      });
      expect(o.id, 'SL-2');
      expect(o.status, 'Selesai');
      expect(o.items.single.name, 'Sunshine');
      expect(o.total, 410000);
    });

    test('setter memanggil onPatch (write-through ke repo)', () async {
      final calls = <Map<String, dynamic>>[];
      Order.onPatch = (id, patch) async => calls.add({'id': id, ...patch});
      final o = Order('SL-3', const [], 0, 'GoPay');
      o.status = 'Dikemas';
      o.courier = 'JNE';
      await Future<void>.delayed(Duration.zero);
      expect(calls.length, 2);
      expect(calls.first['status'], 'Dikemas');
      expect(calls.last['courier'], 'JNE');

      // saat menerapkan snapshot server, patch harus diam
      SyncGuard.run(() => o.status = 'Selesai');
      await Future<void>.delayed(Duration.zero);
      expect(calls.length, 2);
      Order.onPatch = null;
    });
  });

  group('Address', () {
    test('perubahan field men-trigger onChanged', () {
      var hits = 0;
      Address.onChanged = (_) async => hits++;
      final a = Address('Rumah', 'Jason', '0812', 'Jl. Mawar 1', id: 'addr1');
      a.text = 'Jl. Mawar 2';
      expect(hits, 1);
      expect(a.toMap()['text'], 'Jl. Mawar 2');
      expect(Address.fromMap('addr1', a.toMap()).id, 'addr1');
      Address.onChanged = null;
    });
  });

  group('Nt & Msg', () {
    test('unread=true -> read=false di map', () {
      final n = Nt('Promo', 'Diskon 10%', 'baru saja', 'promo',
          const IconData(0xe000, fontFamily: 'MaterialIcons'),
          unread: true);
      expect(n.toMap()['read'], isFalse);
      n.unread = false;
      expect(n.toMap()['read'], isTrue);
    });

    test('Msg menyimpan arah & waktu', () {
      final m = Msg('halo', true, createdAt: DateTime.utc(2026, 5, 1));
      final map = m.toMap('uid9');
      expect(map['from'], 'user');
      expect(map['senderId'], 'uid9');
      final back = Msg.fromMap(map);
      expect(back.me, isTrue);
      expect(back.text, 'halo');
    });
  });

  group('StoreConfig', () {
    test('default & ongkir', () {
      const c = StoreConfig();
      expect(c.shippingFor(499999), 10000);
      expect(c.shippingFor(500000), 0);
    });

    test('fromMap membaca promo & field', () {
      final c = StoreConfig.fromMap({
        'storeName': 'Toko Uji',
        'flatShipping': 12000,
        'freeShippingMin': 100000,
        'promoCodes': {'HEMAT': 20000},
      });
      expect(c.storeName, 'Toko Uji');
      expect(c.promoCodes['HEMAT'], 20000);
      expect(c.shippingFor(50000), 12000);
    });
  });

  group('RemoteList / RemoteSet', () {
    test('add & remove memicu hook, replaceAll tidak', () {
      final added = <String>[];
      final removed = <String>[];
      final list = RemoteList<String>(
        initial: const ['a'],
        onInsert: (v, _) => added.add(v),
        onRemove: removed.add,
      );
      list.add('b');
      list.insert(0, 'c');
      list.remove('a');
      expect(added, ['b', 'c']);
      expect(removed, ['a']);

      // snapshot dari server tidak boleh memicu hook
      list.replaceAll(['x', 'y']);
      expect(added, ['b', 'c']);
      expect(list, ['x', 'y']);
    });

    test('clear memicu onRemove untuk semua item', () {
      final removed = <int>[];
      final list = RemoteList<int>(initial: [1, 2, 3], onRemove: removed.add);
      list.clear();
      expect(list, isEmpty);
      expect(removed, [1, 2, 3]);
    });

    test('RemoteSet wishlist', () {
      final on = <String>[], off = <String>[];
      final set = RemoteSet<String>(onAdd: on.add, onRemove: off.add);
      set.add('1');
      set.add('1'); // duplikat tidak memicu hook lagi
      set.remove('1');
      expect(on, ['1']);
      expect(off, ['1']);
    });
  });
}