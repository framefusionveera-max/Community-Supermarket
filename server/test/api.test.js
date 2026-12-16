const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const { createApp } = require('../index');

function startTestServer(extraOptions = {}) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'cs-test-'));
  const app = createApp({ dataDir: tmpDir, ...extraOptions });
  const server = http.createServer(app);

  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      resolve({
        baseUrl: `http://127.0.0.1:${port}`,
        close: () =>
          new Promise((res) => {
            server.close(() => {
              fs.rmSync(tmpDir, { recursive: true, force: true });
              res();
            });
          }),
      });
    });
  });
}

test('health, 200 members, and products endpoints work', async () => {
  const srv = await startTestServer();
  try {
    const health = await fetch(`${srv.baseUrl}/api/health`).then((r) => r.json());
    assert.equal(health.ok, true);
    assert.equal(health.membersCount, 200);
    assert.ok(health.productsCount >= 16);

    const members = await fetch(`${srv.baseUrl}/api/members`).then((r) => r.json());
    assert.equal(members.length, 200);
    assert.equal(members[0].id, 'M001');
    assert.equal(members[199].id, 'M200');

    const products = await fetch(`${srv.baseUrl}/api/products`).then((r) => r.json());
    assert.ok(products.some((p) => p.id === 'p1' && p.price > 0 && p.imageUrl));

    const p1 = products.find((p) => p.id === 'p1');
    const imgRes = await fetch(`${srv.baseUrl}${p1.imageUrl}`);
    assert.equal(imgRes.status, 200);
    assert.ok((imgRes.headers.get('content-type') || '').startsWith('image/'));

    const htmlRes = await fetch(`${srv.baseUrl}/`);
    assert.equal(htmlRes.status, 200);
    const html = await htmlRes.text();
    assert.ok(html.includes('Delivery in <span>10 minutes</span>'));
  } finally {
    await srv.close();
  }
});

test('simulated payment flow creates paid order and enforces status transitions', async () => {
  const srv = await startTestServer();
  try {
    const products = await fetch(`${srv.baseUrl}/api/products`).then((r) => r.json());
    const p1 = products.find((p) => p.id === 'p1');
    const p2 = products.find((p) => p.id === 'p2');
    const expectedTotal = Number((p1.price * 2 + p2.price).toFixed(2));

    // 1. Customer creates payment order (server computes total dynamically)
    const payRes = await fetch(`${srv.baseUrl}/api/payments/create-order`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        customerId: 'M012',
        items: [
          { productId: 'p1', qty: 2 },
          { productId: 'p2', qty: 1 },
        ],
      }),
    });
    assert.equal(payRes.status, 200);
    const session = await payRes.json();
    assert.equal(session.mode, 'simulated');
    assert.equal(session.total, expectedTotal);
    assert.equal(session.amount, Math.round(expectedTotal * 100));

    // 2. Customer completes payment verification -> order confirmed as 'new'
    const verifyRes = await fetch(`${srv.baseUrl}/api/payments/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        razorpayOrderId: session.razorpayOrderId,
        customerId: 'M012',
        address: 'Flat A-202, Block A',
        paymentMethod: 'upi',
      }),
    });
    assert.equal(verifyRes.status, 201);
    const verified = await verifyRes.json();
    assert.equal(verified.verified, true);
    assert.equal(verified.order.status, 'new');
    assert.equal(verified.order.paymentStatus, 'paid');
    assert.equal(verified.order.total, expectedTotal);
    assert.equal(verified.order.flatNo, 'A-202');

    const orderId = verified.order.id;

    // 3. Unauthenticated store endpoints must reject with 401
    const unauthPick = await fetch(`${srv.baseUrl}/api/orders/${orderId}/status`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status: 'confirmed' }),
    });
    assert.equal(unauthPick.status, 401);

    const unauthAllOrders = await fetch(`${srv.baseUrl}/api/orders`);
    assert.equal(unauthAllOrders.status, 401);

    // 4. Customer can view their own orders without store login
    const customerOrders = await fetch(`${srv.baseUrl}/api/orders?customerId=M012`).then((r) => r.json());
    assert.equal(customerOrders.length, 1);

    // 5. Wrong store password is rejected, valid store credentials return token
    const badLogin = await fetch(`${srv.baseUrl}/api/store/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'storeadmin', password: 'wrong' }),
    });
    assert.equal(badLogin.status, 401);

    const loginRes = await fetch(`${srv.baseUrl}/api/store/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'storeadmin', password: 'store@123' }),
    });
    assert.equal(loginRes.status, 200);
    const { token } = await loginRes.json();
    assert.ok(token);
    const storeHeaders = {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
    };

    // 6. Invalid direct transition new -> delivered should fail
    const badTransition = await fetch(`${srv.baseUrl}/api/orders/${orderId}/status`, {
      method: 'PUT',
      headers: storeHeaders,
      body: JSON.stringify({ status: 'delivered' }),
    });
    assert.equal(badTransition.status, 400);

    // 7. Store client confirms ("picks") order: new -> confirmed
    const pickRes = await fetch(`${srv.baseUrl}/api/orders/${orderId}/status`, {
      method: 'PUT',
      headers: storeHeaders,
      body: JSON.stringify({ status: 'confirmed' }),
    });
    assert.equal(pickRes.status, 200);
    const picked = await pickRes.json();
    assert.equal(picked.status, 'confirmed');
    assert.ok(picked.confirmedAt);

    // 8. Store client delivers order to doorstep: confirmed -> delivered
    const deliverRes = await fetch(`${srv.baseUrl}/api/orders/${orderId}/status`, {
      method: 'PUT',
      headers: storeHeaders,
      body: JSON.stringify({ status: 'delivered' }),
    });
    assert.equal(deliverRes.status, 200);
    const delivered = await deliverRes.json();
    assert.equal(delivered.status, 'delivered');
    assert.ok(delivered.deliveredAt);

    // 9. Store summary reflects delivered order and revenue
    const summary = await fetch(`${srv.baseUrl}/api/store/summary`, {
      headers: storeHeaders,
    }).then((r) => r.json());
    assert.equal(summary.deliveredCount, 1);
    assert.equal(summary.todayRevenue, expectedTotal);
  } finally {
    await srv.close();
  }
});

test('out-of-stock product blocks checkout and member login updates profile', async () => {
  const srv = await startTestServer();
  try {
    const storeLoginRes = await fetch(`${srv.baseUrl}/api/store/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'storeadmin', password: 'store@123' }),
    });
    const { token } = await storeLoginRes.json();

    const unauthPatch = await fetch(`${srv.baseUrl}/api/products/p1`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ inStock: false }),
    });
    assert.equal(unauthPatch.status, 401);

    const patchRes = await fetch(`${srv.baseUrl}/api/products/p1`, {
      method: 'PATCH',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ inStock: false }),
    });
    assert.equal(patchRes.status, 200);
    const updatedProduct = await patchRes.json();
    assert.equal(updatedProduct.inStock, false);

    const payRes = await fetch(`${srv.baseUrl}/api/payments/create-order`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        customerId: 'M001',
        items: [{ productId: 'p1', qty: 1 }],
      }),
    });
    assert.equal(payRes.status, 400);

    const loginRes = await fetch(`${srv.baseUrl}/api/members/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        identifier: 'B-105',
        name: 'Ravi Kumar',
      }),
    });
    assert.equal(loginRes.status, 200);
    const member = await loginRes.json();
    assert.equal(member.flatNo, 'B-105');
    assert.equal(member.name, 'Ravi Kumar');
  } finally {
    await srv.close();
  }
});
