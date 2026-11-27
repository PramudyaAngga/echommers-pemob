import 'product_model.dart';

class Order {
  final String id, method;
  final List<Product> items;
  final int total;
  String status = 'Menunggu Pembayaran';
  int rating = 0;
  String? proof, complaint, payProof, resi, courier;
  Order(this.id, this.items, this.total, this.method);
}
