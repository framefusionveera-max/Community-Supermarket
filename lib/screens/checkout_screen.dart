import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../config.dart';
import '../providers/app_provider.dart';
import '../services/api_service.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  final TextEditingController _notesController = TextEditingController();

  late final Razorpay _razorpay;
  PaymentOrderSession? _activeSession;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    final member = context.read<AppProvider>().currentMember;
    _nameController = TextEditingController(text: member.name);
    _phoneController = TextEditingController(text: member.phone);
    _addressController = TextEditingController(text: member.address);

    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleRazorpaySuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleRazorpayError);
  }

  @override
  void dispose() {
    _razorpay.clear();
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _handleRazorpaySuccess(PaymentSuccessResponse response) async {
    final session = _activeSession;
    if (session == null) return;
    await _completeOrderVerification(
      razorpayOrderId: response.orderId ?? session.razorpayOrderId,
      razorpayPaymentId: response.paymentId,
      razorpaySignature: response.signature,
      paymentMethod: 'razorpay',
    );
  }

  void _handleRazorpayError(PaymentFailureResponse response) {
    if (!mounted) return;
    setState(() => _isProcessing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Payment failed: ${response.message ?? 'Please try again.'}',
        ),
      ),
    );
  }

  Future<void> _completeOrderVerification({
    required String razorpayOrderId,
    String? razorpayPaymentId,
    String? razorpaySignature,
    required String paymentMethod,
  }) async {
    final provider = context.read<AppProvider>();
    try {
      final createdOrder = await verifyPaymentAndCreateOrder(
        razorpayOrderId: razorpayOrderId,
        razorpayPaymentId: razorpayPaymentId,
        razorpaySignature: razorpaySignature,
        customerId: provider.currentMemberId,
        customerName: _nameController.text.trim(),
        customerPhone: _phoneController.text.trim(),
        address: _addressController.text.trim(),
        notes: _notesController.text.trim(),
        paymentMethod: paymentMethod,
      );
      provider.clearCart();
      await provider.loadOrders();
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/order-success',
        (route) => route.isFirst,
        arguments: createdOrder,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _pay() async {
    final provider = context.read<AppProvider>();
    final address = _addressController.text.trim();
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();

    if (name.isEmpty || phone.isEmpty || address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter name, phone, and doorstep address'),
        ),
      );
      return;
    }
    if (provider.cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your cart is empty')),
      );
      return;
    }

    setState(() => _isProcessing = true);
    try {
      final itemsPayload = provider.cart.entries
          .map((e) => {'productId': e.key, 'qty': e.value})
          .toList();

      final session = await createPaymentOrder(
        customerId: provider.currentMemberId,
        items: itemsPayload,
      );
      _activeSession = session;

      final effectiveKeyId =
          razorpayKeyId.isNotEmpty ? razorpayKeyId : session.keyId;
      final shouldUseRazorpay =
          !useMockPayment &&
          session.mode == 'razorpay' &&
          effectiveKeyId.isNotEmpty;

      if (shouldUseRazorpay) {
        _razorpay.open({
          'key': effectiveKeyId,
          'amount': session.amountPaise,
          'order_id': session.razorpayOrderId,
          'currency': session.currency,
          'name': 'Community Supermarket',
          'description': 'Doorstep Grocery Order',
          'prefill': {
            'name': name,
            'contact': phone,
          },
        });
        return;
      }

      if (!mounted) return;
      final selectedMethod = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => _SimulatedGatewaySheet(total: session.total),
      );

      if (selectedMethod == null) {
        if (mounted) setState(() => _isProcessing = false);
        return;
      }

      await _completeOrderVerification(
        razorpayOrderId: session.razorpayOrderId,
        paymentMethod: selectedMethod,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final entries = provider.cart.entries.toList();
    final mockMode = useMockPayment || razorpayKeyId.isEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout & Payment')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.home_outlined,
                        color: Color(0xFF0C831F),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Doorstep Delivery Details',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Member Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone Number',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Flat / Doorstep Address',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _notesController,
                    decoration: const InputDecoration(
                      labelText: 'Delivery Note (optional, e.g. Leave at door)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Order Summary',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${provider.getProduct(entry.key)?.emoji ?? ''} ${provider.getProduct(entry.key)?.name ?? entry.key} x${entry.value}',
                            ),
                          ),
                          Text(
                            '₹${((provider.getProduct(entry.key)?.price ?? 0) * entry.value).toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Payable',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '₹${provider.cartTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0C831F),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pay,
              icon: _isProcessing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.lock_outline),
              label: Text(
                _isProcessing
                    ? 'Processing Payment...'
                    : (mockMode
                        ? 'Pay ₹${provider.cartTotal.toStringAsFixed(0)} & Confirm Order'
                        : 'Pay ₹${provider.cartTotal.toStringAsFixed(0)} with Razorpay'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SimulatedGatewaySheet extends StatefulWidget {
  final double total;

  const _SimulatedGatewaySheet({required this.total});

  @override
  State<_SimulatedGatewaySheet> createState() => _SimulatedGatewaySheetState();
}

class _SimulatedGatewaySheetState extends State<_SimulatedGatewaySheet> {
  String _method = 'upi';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user, color: Color(0xFF0C831F)),
              const SizedBox(width: 8),
              const Text(
                'Community Store Payment Gateway',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Amount to Pay: ₹${widget.total.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0C831F),
            ),
          ),
          const SizedBox(height: 12),
          RadioListTile<String>(
            value: 'upi',
            groupValue: _method,
            onChanged: (v) => setState(() => _method = v!),
            title: const Text('UPI (GPay / PhonePe / Paytm)'),
            subtitle: const Text('Instant confirmation'),
          ),
          RadioListTile<String>(
            value: 'card',
            groupValue: _method,
            onChanged: (v) => setState(() => _method = v!),
            title: const Text('Credit / Debit Card'),
            subtitle: const Text('Visa, Mastercard, RuPay'),
          ),
          RadioListTile<String>(
            value: 'netbanking',
            groupValue: _method,
            onChanged: (v) => setState(() => _method = v!),
            title: const Text('NetBanking'),
            subtitle: const Text('All major Indian banks'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context, _method),
              child: Text('Pay ₹${widget.total.toStringAsFixed(0)} Securely'),
            ),
          ),
        ],
      ),
    );
  }
}
