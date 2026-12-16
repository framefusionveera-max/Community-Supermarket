const state = {
  products: [],
  members: [],
  orders: [],
  myOrders: [],
  summary: null,
  cart: {},
  storeToken: localStorage.getItem('cs_store_token') || '',
  storeUser: localStorage.getItem('cs_store_user') || '',
  currentMember: {
    id: 'M001',
    name: 'Member A-101',
    flatNo: 'A-101',
    address: 'Flat A-101, Block A, Community Residency',
    phone: '9810000137',
  },
  view: 'customer', // 'customer' | 'orders' | 'store'
  storeTab: 'new',
  selectedCategory: 'All',
  searchQuery: '',
};

const CAT_ICONS = {
  All: '🛒',
  'Atta, Rice & Dal': '🌾',
  'Oils, Ghee & Masala': '🫙',
  'Dairy & Breakfast': '🥛',
  'Tea, Coffee & Drinks': '☕',
  'Snacks & Noodles': '🍟',
  'Dry Fruits & Sweets': '🥜',
  'Cleaning & Household': '🧴',
  'Personal & Baby Care': '🧼',
};

const el = (id) => document.getElementById(id);

function showToast(msg) {
  const t = el('toast');
  t.textContent = msg;
  t.classList.remove('hidden');
  clearTimeout(showToast._timer);
  showToast._timer = setTimeout(() => t.classList.add('hidden'), 3200);
}

async function api(path, options = {}) {
  const { auth = false, headers: extraHeaders = {}, ...rest } = options;
  const headers = { 'Content-Type': 'application/json', ...extraHeaders };
  if (auth && state.storeToken) {
    headers.Authorization = `Bearer ${state.storeToken}`;
  }
  const res = await fetch(path, {
    headers,
    ...rest,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    if (res.status === 401 && auth) {
      clearStoreAuth();
    }
    throw new Error(data.error || `Request failed (${res.status})`);
  }
  return data;
}

function setStoreAuth(token, username) {
  state.storeToken = token;
  state.storeUser = username;
  localStorage.setItem('cs_store_token', token);
  localStorage.setItem('cs_store_user', username);
}

function clearStoreAuth() {
  state.storeToken = '';
  state.storeUser = '';
  state.orders = [];
  state.summary = null;
  localStorage.removeItem('cs_store_token');
  localStorage.removeItem('cs_store_user');
}

async function loadInitial() {
  const [products, members] = await Promise.all([
    api('/api/products'),
    api('/api/members'),
  ]);
  state.products = products;
  state.members = members;
  const found = members.find((m) => m.id === state.currentMember.id);
  if (found) state.currentMember = found;

  if (state.storeToken) {
    try {
      const me = await api('/api/store/me', { auth: true });
      state.storeUser = me.username;
    } catch (_) {
      clearStoreAuth();
    }
  }

  await refreshOrders();
  renderAll();
  connectLiveStream();
}

function connectLiveStream() {
  if (typeof EventSource === 'undefined') return;
  const source = new EventSource('/api/orders/stream');
  source.addEventListener('order_created', async () => {
    await refreshOrders();
    if (state.view === 'store') {
      showToast('New order received from community member!');
    }
  });
  source.addEventListener('order_updated', async () => {
    await refreshOrders();
  });
}

async function refreshOrders() {
  const myOrders = await api(
    `/api/orders?customerId=${encodeURIComponent(state.currentMember.id)}`
  );
  state.myOrders = myOrders;

  if (state.storeToken) {
    try {
      const [orders, summary] = await Promise.all([
        api('/api/orders', { auth: true }),
        api('/api/store/summary', { auth: true }),
      ]);
      state.orders = orders;
      state.summary = summary;
    } catch (_) {
      // Token expired or cleared
    }
  }
  renderHeader();
  if (state.view === 'orders') renderMyOrders();
  if (state.view === 'store') {
    if (!state.storeToken) {
      switchView('customer');
      openStoreLoginModal();
    } else {
      renderStore();
    }
  }
}

function switchView(view) {
  if (view === 'store' && !state.storeToken) {
    openStoreLoginModal();
    return;
  }
  state.view = view;
  el('customerView').classList.toggle('hidden', view !== 'customer');
  el('ordersView').classList.toggle('hidden', view !== 'orders');
  el('storeView').classList.toggle('hidden', view !== 'store');
  renderHeader();
  renderCartBar();
  if (view === 'orders') renderMyOrders();
  if (view === 'store') {
    el('storeUserLabel').textContent = state.storeUser || 'storeadmin';
    refreshOrders();
  }
}

function renderHeader() {
  const m = state.currentMember;
  el('memberBtn').innerHTML = `<strong>HOME</strong> • Flat ${m.flatNo} (${m.id}) ▾`;
  el('bannerFlat').textContent = `Flat ${m.flatNo}`;
  el('ordersMemberLabel').textContent = `${m.flatNo} (${m.id})`;

  const newCount = state.orders.filter((o) => o.status === 'new').length;
  el('roleToggleBtn').innerHTML =
    state.view === 'store'
      ? '🛒 Customer Shop'
      : `🏪 Store Portal <span id="newBadge" class="badge ${newCount === 0 ? 'hidden' : ''}">${newCount}</span>`;
}

function renderCategories() {
  const cats = ['All', ...new Set(state.products.map((p) => p.category)).values()];
  const sidebar = el('categorySidebar');
  sidebar.innerHTML = '';
  for (const cat of cats) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `cat-item ${state.selectedCategory === cat ? 'active' : ''}`;
    btn.innerHTML = `<span class="cat-emoji">${CAT_ICONS[cat] || '🛍️'}</span><span>${cat}</span>`;
    btn.onclick = () => {
      state.selectedCategory = cat;
      renderCategories();
      renderProducts();
    };
    sidebar.appendChild(btn);
  }
}

