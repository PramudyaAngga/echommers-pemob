import 'dart:async';
import 'dart:collection';
import 'dart:math';

/// Penjaga supaya data yang datang dari server tidak dikirim balik ke server.
///
/// Pola pakai: saat menulis hasil snapshot Firestore ke list lokal,
/// bungkus dengan [SyncGuard.run] — semua hook write-through dimatikan
/// selama blok itu, jadi tidak ada loop tulis.
class SyncGuard {
  const SyncGuard._();

  static bool applying = false;

  static R run<R>(R Function() fn) {
    final prev = applying;
    applying = true;
    try {
      return fn();
    } finally {
      applying = prev;
    }
  }

  static Future<R> runAsync<R>(Future<R> Function() fn) async {
    final prev = applying;
    applying = true;
    try {
      return await fn();
    } finally {
      applying = prev;
    }
  }
}

/// List yang meneruskan setiap mutasi ke callback (biasanya repository).
///
/// Tujuannya: UI lama yang memakai `app.cart.add(p)` / `app.orders.insert(0, o)`
/// tidak perlu ditulis ulang — mutasinya otomatis ikut tersimpan ke Firestore.
class RemoteList<T> extends ListBase<T> {
  final List<T> _items;

  /// Dipanggil setelah item masuk (add / insert).
  final void Function(T item, int index)? onInsert;

  /// Dipanggil setelah item keluar (remove / removeAt / clear).
  final void Function(T item)? onRemove;

  RemoteList({
    List<T>? initial,
    this.onInsert,
    this.onRemove,
  }) : _items = List<T>.of(initial ?? const <Never>[]);

  List<T> get raw => _items;

  /// Isi ulang dari server tanpa memicu [onInsert]/[onRemove].
  void replaceAll(Iterable<T> items) {
    SyncGuard.run(() {
      _items
        ..clear()
        ..addAll(items);
    });
  }

  @override
  int get length => _items.length;

  @override
  set length(int value) => _items.length = value;

  @override
  T operator [](int index) => _items[index];

  @override
  void operator []=(int index, T value) => _items[index] = value;

  @override
  void add(T element) {
    _items.add(element);
    if (!SyncGuard.applying) onInsert?.call(element, _items.length - 1);
  }

  @override
  void addAll(Iterable<T> iterable) {
    final start = _items.length;
    _items.addAll(iterable);
    if (!SyncGuard.applying) {
      var i = start;
      for (final e in _items.skip(start)) {
        onInsert?.call(e, i++);
      }
    }
  }

  @override
  void insert(int index, T element) {
    _items.insert(index, element);
    if (!SyncGuard.applying) onInsert?.call(element, index);
  }

  @override
  void insertAll(int index, Iterable<T> iterable) {
    _items.insertAll(index, iterable);
    if (!SyncGuard.applying) {
      var i = index;
      for (final e in iterable) {
        onInsert?.call(e, i++);
      }
    }
  }

  @override
  bool remove(Object? element) {
    final i = element is T ? _items.indexOf(element) : -1;
    if (i < 0) return false;
    removeAt(i);
    return true;
  }

  @override
  T removeAt(int index) {
    final e = _items.removeAt(index);
    if (!SyncGuard.applying) onRemove?.call(e);
    return e;
  }

  @override
  T removeLast() {
    final e = _items.removeLast();
    if (!SyncGuard.applying) onRemove?.call(e);
    return e;
  }

  @override
  void removeWhere(bool Function(T element) test) {
    final removed = <T>[];
    _items.removeWhere((e) {
      final drop = test(e);
      if (drop) removed.add(e);
      return drop;
    });
    if (!SyncGuard.applying) {
      for (final e in removed) {
        onRemove?.call(e);
      }
    }
  }

  @override
  void clear() {
    final old = List<T>.of(_items);
    _items.clear();
    if (!SyncGuard.applying) {
      for (final e in old) {
        onRemove?.call(e);
      }
    }
  }

  @override
  void sort([int Function(T a, T b)? compare]) => _items.sort(compare);

  @override
  void shuffle([Random? random]) => _items.shuffle(random);
}

/// Set yang meneruskan add/remove ke callback — dipakai wishlist & usedCodes.
class RemoteSet<T> extends SetBase<T> {
  final Set<T> _items;

  final void Function(T item)? onAdd;
  final void Function(T item)? onRemove;

  RemoteSet({Iterable<T>? initial, this.onAdd, this.onRemove})
      : _items = <T>{...?initial};

  Set<T> get raw => _items;

  void replaceAll(Iterable<T> items) {
    SyncGuard.run(() {
      _items
        ..clear()
        ..addAll(items);
    });
  }

  @override
  bool add(T value) {
    final added = _items.add(value);
    if (added && !SyncGuard.applying) onAdd?.call(value);
    return added;
  }

  @override
  bool remove(Object? value) {
    final removed = _items.remove(value);
    if (removed && !SyncGuard.applying) onRemove?.call(value as T);
    return removed;
  }

  @override
  bool contains(Object? element) => _items.contains(element);

  @override
  Iterator<T> get iterator => _items.iterator;

  @override
  int get length => _items.length;

  @override
  T? lookup(Object? element) => _items.lookup(element);

  @override
  Set<T> toSet() => Set<T>.of(_items);

  @override
  void clear() {
    final old = List<T>.of(_items);
    _items.clear();
    if (!SyncGuard.applying) {
      for (final e in old) {
        onRemove?.call(e);
      }
    }
  }
}