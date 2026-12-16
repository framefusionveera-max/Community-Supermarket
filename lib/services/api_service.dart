import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/member.dart';
import '../models/order.dart';
import '../models/product.dart';

const _requestTimeout = Duration(seconds: 10);

String _extractError(http.Response response, String fallback) {
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded['error'] != null) {
      return decoded['error'].toString();
    }
  } catch (_) {}
  return '$fallback (status ${response.statusCode})';
}

class PaymentOrderSession {
  final String mode; // 'razorpay' | 'simulated'
  final String keyId;
  final String razorpayOrderId;
  final int amountPaise;
  final String currency;
  final double total;

  const PaymentOrderSession({
    required this.mode,
    required this.keyId,
    required this.razorpayOrderId,
    required this.amountPaise,
    required this.currency,
    required this.total,
  });

  factory PaymentOrderSession.fromJson(Map<String, dynamic> json) {
    return PaymentOrderSession(
      mode: (json['mode'] as String?) ?? 'simulated',
      keyId: (json['keyId'] as String?) ?? '',
      razorpayOrderId: json['razorpayOrderId'] as String,
      amountPaise: (json['amount'] as num).toInt(),
      currency: (json['currency'] as String?) ?? 'INR',
      total: (json['total'] as num).toDouble(),
    );
  }
}

class StoreSummary {
  final int newCount;
  final int confirmedCount;
  final int deliveredCount;
  final int totalOrders;
  final double totalRevenue;
  final double todayRevenue;
  final int memberCount;

  const StoreSummary({
    required this.newCount,
    required this.confirmedCount,
    required this.deliveredCount,
    required this.totalOrders,
    required this.totalRevenue,
    required this.todayRevenue,
    required this.memberCount,
  });

  factory StoreSummary.fromJson(Map<String, dynamic> json) {
    return StoreSummary(
      newCount: (json['newCount'] as num?)?.toInt() ?? 0,
      confirmedCount: (json['confirmedCount'] as num?)?.toInt() ?? 0,
      deliveredCount: (json['deliveredCount'] as num?)?.toInt() ?? 0,
      totalOrders: (json['totalOrders'] as num?)?.toInt() ?? 0,
      totalRevenue: (json['totalRevenue'] as num?)?.toDouble() ?? 0,
      todayRevenue: (json['todayRevenue'] as num?)?.toDouble() ?? 0,
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 200,
    );
  }
}

/// Loads all products from the backend.
Future<List<Product>> fetchProducts() async {
  final response = await http
      .get(Uri.parse('$apiBaseUrl/api/products'))
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load products'));
  }
  final data = jsonDecode(response.body) as List<dynamic>;
  return data
      .map((e) => Product.fromJson(e as Map<String, dynamic>))
      .toList();
}

/// Loads a single product by id.
Future<Product?> fetchProduct(String id) async {
  final response = await http
      .get(Uri.parse('$apiBaseUrl/api/products/$id'))
      .timeout(_requestTimeout);
  if (response.statusCode == 404) return null;
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load product'));
  }
  return Product.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Authenticates the Store Client with username + password and returns a Bearer token.
Future<Map<String, dynamic>> loginStoreClient(
  String username,
  String password,
) async {
  final response = await http
      .post(
        Uri.parse('$apiBaseUrl/api/store/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': username,
          'password': password,
        }),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Invalid store credentials'));
  }
  return jsonDecode(response.body) as Map<String, dynamic>;
}

/// Updates product availability/price from the store client.
Future<Product> updateProduct(
  String productId, {
  bool? inStock,
  double? price,
  String? storeToken,
}) async {
  final body = <String, dynamic>{};
  if (inStock != null) body['inStock'] = inStock;
  if (price != null) body['price'] = price;

  final response = await http
      .patch(
        Uri.parse('$apiBaseUrl/api/products/$productId'),
        headers: {
          'Content-Type': 'application/json',
          if (storeToken != null && storeToken.isNotEmpty)
            'Authorization': 'Bearer $storeToken',
        },
        body: jsonEncode(body),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to update product'));
  }
  return Product.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Searches or lists community members (200 households).
Future<List<Member>> fetchMembers({String? query}) async {
  final uri = Uri.parse('$apiBaseUrl/api/members').replace(
    queryParameters: query != null && query.isNotEmpty ? {'q': query} : null,
  );
  final response = await http.get(uri).timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load members'));
  }
  final data = jsonDecode(response.body) as List<dynamic>;
  return data.map((e) => Member.fromJson(e as Map<String, dynamic>)).toList();
}

