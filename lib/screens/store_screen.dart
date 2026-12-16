import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/order.dart';
import '../providers/app_provider.dart';

class StoreScreen extends StatelessWidget {
  final bool embedded;

  const StoreScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();

    if (!provider.isStoreLoggedIn) {
      final loginBody = const _StoreLoginView();
      if (embedded) return loginBody;
      return Scaffold(
        appBar: AppBar(title: const Text('Store Client Login')),
        body: loginBody,
      );
    }

    final newOrders =
        provider.orders.where((o) => o.status == 'new').toList();
    final pickedOrders =
        provider.orders.where((o) => o.status == 'confirmed').toList();
    final deliveredOrders =
        provider.orders.where((o) => o.status == 'delivered').toList();

    final body = DefaultTabController(
      length: 4,
      child: Column(
        children: [
          _SummaryStrip(provider: provider),
          Container(
            color: Colors.white,
            child: TabBar(
              labelColor: const Color(0xFF0C831F),
              unselectedLabelColor: Colors.grey.shade700,
              indicatorColor: const Color(0xFF0C831F),
              tabs: [
                Tab(text: 'New (${newOrders.length})'),
                Tab(text: 'Picked (${pickedOrders.length})'),
                Tab(text: 'Done (${deliveredOrders.length})'),
                const Tab(text: 'Stock'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _OrderListTab(
                  orders: newOrders,
                  emptyText: 'No new incoming orders right now',
                  provider: provider,
                ),
                _OrderListTab(
                  orders: pickedOrders,
                  emptyText: 'No picked orders awaiting doorstep delivery',
                  provider: provider,
                ),
                _OrderListTab(
                  orders: deliveredOrders,
                  emptyText: 'No delivered orders yet',
                  provider: provider,
                ),
                _InventoryTab(provider: provider),
              ],
            ),
          ),
        ],
      ),
    );

    if (embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Store Client Portal'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: provider.loadOrders,
          ),
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: 'Logout Store Portal',
            onPressed: provider.logoutStore,
          ),
        ],
      ),
      body: body,
    );
  }
}

class _StoreLoginView extends StatefulWidget {
  const _StoreLoginView();

  @override
  State<_StoreLoginView> createState() => _StoreLoginViewState();
}

class _StoreLoginViewState extends State<_StoreLoginView> {
  final TextEditingController _userController =
      TextEditingController(text: 'storeadmin');
  final TextEditingController _passController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AppProvider>().loginStore(
            _userController.text.trim(),
            _passController.text,
          );
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.storefront,
                  size: 48,
                  color: Color(0xFF0C831F),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Store Client Login',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Enter store owner username and password to receive & deliver orders.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _userController,
                  decoration: const InputDecoration(
                    labelText: 'Store Username',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Store Password',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _loading ? null : _submit,
                  icon: const Icon(Icons.lock_open),
                  label: Text(_loading ? 'Signing in...' : 'Unlock Store Portal'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  final AppProvider provider;

  const _SummaryStrip({required this.provider});

  @override
  Widget build(BuildContext context) {
    final summary = provider.summary;
    final newCount = summary?.newCount ?? provider.newOrdersCount;
    final pickedCount =
        summary?.confirmedCount ?? provider.confirmedOrdersCount;
    final todayRev = summary?.todayRevenue ?? 0;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          _metricCard('New Orders', '$newCount', Colors.orange.shade800),
          const SizedBox(width: 8),
          _metricCard('To Deliver', '$pickedCount', Colors.blue.shade700),
          const SizedBox(width: 8),
          _metricCard(
            'Today Sales',
            '₹${todayRev.toStringAsFixed(0)}',
            const Color(0xFF0C831F),
          ),
          const SizedBox(width: 6),
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: 'Lock Store Portal',
            onPressed: provider.logoutStore,
          ),
        ],
      ),
    );
  }

  Widget _metricCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withAlpha(20),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderListTab extends StatelessWidget {
  final List<Order> orders;
  final String emptyText;
  final AppProvider provider;

  const _OrderListTab({
    required this.orders,
    required this.emptyText,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: provider.loadOrders,
      child: orders.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 110),
                Center(
                  child: Text(
                    emptyText,
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
                return _StoreOrderCard(order: order, provider: provider);
              },
            ),
    );
  }
}

class _StoreOrderCard extends StatelessWidget {
  final Order order;
  final AppProvider provider;

  const _StoreOrderCard({required this.order, required this.provider});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${order.flatNo.isNotEmpty ? '${order.flatNo} • ' : ''}${order.customerName.isNotEmpty ? order.customerName : order.customerId}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                    ),
                  ),
                ),
                Chip(
                  label: Text(
                    '₹${order.total.toStringAsFixed(0)} PAID',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                      color: Color(0xFF0C831F),
                    ),
                  ),
                  backgroundColor: const Color(0xFFE8F5E9),
                ),
              ],
            ),
            Text(
              'Order ${order.id} • Member ${order.customerId}${order.customerPhone.isNotEmpty ? ' • ${order.customerPhone}' : ''}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 6),
            Text(
              'Doorstep: ${order.address}',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            if (order.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Note: ${order.notes}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.orange.shade900,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            const Divider(height: 16),
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '• ${item.emoji} ${item.name} x${item.qty} — ₹${(item.price * item.qty).toStringAsFixed(0)}',
                ),
              ),
            const SizedBox(height: 12),
            if (order.status == 'new')
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => provider.confirmOrder(order.id),
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: const Text('Confirm & Pick Order'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red.shade700,
                    ),
                    onPressed: () => provider.cancelOrder(order.id),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            if (order.status == 'confirmed')
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => provider.deliverOrder(order.id),
                  icon: const Icon(Icons.door_front_door_outlined),
                  label: const Text('Mark Delivered to Doorstep'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InventoryTab extends StatelessWidget {
  final AppProvider provider;

  const _InventoryTab({required this.provider});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: provider.products.length,
      itemBuilder: (context, index) {
        final p = provider.products[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 6),
          child: SwitchListTile(
            secondary: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 42,
                height: 42,
                child: p.fullImageUrl.isNotEmpty
                    ? Image.network(
                        p.fullImageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Center(
                          child: Text(
                            p.emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          p.emoji,
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
              ),
            ),
            title: Text(
              p.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${p.category} • ${p.unit} • ₹${p.price.toStringAsFixed(0)}'),
            value: p.inStock,
            activeColor: const Color(0xFF0C831F),
            onChanged: (val) => provider.toggleProductStock(p.id, val),
          ),
        );
      },
    );
  }
}
