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
    const badgeHealth = document.getElementById('badge-health');
    const badgeFast = document.getElementById('badge-fast');

    const buildHud = document.getElementById('build-hud');
    const buildLabel = document.getElementById('build-label');
    const buildMeta = document.getElementById('build-meta');
    const buildTag = document.getElementById('build-tag');
    const buildHints = document.getElementById('build-hints');
    const HINTS = {
        held: [['LMB', 'Place'], ['R', 'Rotate 45°'], ['RMB', 'Remove'], ['/railsnap', 'Snap']],
        snapped: [['LMB', 'Place'], ['R', 'Other way'], ['MMB', 'Auto-complete'], ['RMB', 'Remove'], ['/railsnap', 'Snap']],
        complete: [['LMB', 'Confirm'], ['RMB', 'Cancel'], ['R', 'Other way']],
        station: [['LMB', 'Look what it takes'], ['R', 'Other side'], ['MMB', 'Next kind'], ['/railstation', 'Undo, name, remove']],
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
    const storageTitle = document.getElementById('storage-title');
    const cartHead = document.getElementById('cart-head');
    const lever = document.getElementById('lever');
    const stationCarts = document.getElementById('station-carts');
    // what the player carries, for a page that is told only what lies in the station
    let carried = [];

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
        badgeHealth.classList.toggle('hidden', data.health === undefined || data.health === null);
        badgeHealth.textContent = `${data.health}% WHOLE`;
        badgeFast.classList.toggle('hidden', !data.tooFast);
        // for a curve or the end of the track: how fast it may go there
        badgeFast.textContent = typeof data.tooFast === 'number' ? `TOO FAST: ${data.tooFast} KM/H` : 'TOO FAST';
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
        if (data.mode === 'station') {
            buildTag.textContent = 'STATION';
            buildLabel.textContent = data.label;
            buildMeta.textContent = data.reason ? `Not here: ${data.reason}` : data.length ? `${data.length} m · FITS` : 'aim at straight track';
            renderHints('station');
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
        if (count !== null) {
            const cnt = document.createElement('span');
            cnt.className = 'item-count';
            cnt.textContent = `x${count}`;
            left.appendChild(cnt);
        }

        const right = document.createElement('div');
        right.className = 'item-btns';
        buttons.forEach(({ label, onClick }) => {
            const btn = document.createElement('button');
            btn.className = 'mini-btn';
            btn.textContent = label;
            if (onClick) btn.addEventListener('click', onClick);
            else btn.disabled = true;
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

    // The carts that stand at the station, and what its lever does.
    function renderStation(data) {
        for (const btn of lever.querySelectorAll('button')) btn.classList.toggle('on', btn.dataset.mode === data.lever);
        stationCarts.textContent = '';
        const carts = Array.isArray(data.carts) ? data.carts : [];
        if (carts.length === 0) {
            const note = document.createElement('div');
            note.className = 'empty-note';
            note.textContent = 'No mine cart stands at the platform.';
            stationCarts.appendChild(note);
        }
        carts.forEach((c, i) => {
            const what = c.items > 0 ? `${c.items} items, ${c.kinds} of ${c.slots} slots` : 'empty';
            stationCarts.appendChild(makeItemRow(`Cart ${i + 1} · ${what}`, null, c.may ? [
                { label: 'Load all', onClick: () => postNui('stationMove', { car: c.id, load: true }) },
                { label: 'Unload all', onClick: () => postNui('stationMove', { car: c.id, load: false }) },
            ] : [{ label: 'Not yours' }]));
        });
    }

    const askOverlay = document.getElementById('ask-overlay');
    const askName = document.getElementById('ask-name');
    const askYes = document.getElementById('ask-yes');

    function lines(id, texts) {
        const box = document.getElementById(id);
        box.textContent = '';
        for (const { text, value, bad } of texts) {
            const row = document.createElement('div');
            row.className = bad ? 'ask-line bad' : 'ask-line';
            for (const part of [text, value]) {
                const span = document.createElement('span');
                span.textContent = part || '';
                row.appendChild(span);
            }
            box.appendChild(row);
        }
        return texts.length;
    }

    // What a station takes and what has to go for it: the builder says yes or no.
    function renderAsk(visible, data) {
        if (!visible || !data) {
            askOverlay.classList.add('hidden');
            return;
        }
        document.getElementById('ask-subtitle').textContent = `${data.label} · ${data.length} m`;
        document.getElementById('ask-changed').classList.toggle('hidden', !data.changed);
        // the name that was typed stays when the question comes again
        if (!data.changed || !askName.value) askName.value = data.name || '';
        const cost = Array.isArray(data.cost) ? data.cost : [];
        lines('ask-cost', cost.length ? cost.map((c) => ({ text: `${c.count}x ${c.label}`, value: `you have ${c.have}`, bad: c.have < c.count })) : [{ text: 'Nothing' }]);
        const other = Array.isArray(data.other) ? data.other : [];
        const ground = [];
        if (data.ground > 0) ground.push({ text: `${data.ground}x ground`, value: 'dug away' });
        other.slice(0, 6).forEach(([name, n]) => ground.push({ text: `${n}x ${name}`, value: 'taken away' }));
        if (other.length > 6) ground.push({ text: `and ${other.length - 6} other kinds`, value: 'taken away' });
        if (data.gone > 0) ground.push({ text: `${data.gone}x too large to put back`, value: 'gone for good', bad: true });
        if (data.filled > 0) ground.push({ text: `${data.filled}x concrete`, value: 'under it, where the ground is lower' });
        document.getElementById('ask-ground-head').textContent = ground.length ? 'IN THE WAY' : 'NOTHING IS IN THE WAY';
        lines('ask-ground', ground);
        document.getElementById('ask-undo').textContent = `/railstation undo takes it away again within ${data.undo} minutes and gives back what it cost.`;
        askYes.disabled = cost.some((c) => c.have < c.count);
        askOverlay.classList.remove('hidden');
        askName.focus();
        askName.select();
    }

    function build() {
        if (!askYes.disabled) postNui('stationBuild', { name: askName.value });
    }
    askYes.addEventListener('click', build);
    document.getElementById('ask-no').addEventListener('click', () => postNui('stationCancel'));
    lever.addEventListener('click', (e) => {
        const mode = e.target.dataset && e.target.dataset.mode;
        if (mode) postNui('stationLever', { mode });
    });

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
        if (Array.isArray(data.playerItems)) carried = data.playerItems;
        const cartItems = Array.isArray(data.cartItems) ? data.cartItems : [];
        const playerItems = data.station ? carried : Array.isArray(data.playerItems) ? data.playerItems : [];
        const station = Boolean(data.station);
        storageTitle.textContent = station ? data.name : (data.title || 'RAIL CAR STORAGE');
        cartHead.textContent = station ? 'IN THE STATION' : 'CAR CARGO';
        btnTip.classList.toggle('hidden', station || data.tippable === false);
        lever.classList.toggle('hidden', !station);
        stationCarts.classList.toggle('hidden', !station);
        storageSubtitle.textContent = station ? `Station storage · ${cartItems.length} / ${data.maxSlots} slots`
            : `Train #${data.trainId} · Car #${data.carIndex} · ${cartItems.length} / ${data.maxSlots || 16} slots`;
        if (station) renderStation(data);

        cartList.innerHTML = '';
        if (cartItems.length === 0) {
            cartList.innerHTML = `<div class="empty-note">${station ? 'Nothing is stored here.' : 'Cart is empty.'}</div>`;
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
        if (!askOverlay.classList.contains('hidden')) {
            if (e.key === 'Escape') postNui('stationCancel');
            else if (e.key === 'Enter') build();
        } else if (e.key === 'Escape' && !storageOverlay.classList.contains('hidden')) {
            postNui('closeStorage');
        }
    });

    const turretHud = document.getElementById('turret-hud');
    const turretReticle = document.getElementById('turret-reticle');
    const turretAmmo = document.getElementById('turret-ammo');
    const labelHeat = document.getElementById('label-heat');
    const barHeat = document.getElementById('bar-heat');
    const valHeat = document.getElementById('val-heat');
    const badgeTurret = document.getElementById('badge-turret');
    const badgeOverheat = document.getElementById('badge-overheat');
    const retHit = document.getElementById('ret-hit');
    let hitTimer = null;

    function renderTurret(visible, data) {
        if (!visible || !data) {
            turretHud.classList.add('hidden');
            turretReticle.classList.add('hidden');
            return;
        }
        turretHud.classList.remove('hidden');
        turretReticle.classList.remove('hidden');
        const cannon = data.mode === 'cannon';
        if (badgeTurret) badgeTurret.textContent = data.badge || (cannon ? '105MM HE' : 'TWIN 7.62');
        if (labelHeat) labelHeat.textContent = cannon ? 'LOAD' : 'HEAT';
        turretAmmo.textContent = data.requireAmmo === false || Number(data.ammo) < 0 ? 'INF' : String(Math.max(0, Math.floor(Number(data.ammo) || 0)));
        const maxH = Math.max(1, Number(data.maxHeat) || 32);
        const h = pct((Number(data.heat) || 0) / maxH);
        barHeat.style.width = `${h}%`;
        valHeat.textContent = cannon ? (data.reloading ? `${h}%` : 'RDY') : `${h}%`;
        badgeOverheat.textContent = cannon ? 'RELOAD' : 'OVERHEAT';
        badgeOverheat.classList.toggle('hidden', cannon ? !data.reloading : !data.overheated);
    }

    function flashTurretHit(killed) {
        retHit.classList.remove('hidden');
        retHit.classList.toggle('kill', Boolean(killed));
        if (hitTimer) clearTimeout(hitTimer);
        hitTimer = setTimeout(() => retHit.classList.add('hidden'), killed ? 220 : 120);
    }

    window.addEventListener('message', (event) => {
        const msg = event.data || {};
        if (msg.type === 'cabHud') renderCab(msg.visible, msg.data);
        else if (msg.type === 'buildHud') renderBuild(msg.visible, msg.data);
        else if (msg.type === 'storage') renderStorage(msg.visible, msg.data);
        else if (msg.type === 'stationAsk') renderAsk(msg.visible, msg.data);
        else if (msg.type === 'cartTipped') showTipped(msg.tipped === true);
        else if (msg.type === 'turretHud') renderTurret(msg.visible, msg.data);
        else if (msg.type === 'turretHit') flashTurretHit(msg.killed);
    });
})();
