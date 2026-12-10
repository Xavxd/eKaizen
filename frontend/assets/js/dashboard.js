// ---------- Access guard ----------
async function loadDashboard() {
  const { data, error } = await db.auth.getUser();

  if (error) {
    console.error('Could not verify the signed-in user.', error);
    window.location.replace('index.html');
    return;
  }
  if (!data.user) {
    window.location.replace('index.html');
    return;
  }

  document.body.hidden = false;
  initDashboard(data.user);
}

void loadDashboard();

// ---------- DEMO DATA (replace with backend data) ----------
const DEMO_POINTS = 150; // later: SUM(puntos) from TRANSACCION_PUNTOS for this user

const REWARDS = [
  { org: 'EcoCafé',      name: 'Free coffee',            category: 'Food',      cost: 50 },
  { org: 'CityBus',      name: '2 free trips',           category: 'Transport', cost: 80 },
  { org: 'GreenMart',    name: '10% off your purchase',  category: 'Shopping',  cost: 120 },
  { org: 'Municipio Verde', name: 'Tree planting kit',   category: 'Community', cost: 200 },
  { org: 'GreenMart',    name: 'Reusable bag set',       category: 'Shopping',  cost: 300 },
  { org: 'CityBus',      name: 'Monthly transit pass',   category: 'Transport', cost: 500 },
];

const CODE_LIFETIME_SECONDS = 5 * 60;
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // 32 chars, no 0/O/1/I

// ---------- Helpers ----------
function el(tag, className, text) {
  const node = document.createElement(tag);
  node.className = className;
  node.textContent = text;
  return node;
}

// ---------- Dashboard ----------
function initDashboard(user) {
  const name = user.user_metadata?.nombre || user.email?.split('@')[0] || 'User';
  document.getElementById('navName').textContent = name;
  document.getElementById('welcomeName').textContent = name;

  document.getElementById('logoutBtn').addEventListener('click', async () => {
    const { error } = await db.auth.signOut();
    if (error) {
      console.error('Could not sign out.', error);
      document.getElementById('rewardsStatus').textContent = 'Could not log out. Please try again.';
      return;
    }
    window.location.replace('index.html');
  });

  document.getElementById('pointsValue').textContent = DEMO_POINTS.toLocaleString('en-US');

  renderRewards(DEMO_POINTS);
  setupCodes(user);
}

function renderRewards(points) {
  const grid = document.getElementById('rewardsGrid');
  const status = document.getElementById('rewardsStatus');
  grid.replaceChildren();

  REWARDS.forEach((reward) => {
    const card = document.createElement('article');
    card.className = 'reward_card';

    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'btn_main btn_small reward_btn';

    const missing = reward.cost - points;
    if (missing > 0) {
      button.disabled = true;
      button.textContent = `${missing} pts to go`;
    } else {
      button.textContent = 'Redeem';
      button.addEventListener('click', () => {
        // TODO: POST the redemption to the backend (creates CANJE + GASTO)
        status.textContent = `Redeeming "${reward.name}" will work once the backend is connected.`;
      });
    }

    card.append(
      el('p', 'reward_org', reward.org),
      el('h4', 'reward_name', reward.name),
      el('p', 'reward_category', reward.category),
      el('p', 'reward_cost', `${reward.cost} pts`),
      button
    );
    grid.append(card);
  });
}

// ---------- Temporary codes ----------
function generateCode() {
  const bytes = new Uint8Array(12);
  crypto.getRandomValues(bytes);
  const chars = Array.from(bytes, (b) => CODE_ALPHABET[b % CODE_ALPHABET.length]);
  return `KZN-${chars.slice(0, 4).join('')}-${chars.slice(4, 8).join('')}-${chars.slice(8).join('')}`;
}

function renderQrCode(canvas, value) {
  const qr = qrcode(0, 'M');
  qr.addData(value);
  qr.make();

  const moduleCount = qr.getModuleCount();
  const quietZone = 4;
  const cellSize = 4;
  const size = (moduleCount + quietZone * 2) * cellSize;
  const context = canvas.getContext('2d');

  if (!context) {
    throw new Error('Canvas rendering is unavailable.');
  }

  canvas.width = size;
  canvas.height = size;
  context.fillStyle = '#fff';
  context.fillRect(0, 0, size, size);
  context.fillStyle = '#000';

  for (let row = 0; row < moduleCount; row += 1) {
    for (let column = 0; column < moduleCount; column += 1) {
      if (qr.isDark(row, column)) {
        context.fillRect(
          (column + quietZone) * cellSize,
          (row + quietZone) * cellSize,
          cellSize,
          cellSize
        );
      }
    }
  }
}

function setupCodes(user) {
  const earnButtons = document.querySelectorAll('.earn_btn');
  const codeBox = document.getElementById('codeBox');
  const codeLabel = document.getElementById('codeLabel');
  const codeValue = document.getElementById('codeValue');
  const codeTimer = document.getElementById('codeTimer');
  const copyBtn = document.getElementById('copyCode');
  const newBtn = document.getElementById('newCode');
  const recyclingQr = document.getElementById('recyclingQr');
  const qrNote = document.getElementById('qrNote');

  let currentAction = null;
  let expiresAt = 0;
  let timerId = null;
  const issuedCodes = new Set();

  function tick() {
    const left = Math.max(0, Math.round((expiresAt - Date.now()) / 1000));
    if (left === 0) {
      clearInterval(timerId);
      codeBox.classList.add('is-expired');
      codeTimer.textContent = 'Code expired. Generate a new one.';
      copyBtn.disabled = true;
      recyclingQr.hidden = true;
      return;
    }
    const mm = String(Math.floor(left / 60)).padStart(2, '0');
    const ss = String(left % 60).padStart(2, '0');
    codeTimer.textContent = `Expires in ${mm}:${ss}`;
  }

  function showCode(action) {
    currentAction = action;
    expiresAt = Date.now() + CODE_LIFETIME_SECONDS * 1000;

    let code;
    do {
      code = generateCode();
    } while (issuedCodes.has(code));
    issuedCodes.add(code);

    codeLabel.textContent = `${action} code`;
    codeValue.textContent = code;
    codeBox.hidden = false;
    codeBox.classList.remove('is-expired');
    copyBtn.disabled = false;
    copyBtn.textContent = 'Copy';
    recyclingQr.hidden = true;
    qrNote.hidden = action !== 'Recycling';

    earnButtons.forEach((b) => b.classList.toggle('is-active', b.dataset.action === action));

    clearInterval(timerId);
    timerId = setInterval(tick, 1000);
    tick();

    if (action === 'Recycling') {
      try {
        const payload = JSON.stringify({
          version: 1,
          app: 'eKaizen',
          action: 'recycling',
          accountId: user.id,
          code,
          expiresAt: new Date(expiresAt).toISOString(),
        });
        renderQrCode(recyclingQr, payload);
        recyclingQr.hidden = false;
      } catch (error) {
        codeTimer.textContent = 'Could not generate the QR code. Use HTTPS or localhost and try again.';
        console.error('Could not generate the recycling QR code.', error);
      }
    }
  }

  earnButtons.forEach((button) => {
    button.addEventListener('click', () => showCode(button.dataset.action));
  });

  newBtn.addEventListener('click', () => {
    if (currentAction) showCode(currentAction);
  });

  copyBtn.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(codeValue.textContent);
      copyBtn.textContent = 'Copied!';
    } catch {
      copyBtn.textContent = 'Copy failed';
    }
    setTimeout(() => { copyBtn.textContent = 'Copy'; }, 1500);
  });
}