function buildStepper(productId, qty) {
  if (qty === 0) {
    const addBtn = document.createElement('button');
    addBtn.className = 'add-btn';
    addBtn.type = 'button';
    addBtn.textContent = 'ADD';
    addBtn.onclick = (e) => {
      e.stopPropagation();
      updateCart(productId, 1);
    };
    return addBtn;
  }
  const stepper = document.createElement('div');
  stepper.className = 'qty-stepper';
  stepper.innerHTML = `<button type="button">-</button><span>${qty}</span><button type="button">+</button>`;
  const [decBtn, , incBtn] = stepper.children;
  decBtn.onclick = (e) => {
    e.stopPropagation();
    updateCart(productId, qty - 1);
  };
  incBtn.onclick = (e) => {
    e.stopPropagation();
    updateCart(productId, qty + 1);
  };
  return stepper;
}

function renderProducts() {
  const q = state.searchQuery.trim().toLowerCase();
  const list = state.products.filter((p) => {
    if (state.selectedCategory !== 'All' && p.category !== state.selectedCategory) {
      return false;
    }
    if (q && !p.name.toLowerCase().includes(q) && !p.category.toLowerCase().includes(q)) {
      return false;
    }
    return true;
  });

  el('activeCategoryTitle').textContent = state.selectedCategory === 'All'
    ? (q ? `Search results for "${state.searchQuery}"` : 'All Products')
    : state.selectedCategory;
  el('productCountLabel').textContent = `${list.length} items`;

  const grid = el('productGrid');
  grid.innerHTML = '';
  for (const p of list) {
    const qty = state.cart[p.id] || 0;
    const card = document.createElement('div');
    card.className = 'product-card';
    const mediaHtml = p.imageUrl
      ? `<img class="product-img" src="${p.imageUrl}" alt="${p.name}" loading="lazy" onerror="this.style.display='none';this.nextElementSibling.style.display='grid';" /><span style="display:none">${p.emoji || '🛒'}</span>`
      : `${p.emoji || '🛒'}`;

    card.innerHTML = `
      <div>
        <div class="product-emoji">
          ${mediaHtml}
          ${p.inStock === false ? '<span class="oos-tag">OUT OF STOCK</span>' : ''}
        </div>
        <span class="eta-chip">⚡ 10 MINS</span>
        <div class="product-name">${p.name}</div>
        <div class="product-unit">${p.unit || '1 pack'}</div>
      </div>
      <div class="product-footer">
        <span class="product-price">₹${p.price}</span>
        <div class="action-slot"></div>
      </div>
    `;

    card.querySelector('.product-emoji').onclick = () => openProductModal(p);
    card.querySelector('.product-name').onclick = () => openProductModal(p);

    const slot = card.querySelector('.action-slot');
    if (p.inStock === false) {
      slot.innerHTML = '<span style="font-size:11.5px;color:#9ca3af;font-weight:700">Unavailable</span>';
    } else {
      slot.appendChild(buildStepper(p.id, qty));
    }
    grid.appendChild(card);
  }
}