/// Logs in / updates a community member by Member ID, Flat No, or Phone.
Future<Member> loginMember(
  String identifier, {
  String? name,
  String? address,
  String? phone,
}) async {
  final response = await http
      .post(
        Uri.parse('$apiBaseUrl/api/members/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'identifier': identifier,
          if (name != null) 'name': name,
          if (address != null) 'address': address,
          if (phone != null) 'phone': phone,
        }),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Member login failed'));
  }
  return Member.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Creates a payment order on the backend before opening Razorpay/payment sheet.
Future<PaymentOrderSession> createPaymentOrder({
  required String customerId,
  required List<Map<String, dynamic>> items,
}) async {
  final response = await http
      .post(
        Uri.parse('$apiBaseUrl/api/payments/create-order'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'customerId': customerId,
          'items': items,
        }),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to initiate payment'));
  }
  return PaymentOrderSession.fromJson(
    jsonDecode(response.body) as Map<String, dynamic>,
  );
}

/// Verifies payment and confirms the order on the backend.
Future<Order> verifyPaymentAndCreateOrder({
  required String razorpayOrderId,
  String? razorpayPaymentId,
  String? razorpaySignature,
  required String customerId,
  required String customerName,
  required String customerPhone,
  required String address,
  String notes = '',
  String paymentMethod = 'razorpay',
}) async {
  final response = await http
      .post(
        Uri.parse('$apiBaseUrl/api/payments/verify'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'razorpayOrderId': razorpayOrderId,
          if (razorpayPaymentId != null) 'razorpayPaymentId': razorpayPaymentId,
          if (razorpaySignature != null) 'razorpaySignature': razorpaySignature,
          'customerId': customerId,
          'customerName': customerName,
          'customerPhone': customerPhone,
          'address': address,
          'notes': notes,
          'paymentMethod': paymentMethod,
        }),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 201) {
    throw Exception(_extractError(response, 'Payment verification failed'));
  }
  final data = jsonDecode(response.body) as Map<String, dynamic>;
  return Order.fromJson(data['order'] as Map<String, dynamic>);
}

/// Loads orders, optionally filtered by customer id or status.
Future<List<Order>> fetchOrders({
  String? customerId,
  String? status,
  String? storeToken,
}) async {
  final params = <String, String>{};
  if (customerId != null) params['customerId'] = customerId;
  if (status != null) params['status'] = status;
  final uri = Uri.parse('$apiBaseUrl/api/orders').replace(
    queryParameters: params.isEmpty ? null : params,
  );
  final response = await http
      .get(
        uri,
        headers: {
          if (storeToken != null && storeToken.isNotEmpty)
            'Authorization': 'Bearer $storeToken',
        },
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load orders'));
  }
  final data = jsonDecode(response.body) as List<dynamic>;
  return data.map((e) => Order.fromJson(e as Map<String, dynamic>)).toList();
}

/// Fetches one order by id.
Future<Order> fetchOrder(String id) async {
  final response = await http
      .get(Uri.parse('$apiBaseUrl/api/orders/$id'))
      .timeout(_requestTimeout);
  if (response.statusCode == 404) {
    throw Exception('Order not found');
  }
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load order'));
  }
  return Order.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Creates a new order directly (backward-compatible helper).
Future<Order> createOrder(Order order) async {
  final response = await http
      .post(
        Uri.parse('$apiBaseUrl/api/orders'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(order.toJson()),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 201) {
    throw Exception(_extractError(response, 'Failed to create order'));
  }
  return Order.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Updates the status of an order (used by the store client).
Future<Order> updateOrderStatus(
  String orderId,
  String status, {
  String? storeToken,
}) async {
  final response = await http
      .put(
        Uri.parse('$apiBaseUrl/api/orders/$orderId/status'),
        headers: {
          'Content-Type': 'application/json',
          if (storeToken != null && storeToken.isNotEmpty)
            'Authorization': 'Bearer $storeToken',
        },
        body: jsonEncode({'status': status}),
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to update order'));
  }
  return Order.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
}

/// Fetches summary metrics for the store client dashboard.
Future<StoreSummary> fetchStoreSummary({String? storeToken}) async {
  final response = await http
      .get(
        Uri.parse('$apiBaseUrl/api/store/summary'),
        headers: {
          if (storeToken != null && storeToken.isNotEmpty)
            'Authorization': 'Bearer $storeToken',
        },
      )
      .timeout(_requestTimeout);
  if (response.statusCode != 200) {
    throw Exception(_extractError(response, 'Failed to load store summary'));
  }
  return StoreSummary.fromJson(
    jsonDecode(response.body) as Map<String, dynamic>,
  );
}
