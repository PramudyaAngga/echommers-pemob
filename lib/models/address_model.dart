import '../data/sync.dart';

/// Alamat pengiriman pelanggan.
///
/// `id` = document id di `users/{uid}/addresses`. Setiap perubahan field
/// langsung dipatch ke Firestore lewat [onChanged].
class Address {
  String id;

  /// Dipasang AddressRepository. null = mode lokal.
  static Future<void> Function(Address a)? onChanged;

  Address(String label, String name, String phone, String text,
      {this.id = ''})
      : _label = label,
        _name = name,
        _phone = phone,
        _text = text;

  String _label, _name, _phone, _text;

  String get label => _label;
  set label(String v) {
    _label = v;
    _changed();
  }

  String get name => _name;
  set name(String v) {
    _name = v;
    _changed();
  }

  String get phone => _phone;
  set phone(String v) {
    _phone = v;
    _changed();
  }

  String get text => _text;
  set text(String v) {
    _text = v;
    _changed();
  }

  void _changed() {
    if (SyncGuard.applying || id.isEmpty) return;
    onChanged?.call(this);
  }

  Map<String, dynamic> toMap() => {
        'label': _label,
        'name': _name,
        'phone': _phone,
        'text': _text,
      };

  static Address fromMap(String id, Map<String, dynamic> m) => Address(
        (m['label'] ?? 'Rumah') as String,
        (m['name'] ?? '') as String,
        (m['phone'] ?? '') as String,
        (m['text'] ?? '') as String,
        id: id,
      );
}