function openProductModal(p) {
  el('pmCategory').textContent = `⚡ 10 MINS • ${p.category}`;
  el('pmImg').src = p.imageUrl || '';
  el('pmImg').alt = p.name;
  el('pmTitle').textContent = p.name;
  el('pmUnit').textContent = p.unit || '1 pack';
  el('pmDesc').textContent = p.description || '';
  el('pmPrice').textContent = `₹${p.price}`;
  const slot = el('pmAction');
  slot.innerHTML = '';
  if (p.inStock === false) {
    slot.innerHTML = '<span style="color:#dc2626;font-weight:700">Out of Stock</span>';
  } else {
    slot.appendChild(buildStepper(p.id, state.cart[p.id] || 0));
  }
  el('productModal').classList.remove('hidden');
}

function updateCart(productId, qty) {
  if (qty <= 0) delete state.cart[productId];
  else state.cart[productId] = qty;
  renderProducts();
  renderCartBar();
  if (!el('checkoutModal').classList.contains('hidden')) {
    if (getCartTotals().count === 0) {
      el('checkoutModal').classList.add('hidden');
    } else {
      renderCheckoutItems();
    }
  }
}

function getCartTotals() {
  let count = 0;
  let total = 0;
  for (const [id, qty] of Object.entries(state.cart)) {
    const p = state.products.find((x) => x.id === id);
    if (p) {
      count += qty;
      total += p.price * qty;
    }
  }
  return { count, total };
}

function renderCartBar() {
  const { count, total } = getCartTotals();
  const bar = el('floatingCart');
  const show = state.view === 'customer' && count > 0;
  bar.classList.toggle('hidden', !show);
  if (show) {
    el('cartSummaryTop').textContent = `${count} ${count === 1 ? 'ITEM' : 'ITEMS'}`;
    el('cartSummaryPrice').textContent = `₹${total.toFixed(0)}`;
  }
}

function statusText(status) {
  if (status === 'new') return 'Order Received by Store';
  if (status === 'confirmed') return 'Picked & Out for Delivery';
  if (status === 'delivered') return 'Delivered to Doorstep';
  return status;
}

function renderMyOrders() {
  const list = state.myOrders;
  const root = el('myOrdersList');
  if (list.length === 0) {
    root.innerHTML = '<div class="order-card">No orders yet for this member.</div>';
    return;
  }
  root.innerHTML = list
    .map(
      (o) => `
      <div class="order-card">
        <div class="order-top">
          <strong>${o.id}</strong>
          <span class="status-pill ${o.status}">${statusText(o.status)}</span>
        </div>
        <div class="order-meta">Paid ₹${o.total} (${(o.paymentMethod || 'UPI').toUpperCase()}) • ${o.address}</div>
        <div class="order-items">
          ${o.items.map((i) => `<div>${i.emoji || ''} ${i.name} x${i.qty} — ₹${i.price * i.qty}</div>`).join('')}
        </div>
      </div>`
    )
    .join('');
}

