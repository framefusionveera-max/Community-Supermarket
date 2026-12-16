/// An item inside an order.
class OrderItem {
  final String productId;
  final String name;
  final String emoji;
  final String unit;
  final double price;
  final int qty;

  const OrderItem({
    required this.productId,
    required this.name,
    required this.emoji,
    this.unit = '',
    required this.price,
    required this.qty,
  });

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    return OrderItem(
      productId: json['productId'] as String,
      name: json['name'] as String,
      emoji: (json['emoji'] as String?) ?? '🛒',
      unit: (json['unit'] as String?) ?? '',
      price: (json['price'] as num).toDouble(),
      qty: (json['qty'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'emoji': emoji,
        'unit': unit,
        'price': price,
        'qty': qty,
      };
}

/// An order placed by a community member after a successful payment.
class Order {
  final String id;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String flatNo;
  final List<OrderItem> items;
  final double total;
  final String address;
  final String notes;
  final String status; // 'new' | 'confirmed' | 'delivered' | 'cancelled'
  final DateTime createdAt;
  final String paymentMethod;
  final String paymentStatus;
  final String paymentId;
  final String razorpayOrderId;
  final DateTime? confirmedAt;
  final DateTime? deliveredAt;

  const Order({
    required this.id,
    required this.customerId,
    this.customerName = '',
    this.customerPhone = '',
    this.flatNo = '',
    required this.items,
    required this.total,
    required this.address,
    this.notes = '',
    required this.status,
    required this.createdAt,
    required this.paymentMethod,
    this.paymentStatus = 'paid',
    this.paymentId = '',
    this.razorpayOrderId = '',
    this.confirmedAt,
    this.deliveredAt,
  });

  factory Order.fromJson(Map<String, dynamic> json) {
    return Order(
      id: json['id'] as String,
      customerId: json['customerId'] as String,
      customerName: (json['customerName'] as String?) ?? '',
      customerPhone: (json['customerPhone'] as String?) ?? '',
      flatNo: (json['flatNo'] as String?) ?? '',
      items: (json['items'] as List)
          .map((e) => OrderItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      total: (json['total'] as num).toDouble(),
      address: (json['address'] as String?) ?? '',
      notes: (json['notes'] as String?) ?? '',
      status: json['status'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      paymentMethod: (json['paymentMethod'] as String?) ?? 'razorpay',
      paymentStatus: (json['paymentStatus'] as String?) ?? 'paid',
      paymentId: (json['paymentId'] as String?) ?? '',
      razorpayOrderId: (json['razorpayOrderId'] as String?) ?? '',
      confirmedAt: json['confirmedAt'] != null
          ? DateTime.tryParse(json['confirmedAt'] as String)
          : null,
      deliveredAt: json['deliveredAt'] != null
          ? DateTime.tryParse(json['deliveredAt'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'flatNo': flatNo,
        'items': items.map((i) => i.toJson()).toList(),
        'total': total,
        'address': address,
        'notes': notes,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        'paymentMethod': paymentMethod,
        'paymentStatus': paymentStatus,
        'paymentId': paymentId,
        'razorpayOrderId': razorpayOrderId,
      };
}
