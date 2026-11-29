import 'dart:async';

import 'package:flutter/material.dart';

import '../data/functions.dart';
import '../core/constants.dart';
import '../data/repositories.dart';
import '../data/sync.dart';
import '../models/address_model.dart';
import '../models/message_model.dart';
import '../models/notification_model.dart';
import '../models/order_model.dart';
import '../models/product_model.dart';
import '../models/store_config.dart';

/// State aplikasi = cache lokal yang dicerminkan (mirror) dari Firestore.
///
/// Alur tulis:
///   view → mutasi `app.*` / list global → hook write-through → repository
///   → Firestore → snapshot balik → [SyncGuard] → cache diperbarui.
///
/// Karena itu view lama tidak perlu diubah: `app.cart.add(p)`,
/// `o.status = 'Dikirim'`, `app.addresses.add(...)` semuanya tetap jalan,
/// tapi sekarang tersimpan di server.
class AppState extends ChangeNotifier {
  // ── repository ──
  final _catalog = CatalogRepository();
  final _users = UserRepository();
  final _addressRepo = AddressRepository();
  final _wishlistRepo = WishlistRepository();
  final _cartRepo = CartRepository();
  final _orderRepo = OrderRepository();
  final _notifRepo = NotificationRepository();
  final _chatRepo = ChatRepository();
  final _prefsRepo = PrefsRepository();
  final _voucherRepo = VoucherClaimRepository();
  final _ledgerRepo = LedgerRepository();

  // ── cache ──
  RemoteList<Product> cart = RemoteList<Product>();
  RemoteList<Order> orders = RemoteList<Order>();
  RemoteList<Address> addresses = RemoteList<Address>();
  RemoteList<Nt> notifications = RemoteList<Nt>();
  RemoteSet<String> linked = RemoteSet<String>(initial: const ['GoPay', 'OVO', 'DANA']);
  RemoteSet<String> wishlist = RemoteSet<String>();
  RemoteSet<String> usedCodes = RemoteSet<String>();
  Map<String, int> myVouchers = {};

  int _mainAddr = 0;
  String _payPref = 'GoPay';
  bool _notifOrder = true, _notifPromo = true;

  // ── data dari server ──
  StoreConfig storeConfig = const StoreConfig();
  UserProfile? profile;
  int points = 0, earned = 0;
  int escrow = 0, refunded = 0, paidSeller = 0;

  /// null = belum login / mode lokal. true = Firestore tersambung.
  bool? connected;

  /// true kalau sesi ini admin (dipakai AppState waktu memilih query pesanan).
  bool get isAdminSession => _isAdmin;

  /// Pesan error sinkronisasi (rules/permission/emulator mati).
  String? syncError;

  String? _uid;
  bool _isAdmin = false;
  bool _detached = false;
  final _subs = <StreamSubscription<dynamic>>[];
  final _seededRooms = <String>{};

  /// Dipakai dari luar (auth controller) untuk menandai masalah sinkronisasi
  /// tanpa menganggap proses login-nya sendiri gagal.
  void markSyncError(String message) {
    syncError = message;
    connected = false;
    notifyListeners();
  }

  // ─────────────────────────── attach / detach ───────────────────────────