function renderStore() {
  const s = state.summary || { newCount: 0, confirmedCount: 0, deliveredCount: 0, todayRevenue: 0 };
  el('sumNew').textContent = s.newCount;
  el('sumPicked').textContent = s.confirmedCount;
  el('sumDelivered').textContent = s.deliveredCount;
  el('sumRevenue').textContent = `₹${s.todayRevenue}`;

  const root = el('storeContent');
  if (state.storeTab === 'stock') {
    root.innerHTML = '';
    for (const p of state.products) {
      const card = document.createElement('div');
      card.className = 'order-card';
      card.style.display = 'flex';
      card.style.justifyContent = 'space-between';
      card.style.alignItems = 'center';
      const thumbHtml = p.imageUrl
        ? `<img class="stock-thumb" src="${p.imageUrl}" alt="${p.name}" loading="lazy" />`
        : `<span style="font-size:26px">${p.emoji}</span>`;
      card.innerHTML = `
        <div class="stock-row-left">
          ${thumbHtml}
          <div>
            <strong>${p.name}</strong>
            <div class="order-meta">${p.category} • ${p.unit} • ₹${p.price}</div>
          </div>
        </div>
        <button class="nav-pill ${p.inStock !== false ? 'store-pill' : ''}" type="button">
          ${p.inStock !== false ? 'In Stock' : 'Out of Stock'}
        </button>
      `;
      card.querySelector('button').onclick = async () => {
        const updated = await api(`/api/products/${p.id}`, {
          method: 'PATCH',
          auth: true,
          body: JSON.stringify({ inStock: p.inStock === false }),
        });
        p.inStock = updated.inStock;
        renderStore();
        renderProducts();
      };
      root.appendChild(card);
    }
    return;
  }

  const filtered = state.orders.filter((o) => o.status === state.storeTab);
  if (filtered.length === 0) {
    root.innerHTML = '<div class="order-card">No orders in this stage.</div>';
    return;
  }

  root.innerHTML = '';
  for (const o of filtered) {
    const card = document.createElement('div');
    card.className = 'order-card';
    card.innerHTML = `
      <div class="order-top">
        <strong>${o.flatNo ? `${o.flatNo} • ` : ''}${o.customerName || o.customerId}</strong>
        <span class="status-pill ${o.status}">₹${o.total} PAID</span>
      </div>
      <div class="order-meta">${o.id} • ${o.customerPhone || ''} • ${o.address}</div>
      ${o.notes ? `<div class="order-meta" style="color:#c2410c">Note: ${o.notes}</div>` : ''}
      <div class="order-items">
        ${o.items.map((i) => `<div>• ${i.emoji || ''} ${i.name} x${i.qty} — ₹${i.price * i.qty}</div>`).join('')}
      </div>
      <div class="order-actions"></div>
    `;
    const actions = card.querySelector('.order-actions');
    if (o.status === 'new') {
      const pickBtn = document.createElement('button');
      pickBtn.className = 'action-btn';
      pickBtn.type = 'button';
      pickBtn.textContent = 'Confirm & Pick Order';
      pickBtn.onclick = async () => {
        await api(`/api/orders/${o.id}/status`, {
          method: 'PUT',
          auth: true,
          body: JSON.stringify({ status: 'confirmed' }),
        });
        await refreshOrders();
        showToast(`Order ${o.id} picked!`);
      };
      const cancelBtn = document.createElement('button');
      cancelBtn.className = 'action-btn secondary';
      cancelBtn.type = 'button';
      cancelBtn.textContent = 'Cancel';
      cancelBtn.onclick = async () => {
        await api(`/api/orders/${o.id}/status`, {
          method: 'PUT',
          auth: true,
          body: JSON.stringify({ status: 'cancelled' }),
        });
        await refreshOrders();
      };
      actions.append(pickBtn, cancelBtn);
    } else if (o.status === 'confirmed') {
      const deliverBtn = document.createElement('button');
      deliverBtn.className = 'action-btn';
      deliverBtn.type = 'button';
      deliverBtn.textContent = 'Deliver to Doorstep';
      deliverBtn.onclick = async () => {
        await api(`/api/orders/${o.id}/status`, {
          method: 'PUT',
          auth: true,
          body: JSON.stringify({ status: 'delivered' }),
        });
        await refreshOrders();
        showToast(`Order ${o.id} delivered!`);
      };
      actions.appendChild(deliverBtn);
    }
    root.appendChild(card);
  }
}

function openMemberModal() {
  el('memberModal').classList.remove('hidden');
  renderMemberList('');
}

function renderMemberList(q) {
  const norm = q.trim().toLowerCase();
  const list = state.members
    .filter(
      (m) =>
        !norm ||
        m.id.toLowerCase().includes(norm) ||
        m.flatNo.toLowerCase().includes(norm) ||
        m.name.toLowerCase().includes(norm)
    )
    .slice(0, 40);

  const root = el('memberList');
  root.innerHTML = '';
  for (const m of list) {
    const row = document.createElement('div');
    row.className = 'member-row';
    row.innerHTML = `
      <div>
        <strong>${m.flatNo} • ${m.name}</strong>
        <div style="font-size:12px;color:#6b7280">${m.id} • ${m.phone}</div>
      </div>
      <span>${m.id === state.currentMember.id ? '✓ Active' : 'Select'}</span>
    `;
    row.onclick = async () => {
      state.currentMember = m;
      el('memberModal').classList.add('hidden');
      await refreshOrders();
      renderHeader();
      if (state.view === 'orders') renderMyOrders();
      showToast(`Switched to ${m.flatNo} (${m.id})`);
    };
    root.appendChild(row);
  }
}

function renderCheckoutItems() {
  const { total } = getCartTotals();
  const itemsDiv = el('checkoutItems');
  itemsDiv.innerHTML = '';

  for (const [id, qty] of Object.entries(state.cart)) {
    const p = state.products.find((x) => x.id === id);
    if (!p) continue;
    const row = document.createElement('div');
    row.className = 'co-item-row';
    row.innerHTML = `
      <div class="co-item-left">
        ${p.imageUrl ? `<img src="${p.imageUrl}" alt="${p.name}" />` : ''}
        <div>
          <div style="font-weight:700">${p.name}</div>
          <div style="font-size:11.5px;color:#666c7a">${p.unit} • ₹${p.price}</div>
        </div>
      </div>
      <div style="display:flex;align-items:center;gap:8px">
        <div class="qty-slot"></div>
        <strong>₹${p.price * qty}</strong>
      </div>
    `;
    row.querySelector('.qty-slot').appendChild(buildStepper(p.id, qty));
    itemsDiv.appendChild(row);
  }

  el('billItemsTotal').textContent = `₹${total.toFixed(2)}`;
  el('billGrandTotal').textContent = `₹${total.toFixed(2)}`;
  el('payNowBtn').textContent = `Pay ₹${total.toFixed(0)} & Confirm Order`;
}

