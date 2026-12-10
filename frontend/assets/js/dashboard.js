// ---------- Access guard ----------
const session = Session.get();

if (!session || session.type !== 'user') {
  window.location.replace('index.html');
} else {
  document.body.hidden = false;
  initDashboard(session);
}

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
  // textContent (not innerHTML) so a name can never inject HTML
  document.getElementById('navName').textContent = user.name;
  document.getElementById('welcomeName').textContent = user.name;

  document.getElementById('logoutBtn').addEventListener('click', () => {
    Session.end();
    window.location.href = 'index.html';
  });

  document.getElementById('pointsValue').textContent = DEMO_POINTS.toLocaleString('en-US');

  renderRewards(DEMO_POINTS);
  setupCodes();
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
  const bytes = new Uint8Array(8);
  crypto.getRandomValues(bytes);
  const chars = Array.from(bytes, (b) => CODE_ALPHABET[b % CODE_ALPHABET.length]);
  return `KZN-${chars.slice(0, 4).join('')}-${chars.slice(4).join('')}`;
}

function setupCodes() {
  const earnButtons = document.querySelectorAll('.earn_btn');
  const codeBox = document.getElementById('codeBox');
  const codeLabel = document.getElementById('codeLabel');
  const codeValue = document.getElementById('codeValue');
  const codeTimer = document.getElementById('codeTimer');
  const copyBtn = document.getElementById('copyCode');
  const newBtn = document.getElementById('newCode');

  let currentAction = null;
  let expiresAt = 0;
  let timerId = null;

  function tick() {
    const left = Math.max(0, Math.round((expiresAt - Date.now()) / 1000));
    if (left === 0) {
      clearInterval(timerId);
      codeBox.classList.add('is-expired');
      codeTimer.textContent = 'Code expired. Generate a new one.';
      copyBtn.disabled = true;
      return;
    }
    const mm = String(Math.floor(left / 60)).padStart(2, '0');
    const ss = String(left % 60).padStart(2, '0');
    codeTimer.textContent = `Expires in ${mm}:${ss}`;
  }

  function showCode(action) {
    currentAction = action;
    expiresAt = Date.now() + CODE_LIFETIME_SECONDS * 1000;

    // TODO: ask the backend to create this code (tied to the user and action, single use)
    codeLabel.textContent = `${action} code`;
    codeValue.textContent = generateCode();
    codeBox.hidden = false;
    codeBox.classList.remove('is-expired');
    copyBtn.disabled = false;
    copyBtn.textContent = 'Copy';

    earnButtons.forEach((b) => b.classList.toggle('is-active', b.dataset.action === action));

    clearInterval(timerId);
    timerId = setInterval(tick, 1000);
    tick();
  }

  earnButtons.forEach((button) => {
    button.addEventListener('click', () => showCode(button.dataset.action));
  });

  newBtn.addEventListener('click', () => showCode(currentAction));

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