  /// Dipanggil setelah login berhasil. Semua stream Firestore dibuka di sini.
  void attach(String uid, {required bool isAdmin}) {
    if (_uid == uid && _subs.isNotEmpty) return;
    detach();
    _detached = false;
    _uid = uid;
    _isAdmin = isAdmin;
    syncError = null;

    _wireHooks();

    _listen(_catalog.watchProducts(), (list) {
      // Repo mengirim SEMUA produk. Pelanggan hanya boleh melihat yang
      // aktif; admin melihat semuanya supaya produk yang disembunyikan
      // bisa ditampilkan kembali lewat layar edit.
      final visible =
          _isAdmin ? list : [for (final p in list) if (p.active) p];
      products = RemoteList<Product>(
        initial: visible,
        onInsert: (p, _) => _catalog.createProduct(p),
        onRemove: (p) => _catalog.deleteProduct(p.id),
      );
      notifyListeners();
    });

    _listen(_catalog.watchConfig(), (cfg) {
      storeConfig = cfg;
      applyStoreConfig(cfg);
      notifyListeners();
    });

    _listen(_catalog.watchVouchers(), (codes) {
      myVouchers = {...myVouchers, ...codes};
      notifyListeners();
    });

    _listen(_users.watchProfile(), (p) {
      profile = p;
      if (p != null) {
        points = p.points;
        earned = p.earned;
      }
      notifyListeners();
    });

    _listen(_cartRepo.watch(), (list) => cart.replaceAll(list));
    _listen(_addressRepo.watch(), (list) => addresses.replaceAll(list));
    _listen(_wishlistRepo.watch(), (ids) => wishlist.replaceAll(ids));
    _listen(_notifRepo.watchMine(), (list) => notifications.replaceAll(list));
    _listen(_prefsRepo.watch(), _applyPrefs);

    // Voucher yang dimiliki (ditulis Functions `claimVoucher`).
    _listen(_voucherRepo.watchMine(), (m) {
      myVouchers = {...myVouchers, ...m};
      notifyListeners();
    });

    // Ledger server = sumber angka dompet (escrow, refund, dana ke penjual).
    _listen(_ledgerRepo.watchMine(), _applyLedger);

    _listen(
      isAdmin ? _orderRepo.watchAll() : _orderRepo.watchMine(),
      (list) {
        orders.replaceAll(list);
        _recomputeLedger();
        notifyListeners();
      },
    );

    for (final room in ChatRepository.rooms) {
      // Buat dulu dokumen chat-nya (aturan rules butuh parent-nya ada),
      // baru berlangganan pesan.
      final list = (chats[room] ??= <Msg>[]);
      _chatRepo.ensureRoom(room).then((_) {
        if (_detached) return;
        _listen(_chatRepo.watchRoom(room), (msgs) {
          if (list is RemoteList<Msg>) {
            list.replaceAll(msgs);
            if (msgs.isEmpty && _seededRooms.add(room)) {
              list.add(Msg(_welcome(room), false));
            }
          }
          notifyListeners();
        });
      }).catchError((Object e) {
        debugPrint('[chat] ensureRoom $room gagal: $e');
      });
    }
  }

  /// Putus semua stream (dipakai saat logout / ganti akun).
  void detach() {
    _detached = true;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _uid = null;
    _isAdmin = false;
    connected = null;
    profile = null;
    _seededRooms.clear();
  }

  void _listen<T>(Stream<T> stream, void Function(T data) onData) {
    _subs.add(stream.listen(
      (data) {
        if (_detached) return;
        connected = true;
        // Ada data masuk = koneksi sehat lagi, hapus banner error.
        if (syncError != null) syncError = null;
        SyncGuard.run(() => onData(data));
      },
      onError: (Object e) {
        connected = false;
        syncError = e.toString();
        debugPrint('[sync] $e');
        notifyListeners();
      },
    ));
  }

  /// Pasang hook write-through ke list/set yang dipakai view.
  void _wireHooks() {
    SyncGuard.run(() {
      cart = RemoteList<Product>(
        initial: cart,
        onInsert: (p, _) => _cartRepo.add(p),
        onRemove: (p) => _cartRepo.removeOne(p),
      );
      orders = RemoteList<Order>(
        initial: orders,
        onInsert: (o, _) => _orderRepo.create(o),
        onRemove: (_) {}, // pesanan tidak pernah dihapus dari klien
      );
      addresses = RemoteList<Address>(
        initial: addresses,
        onInsert: (a, _) => _addressRepo.add(a),
        onRemove: (a) => _addressRepo.remove(a.id),
      );
      wishlist = RemoteSet<String>(
        initial: wishlist,
        onAdd: (id) => _wishlistRepo.add(id),
        onRemove: (id) => _wishlistRepo.remove(id),
      );
      linked = RemoteSet<String>(
        initial: linked,
        onAdd: (_) => _savePrefs(),
        onRemove: (_) => _savePrefs(),
      );
      usedCodes = RemoteSet<String>(
        initial: usedCodes,
        onAdd: (_) => _savePrefs(),
        onRemove: (_) => _savePrefs(),
      );

      // chat: satu RemoteList per ruang
      for (final room in ChatRepository.rooms) {
        final existing = chats[room] ?? <Msg>[];
        final seeded = existing.isEmpty ? <Msg>[Msg(_welcome(room), false)] : existing;
        chats[room] = RemoteList<Msg>(
          initial: seeded,
          onInsert: (m, _) => _chatRepo.send(room, m),
          onRemove: (_) {},
        );
      }
    });

    Address.onChanged = (a) => _addressRepo.update(a);
    Order.onPatch = (id, data) => _orderRepo.patch(id, data);
    Nt.onRead = (id, read) => _notifRepo.markRead(id, read);
  }

