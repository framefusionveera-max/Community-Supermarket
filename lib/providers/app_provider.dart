import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/member.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/api_service.dart';

/// Global state for the app: products, cart, orders, member profile, and role.
class AppProvider extends ChangeNotifier {
  List<Product> products = [];

  /// Cart: product id -> quantity.
  final Map<String, int> cart = {};
  List<Order> orders = [];
  List<Member> members = [];
  StoreSummary? summary;

  bool isLoading = false;
  String? errorMessage;

  /// Current role: 'customer' or 'client'.
  String role = 'customer';

  /// Store Client authentication token and username.
  String? storeToken;
  String? storeUsername;

  bool get isStoreLoggedIn => storeToken != null && storeToken!.isNotEmpty;

  /// Current community member (defaults to M001 among the 200 members).
  Member currentMember = const Member(
    id: 'M001',
    name: 'Member A-101',
    flatNo: 'A-101',
    block: 'A',
    address: 'Flat A-101, Block A, Community Residency',
    phone: '9810000137',
  );

  String get currentMemberId => currentMember.id;

  Timer? _pollTimer;
  bool _initialized = false;

  /// Loads initial data from the backend and starts live polling for orders.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await refreshAll();
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      refreshOrdersSilently();
    });
  }

  Future<void> refreshAll() async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        fetchProducts(),
        fetchOrders(
          customerId: isStoreLoggedIn ? null : currentMember.id,
          storeToken: storeToken,
        ),
        fetchMembers(),
      ]);
      products = results[0] as List<Product>;
      orders = results[1] as List<Order>;
      members = results[2] as List<Member>;

      if (isStoreLoggedIn) {
        try {
          summary = await fetchStoreSummary(storeToken: storeToken);
        } catch (_) {}
      }

      final matched = members.where((m) => m.id == currentMember.id);
      if (matched.isNotEmpty) {
        currentMember = matched.first;
      }
    } catch (e) {
      errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadProducts() async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      products = await fetchProducts();
    } catch (e) {
      errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadOrders() async {
    orders = await fetchOrders(
      customerId: isStoreLoggedIn ? null : currentMember.id,
      storeToken: storeToken,
    );
    if (isStoreLoggedIn) {
      try {
        summary = await fetchStoreSummary(storeToken: storeToken);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> refreshOrdersSilently() async {
    try {
      final latestOrders = await fetchOrders(
        customerId: isStoreLoggedIn ? null : currentMember.id,
        storeToken: storeToken,
      );
      orders = latestOrders;
      if (isStoreLoggedIn) {
        summary = await fetchStoreSummary(storeToken: storeToken);
      }
      notifyListeners();
    } catch (_) {
      // Ignore transient background poll errors.
    }
  }

  Future<void> loginStore(String username, String password) async {
    final res = await loginStoreClient(username, password);
    storeToken = res['token'] as String?;
    storeUsername = res['username'] as String?;
    await loadOrders();
    notifyListeners();
  }

  void logoutStore() {
    storeToken = null;
    storeUsername = null;
    summary = null;
    if (role == 'client') {
      role = 'customer';
    }
    notifyListeners();
    refreshOrdersSilently();
  }

  Product? getProduct(String id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  int qtyInCart(String productId) => cart[productId] ?? 0;

  void addToCart(String productId, int qty) {
    final product = getProduct(productId);
    if (product != null && !product.inStock) return;
    cart[productId] = (cart[productId] ?? 0) + qty;
    notifyListeners();
  }

  void updateCartQty(String productId, int qty) {
    if (qty <= 0) {
      cart.remove(productId);
    } else {
      cart[productId] = qty;
    }
    notifyListeners();
  }

  void removeFromCart(String productId) {
    cart.remove(productId);
    notifyListeners();
  }

  void clearCart() {
    cart.clear();
    notifyListeners();
  }

  int get cartCount => cart.values.fold(0, (a, b) => a + b);

  double get cartTotal {
    double total = 0;
    cart.forEach((id, qty) {
      final product = getProduct(id);
      if (product != null) {
        total += product.price * qty;
      }
    });
    return total;
  }

  int get newOrdersCount => orders.where((o) => o.status == 'new').length;

  int get confirmedOrdersCount =>
      orders.where((o) => o.status == 'confirmed').length;

  List<Order> get myOrders =>
      orders.where((o) => o.customerId == currentMember.id).toList();

  void setRole(String newRole) {
    role = newRole;
    notifyListeners();
    refreshOrdersSilently();
  }

  void selectMember(Member member) {
    currentMember = member;
    notifyListeners();
  }

  Future<Member> switchMember(
    String identifier, {
    String? name,
    String? address,
    String? phone,
  }) async {
    final updated = await loginMember(
      identifier,
      name: name,
      address: address,
      phone: phone,
    );
    currentMember = updated;
    final idx = members.indexWhere((m) => m.id == updated.id);
    if (idx >= 0) {
      members[idx] = updated;
    }
    notifyListeners();
    return updated;
  }

  /// Called by the store client to confirm ("pick") a new order.
  Future<void> confirmOrder(String orderId) async {
    await updateOrderStatus(orderId, 'confirmed', storeToken: storeToken);
    await loadOrders();
  }

  /// Called by the store client to mark a picked order as delivered to doorstep.
  Future<void> deliverOrder(String orderId) async {
    await updateOrderStatus(orderId, 'delivered', storeToken: storeToken);
    await loadOrders();
  }

  /// Called by the store client to cancel a new order if needed.
  Future<void> cancelOrder(String orderId) async {
    await updateOrderStatus(orderId, 'cancelled', storeToken: storeToken);
    await loadOrders();
  }

  /// Called by the store client to toggle item stock availability.
  Future<void> toggleProductStock(String productId, bool inStock) async {
    final updated = await updateProduct(
      productId,
      inStock: inStock,
      storeToken: storeToken,
    );
    final idx = products.indexWhere((p) => p.id == productId);
    if (idx >= 0) {
      products[idx] = updated;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }
}
