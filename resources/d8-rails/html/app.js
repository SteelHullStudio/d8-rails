(() => {
    const cabHud = document.getElementById('cab-hud');
    const cabSpeed = document.getElementById('cab-speed');
    const barThrottle = document.getElementById('bar-throttle');
    const barBrake = document.getElementById('bar-brake');
    const barFuel = document.getElementById('bar-fuel');
    const valThrottle = document.getElementById('val-throttle');
    const valBrake = document.getElementById('val-brake');
    const valFuel = document.getElementById('val-fuel');
    const badgeDir = document.getElementById('badge-dir');
    const badgeHb = document.getElementById('badge-hb');
    const badgeCruise = document.getElementById('badge-cruise');
    const badgeLights = document.getElementById('badge-lights');
    const badgeDerail = document.getElementById('badge-derail');

    const buildHud = document.getElementById('build-hud');
    const buildLabel = document.getElementById('build-label');
    const buildMeta = document.getElementById('build-meta');
    const buildTag = document.getElementById('build-tag');
    const buildHints = document.getElementById('build-hints');
    const HINTS = {
        held: [['LMB', 'Place'], ['R', 'Rotate 45°'], ['RMB', 'Remove'], ['/railsnap', 'Snap']],
        snapped: [['LMB', 'Place'], ['R', 'Other way'], ['MMB', 'Auto-complete'], ['RMB', 'Remove'], ['/railsnap', 'Snap']],
        complete: [['LMB', 'Confirm'], ['RMB', 'Cancel'], ['R', 'Other way']],
        car: [['LMB', 'Place on track'], ['RMB', 'Pick up'], ['F', 'Cab'], ['K', 'Couple']],
        build: [['LMB', 'Place'], ['R', 'Rotate 45°'], ['/railnext', 'Next'], ['/railsnap', 'Snap'], ['/railremove', 'Remove'], ['B', 'Exit']],
    };
    let hintsMode = null;

    function renderHints(mode) {
        if (hintsMode === mode) return;
        hintsMode = mode;
        buildHints.textContent = '';
        for (const [key, text] of HINTS[mode] || HINTS.build) {
            const span = document.createElement('span');
            const b = document.createElement('b');
            b.textContent = key;
            span.appendChild(b);
            span.appendChild(document.createTextNode(' ' + text));
            buildHints.appendChild(span);
        }
    }

    const storageOverlay = document.getElementById('storage-overlay');
    const storageSubtitle = document.getElementById('storage-subtitle');
    const cartList = document.getElementById('cart-list');
    const playerList = document.getElementById('player-list');
    const btnClose = document.getElementById('btn-close');
    const btnTip = document.getElementById('btn-tip');

    // how the cart of this page stands, and which one that is
    let isTipped = false;
    let shownCart = '';

    function showTipped(tipped) {
        isTipped = tipped;
        btnTip.textContent = isTipped ? 'Untip Tub' : 'Tip Tub';
    }

    function postNui(name, payload) {
        fetch(`https://d8-rails/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload || {}),
        }).catch(() => {});
    }

    function pct(v) {
        return Math.max(0, Math.min(100, Math.round((Number(v) || 0) * 100)));
    }

    function renderCab(visible, data) {
        if (!visible || !data) {
            cabHud.classList.add('hidden');
            return;
        }
        cabHud.classList.remove('hidden');
        cabSpeed.textContent = String(Math.round(Number(data.speedKmh) || 0));

        const t = pct(data.throttle);
        const b = pct(data.brake);
        const f = data.maxFuel > 0 ? pct((data.fuel || 0) / data.maxFuel) : 0;

        barThrottle.style.width = `${t}%`;
        barBrake.style.width = `${b}%`;
        barFuel.style.width = `${f}%`;
        valThrottle.textContent = `${t}%`;
        valBrake.textContent = `${b}%`;
        const left = Number(data.fuelMinutes);
        valFuel.textContent = Number.isFinite(left) ? `${left < 1 ? '<1' : Math.round(left)} min` : `${f}%`;

        badgeDir.textContent = data.reverse ? 'REV' : 'FWD';
        badgeDir.classList.toggle('on', Boolean(data.reverse));
        badgeHb.classList.toggle('on', Boolean(data.handbrake));
        badgeCruise.textContent = data.cruiseKmh ? `CRU ${Math.round(data.cruiseKmh)}` : 'CRU';
        badgeCruise.classList.toggle('ok', Boolean(data.cruiseKmh));
        badgeLights.classList.toggle('on', Boolean(data.lights));
        badgeDerail.classList.toggle('hidden', !data.derailed);
    }

    function renderBuild(visible, data) {
        if (!visible || !data) {
            buildHud.classList.add('hidden');
            return;
        }
        buildHud.classList.remove('hidden');
        if (data.mode === 'complete') {
            buildTag.textContent = 'AUTO-COMPLETE';
            const take = data.take ? ` · takes up ${data.take}` : '';
            buildLabel.textContent = data.missing ? `Still needed: ${data.missing}` : `Uses ${data.cost}`;
            buildMeta.textContent = `${data.length.toFixed(1)} m${take} · WAY ${data.way}/${data.ways}`;
            renderHints('complete');
            return;
        }
        buildLabel.textContent = data.label || data.prefab || '';
        const held = data.mode === 'held';
        buildTag.textContent = held ? 'PLACING' : 'BUILD MODE';
        const lead = held ? `${data.count || 0} in hand` : `${data.index}/${data.total}`;
        if (data.kind === 'car') {
            buildMeta.textContent = data.reason ? `${lead} · ${data.reason}` : `${lead} · aim at a track`;
            renderHints('car');
            return;
        }
        const snapText = data.hint ? data.hint : data.snapped ? (data.closes ? `CLOSES THE GAP · WAY ${data.way || 1}/${data.ways || 1}` : data.ways ? `ON END · WAY ${data.way}/${data.ways}` : 'ON END') : `${data.yaw}° · ${data.snap ? 'SNAP' : 'FREE'}`;
        buildMeta.textContent = `${lead} · ${snapText}`;
        renderHints(data.snapped ? 'snapped' : held ? 'held' : 'build');
    }

    function makeItemRow(name, count, buttons) {
        const row = document.createElement('div');
        row.className = 'item-row';

        const left = document.createElement('div');
        left.className = 'item-name';
        left.textContent = name;
        const cnt = document.createElement('span');
        cnt.className = 'item-count';
        cnt.textContent = `x${count}`;
        left.appendChild(cnt);

        const right = document.createElement('div');
        right.className = 'item-btns';
        buttons.forEach(({ label, onClick }) => {
            const btn = document.createElement('button');
            btn.className = 'mini-btn';
            btn.textContent = label;
            btn.addEventListener('click', onClick);
            right.appendChild(btn);
        });

        row.appendChild(left);
        row.appendChild(right);
        return row;
    }

    // 'gunPistol · Q3 · 41%' (what is left before it breaks); of several qualities the first is the one that goes into the cart next
    function withQuality(it) {
        const list = Array.isArray(it.qualities) && it.qualities.length ? it.qualities : (it.quality > 0 ? [it.quality] : []);
        const parts = [it.name];
        if (list.length) parts.push(list.map((q) => `Q${q}`).join(', '));
        if (typeof it.durability === 'number') parts.push(`${Math.round(it.durability * 100)}%`);
        return parts.join(' · ');
    }

    function renderStorage(visible, data) {
        if (!visible || !data) {
            storageOverlay.classList.add('hidden');
            return;
        }
        storageOverlay.classList.remove('hidden');
        const cart = `${data.trainId}/${data.carIndex}`;
        if (typeof data.tipped === 'boolean') showTipped(data.tipped);
        else if (cart !== shownCart) showTipped(false);
        shownCart = cart;
        const cartItems = Array.isArray(data.cartItems) ? data.cartItems : [];
        const playerItems = Array.isArray(data.playerItems) ? data.playerItems : [];
        storageSubtitle.textContent = `Train #${data.trainId} · Car #${data.carIndex} · ${cartItems.length} / ${data.maxSlots || 16} slots`;

        cartList.innerHTML = '';
        if (cartItems.length === 0) {
            cartList.innerHTML = '<div class="empty-note">Cart is empty.</div>';
        } else {
            cartItems.forEach((it, idx) => {
                const slot = idx + 1;
                cartList.appendChild(makeItemRow(withQuality(it), it.count, [
                    { label: '-1', onClick: () => postNui('withdraw', { slot, count: 1 }) },
                    { label: '-5', onClick: () => postNui('withdraw', { slot, count: Math.min(5, it.count) }) },
                    { label: 'All', onClick: () => postNui('withdraw', { slot, count: it.count }) },
                ]));
            });
        }

        playerList.innerHTML = '';
        if (playerItems.length === 0) {
            playerList.innerHTML = '<div class="empty-note">No items in inventory.</div>';
        } else {
            playerItems.forEach((it) => {
                playerList.appendChild(makeItemRow(withQuality(it), it.count, [
                    { label: '+1', onClick: () => postNui('deposit', { item: it.name, count: 1 }) },
                    { label: '+5', onClick: () => postNui('deposit', { item: it.name, count: Math.min(5, it.count) }) },
                    { label: 'All', onClick: () => postNui('deposit', { item: it.name, count: it.count }) },
                ]));
            });
        }
    }

    btnClose.addEventListener('click', () => postNui('closeStorage'));
    btnTip.addEventListener('click', () => {
        showTipped(!isTipped);
        postNui('tipCart', { tipped: isTipped });
    });

    window.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && !storageOverlay.classList.contains('hidden')) {
            postNui('closeStorage');
        }
    });

    window.addEventListener('message', (event) => {
        const msg = event.data || {};
        if (msg.type === 'cabHud') renderCab(msg.visible, msg.data);
        else if (msg.type === 'buildHud') renderBuild(msg.visible, msg.data);
        else if (msg.type === 'storage') renderStorage(msg.visible, msg.data);
        else if (msg.type === 'cartTipped') showTipped(msg.tipped === true);
    });
})();