  // ─────────────────────────── preferensi ───────────────────────────

  int get mainAddr => _mainAddr;
  set mainAddr(int v) {
    if (_mainAddr == v) return;
    _mainAddr = v;
    _savePrefs();
  }

  String get payPref => _payPref;
  set payPref(String v) {
    if (_payPref == v) return;
    _payPref = v;
    _savePrefs();
  }

  bool get notifOrder => _notifOrder;
  set notifOrder(bool v) {
    if (_notifOrder == v) return;
    _notifOrder = v;
    _savePrefs();
  }

  bool get notifPromo => _notifPromo;
  set notifPromo(bool v) {
    if (_notifPromo == v) return;
    _notifPromo = v;
    _savePrefs();
  }

  void _savePrefs() {
    if (SyncGuard.applying || _uid == null) return;
    _prefsRepo.save({
      'mainAddr': _mainAddr,
      'payPref': _payPref,
      'linked': linked.toSet().toList(),
      'notifOrder': _notifOrder,
      'notifPromo': _notifPromo,
      'usedCodes': usedCodes.toSet().toList(),
      'myVouchers': myVouchers,
    });
  }

  void _applyPrefs(Map<String, dynamic> p) {
    if (p.isEmpty) return;
    SyncGuard.run(() {
      _mainAddr = (p['mainAddr'] as num?)?.toInt() ?? 0;
      _payPref = (p['payPref'] ?? 'GoPay') as String;
      _notifOrder = (p['notifOrder'] as bool?) ?? true;
      _notifPromo = (p['notifPromo'] as bool?) ?? true;
      final l = (p['linked'] as List?)?.cast<String>();
      if (l != null) linked.replaceAll(l);
      final u = (p['usedCodes'] as List?)?.cast<String>();
      if (u != null) usedCodes.replaceAll(u);
      final v = p['myVouchers'];
      if (v is Map) {
        myVouchers = {
          for (final e in v.entries) e.key as String: (e.value as num).toInt(),
        };
      }
    });
    notifyListeners();
  }

  // ─────────────────────────── turunan / helper ───────────────────────────

  String get tier => earned >= 500
      ? 'VIP Member'
      : earned >= 200
          ? 'Gold Member'
          : 'Regular Member';

  List<String> get activeVouchers =>
      myVouchers.keys.where((k) => !usedCodes.contains(k)).toList();

  int? voucherValue(String k) =>
      usedCodes.contains(k) ? null : (myVouchers[k] ?? promoCodes[k]);

  /// Tukar poin jadi voucher. Perhitungan & pemotongan poin terjadi di server
  /// (Functions `claimVoucher`) dalam satu transaksi — klien tidak bisa
  /// "membuat" poin atau voucher sendiri.
  Future<String?> redeem(int cost, int value) async {
    if (points < cost) return null;
    final res = await Fns.claimVoucher(pointsCost: cost, value: value);
    final code = res['code'] as String?;
    if (code == null) return null;
    update(() {
      points = (res['pointsLeft'] as num?)?.toInt() ?? points - cost;
      myVouchers[code] = value;
    });
    return code;
  }

  /// Simpan hasil edit produk dari panel admin.
  ///
  /// Edit tidak lewat `onInsert` (itu untuk produk BARU), jadi tulisannya
  /// eksplisit ke repository; daftar lokal ikut diperbarui lewat stream.
  Future<void> saveProduct(Product p) => _catalog.updateProduct(p);

  /// Checkout: dokumen pesanan dibuat Functions `placeOrder` (harga, diskon,
  /// ongkir, total, stok, escrow dihitung server), lalu cache lokal dirapikan.
  ///
  /// Melempar error kalau server menolak (stok habis, voucher tidak sah, dsb.)
  /// supaya view bisa menampilkan pesannya — bukan diam-diam gagal.
  Future<void> checkout(Order o) async {
    await _orderRepo.create(o);
    update(() {
      for (final p in o.items) {
        cart.remove(p);
      }
      if (o.voucherCode != null) usedCodes.add(o.voucherCode!);
    });
  }

