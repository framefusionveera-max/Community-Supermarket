const express = require('express');
const cors = require('cors');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

function generateDefaultMembers() {
  const blocks = ['A', 'B', 'C', 'D', 'E'];
  const members = [];
  let index = 1;
  for (const block of blocks) {
    for (let floor = 1; floor <= 4; floor++) {
      for (let unit = 1; unit <= 10; unit++) {
        const id = `M${String(index).padStart(3, '0')}`;
        const flatNo = `${block}-${floor}${String(unit).padStart(2, '0')}`;
        const phone = `98${String(10000000 + index * 137).slice(0, 8)}`;
        members.push({
          id,
          name: `Member ${flatNo}`,
          flatNo,
          block,
          address: `Flat ${flatNo}, Block ${block}, Community Residency`,
          phone,
        });
        index++;
      }
    }
  }
  return members;
}

function createApp(options = {}) {
  const app = express();
  app.use(cors());
  app.use(express.json());

  const dataDir = options.dataDir || path.join(__dirname, 'data');
  const publicDir = options.publicDir || path.join(__dirname, 'public');
  const razorpayKeyId =
    options.razorpayKeyId ?? process.env.RAZORPAY_KEY_ID ?? '';
  const razorpayKeySecret =
    options.razorpayKeySecret ?? process.env.RAZORPAY_KEY_SECRET ?? '';
  const storeUsername =
    options.storeUsername ?? process.env.STORE_USERNAME ?? 'storeadmin';
  const storePassword =
    options.storePassword ?? process.env.STORE_PASSWORD ?? 'store@123';
  const storeTokenSecret =
    options.storeTokenSecret ??
    process.env.STORE_TOKEN_SECRET ??
    crypto.createHash('sha256').update(`${storeUsername}:${storePassword}:cs-salt`).digest('hex');

  if (!fs.existsSync(dataDir)) {
    fs.mkdirSync(dataDir, { recursive: true });
  }

  const productsFile = path.join(dataDir, 'products.json');
  const ordersFile = path.join(dataDir, 'orders.json');
  const membersFile = path.join(dataDir, 'members.json');

  if (!fs.existsSync(productsFile)) {
    const defaultProductsPath = path.join(__dirname, 'data', 'products.json');
    fs.copyFileSync(defaultProductsPath, productsFile);
  }
  if (!fs.existsSync(membersFile)) {
    fs.writeFileSync(
      membersFile,
      JSON.stringify(generateDefaultMembers(), null, 2)
    );
  }

  let products = JSON.parse(fs.readFileSync(productsFile, 'utf8'));
  let members = JSON.parse(fs.readFileSync(membersFile, 'utf8'));
  let orders = fs.existsSync(ordersFile)
    ? JSON.parse(fs.readFileSync(ordersFile, 'utf8'))
    : [];

  const pendingPayments = new Map();
  const sseClients = new Set();

  function saveProducts() {
    fs.writeFileSync(productsFile, JSON.stringify(products, null, 2));
  }

  function saveMembers() {
    fs.writeFileSync(membersFile, JSON.stringify(members, null, 2));
  }

  function saveOrders() {
    fs.writeFileSync(ordersFile, JSON.stringify(orders, null, 2));
  }

  function broadcastEvent(eventName, payload) {
    const data = `event: ${eventName}\ndata: ${JSON.stringify(payload)}\n\n`;
    for (const res of sseClients) {
      try {
        res.write(data);
      } catch (_) {
        sseClients.delete(res);
      }
    }
  }

  function safeEqualStrings(a, b) {
    const bufA = Buffer.from(String(a), 'utf8');
    const bufB = Buffer.from(String(b), 'utf8');
    if (bufA.length !== bufB.length) return false;
    return crypto.timingSafeEqual(bufA, bufB);
  }

  function issueStoreToken(username) {
    const expiresAt = Date.now() + 1000 * 60 * 60 * 24 * 7; // 7 days
    const payload = Buffer.from(
      JSON.stringify({ username, role: 'store_client', exp: expiresAt })
    ).toString('base64url');
    const sig = crypto
      .createHmac('sha256', storeTokenSecret)
      .update(payload)
      .digest('base64url');
    return { token: `${payload}.${sig}`, expiresAt };
  }

  function verifyStoreToken(token) {
    if (!token || typeof token !== 'string' || !token.includes('.')) return null;
    const [payload, sig] = token.split('.');
    if (!payload || !sig) return null;
    const expectedSig = crypto
      .createHmac('sha256', storeTokenSecret)
      .update(payload)
      .digest('base64url');
    if (!safeEqualStrings(sig, expectedSig)) return null;
    try {
      const decoded = JSON.parse(
        Buffer.from(payload, 'base64url').toString('utf8')
      );
      if (!decoded || decoded.exp < Date.now() || decoded.role !== 'store_client') {
        return null;
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  function extractBearerToken(req) {
    const auth = req.headers.authorization || '';
    if (auth.toLowerCase().startsWith('bearer ')) {
      return auth.slice(7).trim();
    }
    return null;
  }

  function requireStoreAuth(req, res, next) {
    const decoded = verifyStoreToken(extractBearerToken(req));
    if (!decoded) {
      return res
        .status(401)
        .json({ error: 'Store Client login required. Please sign in.' });
    }
    req.storeUser = decoded;
    next();
  }

  function computeOrderItems(rawItems) {
    if (!Array.isArray(rawItems) || rawItems.length === 0) {
      return { error: 'Cart items are required' };
    }
    const computedItems = [];
    let total = 0;

    for (const entry of rawItems) {
      const productId = entry.productId || entry.id;
      const qty = Number(entry.qty ?? entry.quantity ?? 0);
      if (!productId || !Number.isInteger(qty) || qty <= 0) {
        return { error: 'Each item must have a valid productId and positive integer qty' };
      }
      const product = products.find((p) => p.id === productId);
      if (!product) {
        return { error: `Product not found: ${productId}` };
      }
      if (product.inStock === false) {
        return { error: `${product.name} is currently out of stock` };
      }
      computedItems.push({
        productId: product.id,
        name: product.name,
        emoji: product.emoji || '🛒',
        unit: product.unit || '',
        price: Number(product.price),
        qty,
      });
      total += Number(product.price) * qty;
    }

    return { items: computedItems, total: Number(total.toFixed(2)) };
  }

  function findMember(identifier) {
    if (!identifier) return null;
    const norm = String(identifier).trim().toLowerCase();
    return (
      members.find(
        (m) =>
          m.id.toLowerCase() === norm ||
          m.flatNo.toLowerCase() === norm ||
          m.phone.toLowerCase() === norm
      ) || null
    );
  }

  // ---------- Store Client Auth ----------

  app.post('/api/store/login', (req, res) => {
    const { username, password } = req.body || {};
    const suppliedUser = username ? String(username).trim() : storeUsername;
    const suppliedPass = password !== undefined ? String(password) : '';

    if (
      !safeEqualStrings(suppliedUser.toLowerCase(), storeUsername.toLowerCase()) ||
      !safeEqualStrings(suppliedPass, storePassword)
    ) {
      return res
        .status(401)
        .json({ error: 'Invalid store username or password' });
    }

    const { token, expiresAt } = issueStoreToken(storeUsername);
    res.json({ ok: true, token, username: storeUsername, expiresAt });
  });

  app.get('/api/store/me', requireStoreAuth, (req, res) => {
    res.json({ authenticated: true, username: req.storeUser.username });
  });

  // ---------- Health ----------

  app.get('/api/health', (req, res) => {
    res.json({
      ok: true,
      productsCount: products.length,
      membersCount: members.length,
      ordersCount: orders.length,
      paymentMode:
        razorpayKeyId && razorpayKeySecret ? 'razorpay' : 'simulated',
    });
  });

  // ---------- Products ----------

  app.get('/api/products', (req, res) => {
    let list = products;
    if (req.query.category) {
      const cat = String(req.query.category).toLowerCase();
      list = list.filter((p) => p.category.toLowerCase() === cat);
    }
    if (req.query.q) {
      const q = String(req.query.q).trim().toLowerCase();
      list = list.filter(
        (p) =>
          p.name.toLowerCase().includes(q) ||
          p.category.toLowerCase().includes(q) ||
          (p.description && p.description.toLowerCase().includes(q))
      );
    }
    res.json(list);
  });

  app.get('/api/products/:id', (req, res) => {
    const product = products.find((p) => p.id === req.params.id);
    if (!product) {
      return res.status(404).json({ error: 'Product not found' });
    }
    res.json(product);
  });

  app.post('/api/products', requireStoreAuth, (req, res) => {
    const { name, category, price, unit, description, emoji, inStock } =
      req.body;
    if (!name || !category || price === undefined || Number(price) <= 0) {
      return res
        .status(400)
        .json({ error: 'Valid name, category, and positive price required' });
    }
    const newProduct = {
      id: `p${Date.now()}`,
      name: String(name).trim(),
      category: String(category).trim(),
      price: Number(price),
      unit: unit ? String(unit).trim() : '1 unit',
      inStock: inStock !== false,
      description: description ? String(description).trim() : '',
      emoji: emoji ? String(emoji).trim() : '🛍️',
    };
    products.push(newProduct);
    saveProducts();
    res.status(201).json(newProduct);
  });

  app.patch('/api/products/:id', requireStoreAuth, (req, res) => {
    const product = products.find((p) => p.id === req.params.id);
    if (!product) {
      return res.status(404).json({ error: 'Product not found' });
    }
    const { name, category, price, unit, description, emoji, inStock } =
      req.body;
    if (name !== undefined) product.name = String(name).trim();
    if (category !== undefined) product.category = String(category).trim();
    if (price !== undefined) {
      if (Number(price) <= 0) {
        return res.status(400).json({ error: 'Price must be positive' });
      }
      product.price = Number(price);
    }
    if (unit !== undefined) product.unit = String(unit).trim();
    if (description !== undefined) product.description = String(description).trim();
    if (emoji !== undefined) product.emoji = String(emoji).trim();
    if (inStock !== undefined) product.inStock = Boolean(inStock);
    saveProducts();
    res.json(product);
  });

  // ---------- Community Members (200 members) ----------

  app.get('/api/members', (req, res) => {
    let list = members;
    if (req.query.q) {
      const q = String(req.query.q).trim().toLowerCase();
      list = list.filter(
        (m) =>
          m.id.toLowerCase().includes(q) ||
          m.name.toLowerCase().includes(q) ||
          m.flatNo.toLowerCase().includes(q) ||
          m.phone.toLowerCase().includes(q)
      );
    }
    res.json(list);
  });

  app.get('/api/members/:id', (req, res) => {
    const member = findMember(req.params.id);
    if (!member) {
      return res.status(404).json({ error: 'Member not found' });
    }
    res.json(member);
  });

  app.post('/api/members/login', (req, res) => {
    const { identifier, name, address, phone } = req.body;
    const member = findMember(identifier);
    if (!member) {
      return res.status(404).json({
        error: 'Member not found. Try Member ID (M001-M200), Flat (A-101), or Phone.',
      });
    }
    if (name && String(name).trim()) member.name = String(name).trim();
    if (address && String(address).trim()) member.address = String(address).trim();
    if (phone && String(phone).trim()) member.phone = String(phone).trim();
    saveMembers();
    res.json(member);
  });

  // ---------- Payment Gateway ----------

  app.post('/api/payments/create-order', async (req, res) => {
    const { customerId, items } = req.body;
    const computed = computeOrderItems(items);
    if (computed.error) {
      return res.status(400).json({ error: computed.error });
    }

    const amountPaise = Math.round(computed.total * 100);
    const receipt = `rcpt_${Date.now()}`;
    const hasRazorpayKeys = Boolean(razorpayKeyId && razorpayKeySecret);

    if (hasRazorpayKeys) {
      try {
        const authHeader = Buffer.from(
          `${razorpayKeyId}:${razorpayKeySecret}`
        ).toString('base64');
        const rpRes = await fetch('https://api.razorpay.com/v1/orders', {
          method: 'POST',
          headers: {
            Authorization: `Basic ${authHeader}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            amount: amountPaise,
            currency: 'INR',
            receipt,
            notes: { customerId: customerId || 'M001' },
          }),
        });
        const rpData = await rpRes.json();
        if (!rpRes.ok) {
          return res.status(502).json({
            error: rpData.error?.description || 'Razorpay order creation failed',
          });
        }
        pendingPayments.set(rpData.id, {
          mode: 'razorpay',
          customerId: customerId || 'M001',
          items: computed.items,
          total: computed.total,
          amountPaise,
          createdAt: Date.now(),
        });
        return res.json({
          mode: 'razorpay',
          keyId: razorpayKeyId,
          razorpayOrderId: rpData.id,
          amount: amountPaise,
          currency: 'INR',
          total: computed.total,
          items: computed.items,
        });
      } catch (err) {
        return res.status(502).json({
          error: `Unable to reach Razorpay: ${err.message}`,
        });
      }
    }

    const simOrderId = `SIM_ORD_${Date.now()}_${crypto
      .randomBytes(3)
      .toString('hex')}`;
    pendingPayments.set(simOrderId, {
      mode: 'simulated',
      customerId: customerId || 'M001',
      items: computed.items,
      total: computed.total,
      amountPaise,
      createdAt: Date.now(),
    });

    res.json({
      mode: 'simulated',
      keyId: '',
      razorpayOrderId: simOrderId,
      amount: amountPaise,
      currency: 'INR',
      total: computed.total,
      items: computed.items,
    });
  });

  app.post('/api/payments/verify', (req, res) => {
    const {
      razorpayOrderId,
      razorpayPaymentId,
      razorpaySignature,
      customerId,
      customerName,
      customerPhone,
      address,
      notes,
      paymentMethod,
    } = req.body;

    if (!razorpayOrderId || !address || !String(address).trim()) {
      return res
        .status(400)
        .json({ error: 'razorpayOrderId and delivery address are required' });
    }

    const session = pendingPayments.get(razorpayOrderId);
    if (!session) {
      return res
        .status(400)
        .json({ error: 'Invalid or expired payment session' });
    }

    if (session.mode === 'razorpay') {
      if (!razorpayPaymentId || !razorpaySignature) {
        return res
          .status(400)
          .json({ error: 'Missing Razorpay payment signature fields' });
      }
      const expectedSig = crypto
        .createHmac('sha256', razorpayKeySecret)
        .update(`${razorpayOrderId}|${razorpayPaymentId}`)
        .digest('hex');

      const sigBuf = Buffer.from(String(razorpaySignature), 'utf8');
      const expBuf = Buffer.from(expectedSig, 'utf8');
      if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
        return res
          .status(400)
          .json({ error: 'Payment signature verification failed' });
      }
    }

    pendingPayments.delete(razorpayOrderId);

    const member = findMember(customerId || session.customerId);
    const resolvedPaymentId =
      razorpayPaymentId ||
      `PAY_${Date.now()}_${crypto.randomBytes(2).toString('hex')}`;

    const order = {
      id: `ORD-${Date.now()}`,
      customerId: member ? member.id : customerId || session.customerId,
      customerName:
        (customerName && String(customerName).trim()) ||
        (member ? member.name : 'Community Member'),
      customerPhone:
        (customerPhone && String(customerPhone).trim()) ||
        (member ? member.phone : ''),
      flatNo: member ? member.flatNo : '',
      items: session.items,
      total: session.total,
      address: String(address).trim(),
      notes: notes ? String(notes).trim() : '',
      status: 'new',
      createdAt: new Date().toISOString(),
      paymentMethod:
        paymentMethod || (session.mode === 'razorpay' ? 'razorpay' : 'upi'),
      paymentStatus: 'paid',
      paymentId: resolvedPaymentId,
      razorpayOrderId,
    };

    orders.unshift(order);
    saveOrders();
    broadcastEvent('order_created', order);

    res.status(201).json({ verified: true, order });
  });

  // ---------- Orders ----------

  // Direct order creation (kept backward compatible + enriched).
  app.post('/api/orders', (req, res) => {
    const {
      customerId,
      customerName,
      customerPhone,
      items,
      total,
      address,
      notes,
      paymentMethod,
      paymentId,
      razorpayOrderId,
    } = req.body;

    if (!customerId || !Array.isArray(items) || items.length === 0 || !address) {
      return res.status(400).json({ error: 'Missing required fields' });
    }

    const computed = computeOrderItems(items);
    const verifiedItems = computed.error ? items : computed.items;
    const verifiedTotal = computed.error ? Number(total) : computed.total;

    if (!verifiedTotal || verifiedTotal <= 0) {
      return res.status(400).json({ error: 'Invalid order total' });
    }

    const member = findMember(customerId);
    const order = {
      id: `ORD-${Date.now()}`,
      customerId: member ? member.id : customerId,
      customerName:
        (customerName && String(customerName).trim()) ||
        (member ? member.name : 'Community Member'),
      customerPhone:
        (customerPhone && String(customerPhone).trim()) ||
        (member ? member.phone : ''),
      flatNo: member ? member.flatNo : '',
      items: verifiedItems,
      total: verifiedTotal,
      address: String(address).trim(),
      notes: notes ? String(notes).trim() : '',
      status: 'new',
      createdAt: new Date().toISOString(),
      paymentMethod: paymentMethod || 'razorpay',
      paymentStatus: 'paid',
      paymentId: paymentId || `PAY_${Date.now()}`,
      razorpayOrderId: razorpayOrderId || '',
    };

    orders.unshift(order);
    saveOrders();
    broadcastEvent('order_created', order);
    res.status(201).json(order);
  });

  // Live SSE stream for Store Client & Customers.
  app.get('/api/orders/stream', (req, res) => {
    res.writeHead(200, {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      Connection: 'keep-alive',
    });
    res.write(`event: connected\ndata: ${JSON.stringify({ ok: true })}\n\n`);
    sseClients.add(res);

    const keepAlive = setInterval(() => {
      try {
        res.write(': ping\n\n');
      } catch (_) {
        clearInterval(keepAlive);
        sseClients.delete(res);
      }
    }, 25000);

    req.on('close', () => {
      clearInterval(keepAlive);
      sseClients.delete(res);
    });
  });

  app.get('/api/orders', (req, res) => {
    if (!req.query.customerId) {
      const decoded = verifyStoreToken(extractBearerToken(req));
      if (!decoded) {
        return res
          .status(401)
          .json({ error: 'Store Client login required to view all orders' });
      }
    }
    let list = [...orders].sort(
      (a, b) => new Date(b.createdAt) - new Date(a.createdAt)
    );
    if (req.query.customerId) {
      list = list.filter((o) => o.customerId === req.query.customerId);
    }
    if (req.query.status) {
      list = list.filter((o) => o.status === req.query.status);
    }
    res.json(list);
  });

  app.get('/api/orders/:id', (req, res) => {
    const order = orders.find((o) => o.id === req.params.id);
    if (!order) {
      return res.status(404).json({ error: 'Order not found' });
    }
    res.json(order);
  });

  // Status transitions:
  //   new -> confirmed (store client picks the order) | cancelled
  //   confirmed -> delivered (store client delivers to doorstep)
  const VALID_TRANSITIONS = {
    new: ['confirmed', 'cancelled'],
    confirmed: ['delivered'],
  };

  app.put('/api/orders/:id/status', requireStoreAuth, (req, res) => {
    const order = orders.find((o) => o.id === req.params.id);
    if (!order) {
      return res.status(404).json({ error: 'Order not found' });
    }
    const { status } = req.body;
    if (
      !status ||
      !VALID_TRANSITIONS[order.status] ||
      !VALID_TRANSITIONS[order.status].includes(status)
    ) {
      return res.status(400).json({ error: 'Invalid status transition' });
    }
    order.status = status;
    const now = new Date().toISOString();
    if (status === 'confirmed') order.confirmedAt = now;
    if (status === 'delivered') order.deliveredAt = now;
    if (status === 'cancelled') order.cancelledAt = now;
    saveOrders();
    broadcastEvent('order_updated', order);
    res.json(order);
  });

  app.get('/api/store/summary', requireStoreAuth, (req, res) => {
    const todayPrefix = new Date().toISOString().slice(0, 10);
    let newCount = 0;
    let confirmedCount = 0;
    let deliveredCount = 0;
    let cancelledCount = 0;
    let totalRevenue = 0;
    let todayRevenue = 0;

    for (const o of orders) {
      if (o.status === 'new') newCount++;
      else if (o.status === 'confirmed') confirmedCount++;
      else if (o.status === 'delivered') deliveredCount++;
      else if (o.status === 'cancelled') cancelledCount++;

      if (o.status !== 'cancelled') {
        totalRevenue += Number(o.total || 0);
        if (String(o.createdAt).startsWith(todayPrefix)) {
          todayRevenue += Number(o.total || 0);
        }
      }
    }

    res.json({
      newCount,
      confirmedCount,
      deliveredCount,
      cancelledCount,
      totalOrders: orders.length,
      totalRevenue: Number(totalRevenue.toFixed(2)),
      todayRevenue: Number(todayRevenue.toFixed(2)),
      memberCount: members.length,
    });
  });

  if (fs.existsSync(publicDir)) {
    app.use(express.static(publicDir));
  }

  return app;
}

if (require.main === module) {
  const PORT = process.env.PORT || 3000;
  const app = createApp();
  app.listen(PORT, () => {
    console.log(`Community Supermarket server running on http://localhost:${PORT}`);
  });
}

module.exports = { createApp, generateDefaultMembers };