function openCheckoutModal() {
  renderCheckoutItems();
  el('coName').value = state.currentMember.name;
  el('coPhone').value = state.currentMember.phone;
  el('coAddress').value = state.currentMember.address;
  el('coNotes').value = '';
  el('checkoutModal').classList.remove('hidden');
}

async function handleCheckoutPay() {
  const btn = el('payNowBtn');
  const address = el('coAddress').value.trim();
  if (!address) return showToast('Please enter doorstep address');
  const method = document.querySelector('input[name="payMethod"]:checked')?.value || 'upi';

  btn.disabled = true;
  btn.textContent = 'Processing Payment...';
  try {
    const items = Object.entries(state.cart).map(([productId, qty]) => ({
      productId,
      qty,
    }));
    const session = await api('/api/payments/create-order', {
      method: 'POST',
      body: JSON.stringify({ customerId: state.currentMember.id, items }),
    });
    const result = await api('/api/payments/verify', {
      method: 'POST',
      body: JSON.stringify({
        razorpayOrderId: session.razorpayOrderId,
        customerId: state.currentMember.id,
        customerName: el('coName').value.trim(),
        customerPhone: el('coPhone').value.trim(),
        address,
        notes: el('coNotes').value.trim(),
        paymentMethod: method,
      }),
    });
    state.cart = {};
    el('checkoutModal').classList.add('hidden');
    await refreshOrders();
    renderProducts();
    renderCartBar();
    showToast(`Order ${result.order.id} confirmed & sent to store!`);
    switchView('orders');
  } catch (err) {
    showToast(err.message);
  } finally {
    btn.disabled = false;
  }
}

function renderAll() {
  renderHeader();
  renderCategories();
  renderProducts();
  renderCartBar();
}

el('searchInput').addEventListener('input', (e) => {
  state.searchQuery = e.target.value;
  renderProducts();
});
el('memberBtn').onclick = openMemberModal;
el('changeMemberLink').onclick = openMemberModal;
el('closeMemberModal').onclick = () => el('memberModal').classList.add('hidden');
el('closeProductModal').onclick = () => el('productModal').classList.add('hidden');
el('memberSearchInput').addEventListener('input', (e) => renderMemberList(e.target.value));
el('ordersNavBtn').onclick = () => switchView('orders');
el('backToShopBtn').onclick = () => switchView('customer');
el('roleToggleBtn').onclick = () => switchView(state.view === 'store' ? 'customer' : 'store');
el('openCheckoutBtn').onclick = openCheckoutModal;
el('closeCheckoutModal').onclick = () => el('checkoutModal').classList.add('hidden');
el('payNowBtn').onclick = handleCheckoutPay;

function openStoreLoginModal() {
  el('storeLoginError').classList.add('hidden');
  el('storeLoginError').textContent = '';
  el('storeLoginPass').value = '';
  el('storeLoginModal').classList.remove('hidden');
  setTimeout(() => el('storeLoginPass').focus(), 50);
}

el('closeStoreLoginModal').onclick = () => el('storeLoginModal').classList.add('hidden');
el('storeLogoutBtn').onclick = () => {
  clearStoreAuth();
  switchView('customer');
  showToast('Store Portal locked');
};
el('storeLoginForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = el('storeLoginSubmit');
  const errBox = el('storeLoginError');
  errBox.classList.add('hidden');
  btn.disabled = true;
  btn.textContent = 'Verifying...';
  try {
    const res = await api('/api/store/login', {
      method: 'POST',
      body: JSON.stringify({
        username: el('storeLoginUser').value.trim(),
        password: el('storeLoginPass').value,
      }),
    });
    setStoreAuth(res.token, res.username);
    el('storeLoginModal').classList.add('hidden');
    switchView('store');
    showToast('Welcome to Store Portal!');
  } catch (err) {
    errBox.textContent = err.message;
    errBox.classList.remove('hidden');
  } finally {
    btn.disabled = false;
    btn.textContent = 'Unlock Store Portal';
  }
});

document.querySelectorAll('.tab-btn').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.tab-btn').forEach((b) => b.classList.remove('active'));
    btn.classList.add('active');
    state.storeTab = btn.dataset.tab;
    renderStore();
  };
});

loadInitial().catch((err) => showToast(`Server error: ${err.message}`));