  /// Pelanggan kirim bukti bayar. Bukti disimpan sebagai data URL supaya bisa
  /// dibuka admin dari perangkat mana pun (web tidak punya `Image.file`).
  ///
  /// Di-`await` dan error-nya dilempar ke view: kalau Functions mati atau
  /// transisi status ditolak, user harus tahu — dulu pesan "terkirim" muncul
  /// padahal tidak ada yang tersimpan.
  Future<void> submitPayProof(String orderId, String proof) async {
    await _orderRepo.submitProof(orderId, proof);
    update(() {}); // snapshot Firestore yang menyusul membawa status barunya
  }

  /// Konfirmasi pesanan diterima (foto bukti + status `Diterima`).
  Future<void> confirmReceived(String orderId, String proof) async {
    await _orderRepo.confirmReceived(orderId, proof);
    update(() {});
  }

  /// Batalkan pesanan (refund escrow diurus Functions).
  Future<void> cancelOrder(String orderId) async {
    await _orderRepo.cancel(orderId);
    update(() {});
  }

  /// Angka dompet dari ledger server. Kalau ledger kosong (Functions belum
  /// dijalankan / belum ada transaksi), pakai hitungan lokal dari status
  /// pesanan supaya layar tetap masuk akal.
  void _applyLedger(List<LedgerRow> rows) {
    if (rows.isEmpty) {
      _recomputeLedger();
      notifyListeners();
      return;
    }
    var e = 0, r = 0, p = 0;
    // Pesanan yang sudah selesai/refund tidak lagi dihitung "ditahan" —
    // ledger bersifat append-only, status terkini ada di dokumen ordernya.
    final settled = {
      for (final o in orders)
        if (o.status == 'Selesai' ||
            o.status == 'Refund' ||
            o.status == 'Dibatalkan')
          o.id,
    };
    for (final row in rows) {
      switch (row.type) {
        case 'escrow_hold':
          if (row.status == 'held' && !settled.contains(row.orderId)) {
            e += row.amount;
          }
        case 'escrow_refund':
          r += row.amount;
        case 'escrow_release':
          p += row.amount;
      }
    }
    escrow = e;
    refunded = r;
    paidSeller = p;
    notifyListeners();
  }

  Address? get mainAddress => addresses.isEmpty
      ? null
      : addresses[mainAddr.clamp(0, addresses.length - 1)];

  final chats = <String, List<Msg>>{
    'Penjual': <Msg>[],
    'Admin': <Msg>[],
  };

  static String _welcome(String room) => room == 'Penjual'
      ? 'Halo! Selamat datang di Swanvacation. Ada yang bisa kami bantu?'
      : 'Halo, ini Admin. Ada kendala pembayaran?';

  int get cartTotal => cart.fold(0, (s, p) => s + p.price);

  void add(Product p) => update(() => cart.add(p));

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }

  /// Dipanggil saat logout: kosongkan cache lokal (data server tetap utuh).
  void resetPersonal() {
    SyncGuard.run(() {
      cart = RemoteList<Product>();
      orders = RemoteList<Order>();
      addresses = RemoteList<Address>();
      notifications = RemoteList<Nt>();
      linked = RemoteSet<String>(initial: const ['GoPay', 'OVO', 'DANA']);
      wishlist = RemoteSet<String>();
      usedCodes = RemoteSet<String>();
      myVouchers = {};
      _mainAddr = 0;
      _payPref = 'GoPay';
      _notifOrder = _notifPromo = true;
      points = earned = 0;
      escrow = refunded = paidSeller = 0;
      for (final room in chats.keys.toList()) {
        chats[room] = <Msg>[];
      }
    });
    notifyListeners();
  }

  void _recomputeLedger() {
    var e = 0, r = 0, p = 0;
    for (final o in orders) {
      switch (o.status) {
        case 'Dikemas':
        case 'Dikirim':
        case 'Diterima':
        case 'Komplain':
          e += o.total;
        case 'Refund':
          r += o.total;
        case 'Selesai':
          p += o.total;
      }
    }
    escrow = e;
    refunded = r;
    paidSeller = p;
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }
}

final app = AppState();
final tab = ValueNotifier<int>(0);

Map<String, List<Product>> groupBy(Iterable<Product> l) {
  final g = <String, List<Product>>{};
  for (final p in l) {
    (g[p.id] ??= []).add(p);
  }
  return g;
}