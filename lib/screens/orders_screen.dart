import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/order.dart';
import '../providers/app_provider.dart';

String statusLabel(String status) {
  switch (status) {
    case 'new':
      return 'Order Received by Store';
    case 'confirmed':
      return 'Picked & Out for Delivery';
    case 'delivered':
      return 'Delivered to Doorstep';
    case 'cancelled':
      return 'Cancelled';
    default:
      return status;
  }
}

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final orders = provider.myOrders;

    return Scaffold(
      appBar: AppBar(
        title: Text('My Orders (${provider.currentMember.flatNo})'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: provider.loadOrders,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: provider.loadOrders,
        child: orders.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 140),
                  Center(
                    child: Column(
                      children: [
                        Icon(Icons.receipt_long, size: 60, color: Colors.grey),
                        SizedBox(height: 12),
                        Text('No orders yet for this member'),
                      ],
                    ),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.all(10),
                itemCount: orders.length,
                itemBuilder: (context, index) {
                  final order = orders[index];
                  return _OrderTrackingCard(order: order);
                },
              ),
      ),
    );
  }
}

class _OrderTrackingCard extends StatelessWidget {
  final Order order;

  const _OrderTrackingCard({required this.order});

  int _stepIndex() {
    switch (order.status) {
      case 'new':
        return 0;
      case 'confirmed':
        return 1;
      case 'delivered':
        return 2;
      default:
        return -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _stepIndex();
    final isCancelled = order.status == 'cancelled';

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
                    order.id,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'PAID • ₹${order.total.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Color(0xFF0C831F),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              statusLabel(order.status),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isCancelled
                    ? Colors.red.shade700
                    : const Color(0xFF0C831F),
              ),
            ),
            if (!isCancelled) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  _stepPill('1. Received', step >= 0),
                  const Expanded(child: Divider()),
                  _stepPill('2. Picked', step >= 1),
                  const Expanded(child: Divider()),
                  _stepPill('3. Delivered', step >= 2),
                ],
              ),
            ],
            const SizedBox(height: 10),
            for (final item in order.items)
              Text(
                '${item.emoji} ${item.name} x${item.qty} — ₹${(item.price * item.qty).toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 13.5),
              ),
            const SizedBox(height: 6),
            Text(
              'Address: ${order.address}',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
            ),
            if (order.paymentId.isNotEmpty)
              Text(
                'Payment Ref: ${order.paymentId}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stepPill(String label, bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF0C831F) : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : Colors.grey.shade600,
        ),
      ),
    );
  }
}
