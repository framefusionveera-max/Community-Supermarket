/// Configuration for the Community Supermarket app.
///
/// The backend URL can be overridden at build time with:
///   --dart-define=API_BASE_URL=http://<your-machine-ip>:3000
/// For the Android emulator, use http://10.0.2.2:3000 (10.0.2.2 is the
/// emulator's alias for the host loopback interface).

const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:3000',
);

/// Set to true to use a simulated payment instead of Razorpay.
const bool useMockPayment = bool.fromEnvironment(
  'USE_MOCK_PAYMENT',
  defaultValue: false,
);

/// Razorpay key id (public). Get it from https://dashboard.razorpay.com
const String razorpayKeyId = String.fromEnvironment(
  'RAZORPAY_KEY_ID',
  defaultValue: '',
);

/// Razorpay key secret (private). Not required for the amount-based
/// checkout flow used here.
const String razorpayKeySecret = String.fromEnvironment(
  'RAZORPAY_KEY_SECRET',
  defaultValue: '',
);
