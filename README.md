# Community Supermarket App

A full-stack ordering and doorstep-delivery app for a **200-member residential community supermarket** — built with **Flutter** (Android/iOS) + **Node.js / Express** + **Razorpay** (with built-in simulated UPI/Card/NetBanking payment mode for testing) + a **live browser portal** for instant testing.

## Features

### Customer (200 Community Members)
- **Member Selection (`M001`–`M200` / Flats `A-101`–`E-410`)**: Switch or update resident name, phone, and doorstep address.
- **Fast Grocery Grid**: Search, category filter chips, stock badges, and instant `+ ADD` / `- qty +` steppers on every card.
- **Cart & Payment Gateway**:
  - Server-computed totals and stock validation (`POST /api/payments/create-order`).
  - **Razorpay** checkout (`razorpay_flutter`) with HMAC-SHA256 server signature verification (`POST /api/payments/verify`) when `RAZORPAY_KEY_ID` & `RAZORPAY_KEY_SECRET` are provided.
  - Built-in **Simulated Payment Sheet** (UPI / Card / NetBanking) when Razorpay keys are not configured.
- **Order Confirmation & Live Tracking**: 3-step live status (`Order Received by Store` -> `Picked & Out for Delivery` -> `Delivered to Doorstep`).

### Store Client Portal (Password Protected)
- Switch between **Customer** and **Store Client** directly from the top bar.
- Protected by Store Client login (`POST /api/store/login` with Bearer token):
  - Default credentials: username `storeadmin`, password `store@123` (override in production with `STORE_USERNAME` and `STORE_PASSWORD` environment variables).
- Receive new paid orders automatically (live polling in Flutter + Server-Sent Events in the web portal).
- Segmented tabs: **New**, **Picked**, **Done**, and **Stock**.
- One-tap **Confirm & Pick Order** (`new -> confirmed`) and **Mark Delivered to Doorstep** (`confirmed -> delivered`).
- Toggle **In Stock / Out of Stock** for any item in the store catalog.

## Quick Start

### 1. Start the Backend (Node.js 18+)

```bash
cd server
npm install
npm start
```

The server listens on `http://localhost:3000`:
- REST API & SSE stream: `http://localhost:3000/api/...`
- Instant Web App (Customer + Store Client Portal): `http://localhost:3000`
- Data stored in `server/data/products.json`, `server/data/members.json` (auto-seeded for 200 members), and `server/data/orders.json`.

To run backend automated tests:

```bash
cd server
npm test
```

### 2. Run the Flutter Mobile App

Make sure the Flutter SDK is installed on your machine, then inside `community-supermarket/`:

```bash
flutter create .
flutter pub get
flutter run
```

- **Android Emulator**: defaults to `http://10.0.2.2:3000`.
- **Physical Device on Wi-Fi**:
  ```bash
  flutter run --dart-define=API_BASE_URL=http://<your-pc-lan-ip>:3000
  ```
- **Live Razorpay Keys** (both backend and app):
  ```bash
  # Backend
  RAZORPAY_KEY_ID=rzp_test_xxx RAZORPAY_KEY_SECRET=xxx npm start

  # Flutter app
  flutter run --dart-define=RAZORPAY_KEY_ID=rzp_test_xxx
  ```
