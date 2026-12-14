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

  const { data: organizationContext, error: contextError } =
    await db.rpc('organizacion_contexto');
  if (contextError) {
    console.error('Could not determine the account dashboard.', contextError);
    window.location.replace('index.html');
    return;
  }
  if (organizationContext) {
    window.location.replace('organization-dashboard.html');
    return;
  }

  document.body.hidden = false;
  initDashboard(data.user);
}

void loadDashboard().catch((error) => {
  console.error('Could not load the dashboard.', error);
  window.location.replace('index.html');
});

const ACTIVITY_TYPES = {
  Recycling: 'recycling',
  'Public transport': 'public_transport',
  Campaign: 'campaign',
};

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
    try {
      const { error } = await db.auth.signOut();
      if (error) throw error;
      window.location.replace('index.html');
    } catch (error) {
      console.error('Could not sign out.', error);
      document.getElementById('rewardsStatus').textContent = 'Could not log out. Please try again.';
    }
  });

  setupRewardRedemptions();
  setupWallet();
  void loadMemberData();
  setupCodes(user);
}

async function loadMemberData() {
  const pointsValue = document.getElementById('pointsValue');
  const status = document.getElementById('rewardsStatus');
  try {
    const [
      pointsResult,
      rewardsResult,
      redemptionsResult,
      walletResult,
      cardsResult,
      tripsResult,
      movementsResult,
      institutionsResult,
      pointHistoryResult,
    ] = await Promise.all([
      db.rpc('obtener_mis_puntos'),
      db.rpc('listar_recompensas_disponibles'),
      db.rpc('listar_mis_canjes'),
      db.rpc('puntos_rpc_monedero'),
      db.rpc('listar_mis_ecocards'),
      db.rpc('listar_mis_viajes'),
      db.rpc('listar_mis_movimientos'),
      db.rpc('listar_instituciones_financieras'),
      db.rpc('historial_puntos'),
    ]);
    if (pointsResult.error) throw pointsResult.error;
    if (rewardsResult.error) throw rewardsResult.error;
    if (redemptionsResult.error) throw redemptionsResult.error;
    if (walletResult.error) throw walletResult.error;
    if (cardsResult.error) throw cardsResult.error;
    if (tripsResult.error) throw tripsResult.error;
    if (movementsResult.error) throw movementsResult.error;
    if (institutionsResult.error) throw institutionsResult.error;
    if (pointHistoryResult.error) throw pointHistoryResult.error;

    const points = Number(pointsResult.data) || 0;
    pointsValue.textContent = points.toLocaleString('en-US');
    renderRewards(rewardsResult.data || [], points);
    renderRedemptions(redemptionsResult.data || []);
    document.getElementById('walletValue').textContent =
      `${Number(walletResult.data || 0).toFixed(2)} MXN`;
    renderWalletData({
      cards: cardsResult.data || [],
      trips: tripsResult.data || [],
      movements: movementsResult.data || [],
      institutions: institutionsResult.data || [],
      pointHistory: pointHistoryResult.data || [],
    });
    return true;
  } catch (error) {
    console.error('Could not load points and rewards.', error);
    status.textContent = 'Could not load points or rewards. Please refresh and try again.';
    return false;
  }
}

function renderSimpleHistory(targetId, rows, emptyMessage, formatRow) {
  const list = document.getElementById(targetId);
  list.replaceChildren();
  if (!rows.length) {
    list.append(el('p', 'org_item_meta', emptyMessage));
    return;
  }
  rows.forEach((row) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    item.append(el('p', 'org_item_meta', formatRow(row)));
    list.append(item);
  });
}

function renderWalletData({ cards, trips, movements, institutions, pointHistory }) {
  renderSimpleHistory(
    'ecoCardList',
    cards,
    'No EcoCards have been issued.',
    (card) => `${card.numero_serie} · ${card.estado} · ID ${card.ecocard_id}`
  );
  renderSimpleHistory(
    'tripHistoryList',
    trips,
    'No trips have been recorded.',
    (trip) => `${new Date(trip.inicio).toLocaleString()} · ${trip.fin ? 'closed' : 'in progress'} · ${trip.tramos} segments · ${trip.es_sostenible ? 'sustainable' : 'not rated'} · ${trip.viaje_id}`
  );
  renderSimpleHistory(
    'pointsHistoryList',
    pointHistory,
    'No point transactions yet.',
    (transaction) => `${new Date(transaction.fecha).toLocaleString()} · ${transaction.puntos > 0 ? '+' : ''}${transaction.puntos} pts · ${transaction.tipo} · ${transaction.descripcion}`
  );
  renderSimpleHistory(
    'walletHistoryList',
    movements,
    'No wallet transactions yet.',
    (movement) => `${new Date(movement.fecha).toLocaleString()} · ${Number(movement.monto).toFixed(2)} MXN · ${movement.tipo} · ${movement.detalle}`
  );

  const select = document.getElementById('topupInstitution');
  const selected = select.value;
  select.replaceChildren();
  const placeholder = document.createElement('option');
  placeholder.value = '';
  placeholder.textContent = institutions.length
    ? 'Select an institution'
    : 'No approved financial institutions';
  select.append(placeholder);
  institutions.forEach((institution) => {
    const option = document.createElement('option');
    option.value = institution.institucion_id;
    option.textContent = institution.nombre;
    select.append(option);
  });
  if (institutions.some((institution) => institution.institucion_id === selected)) {
    select.value = selected;
  }
}

function setupWallet() {
  document.getElementById('requestEcoCard').addEventListener('click', async (event) => {
    const button = event.currentTarget;
    button.disabled = true;
    const message = document.getElementById('walletMessage');
    try {
      await db.rpc('solicitar_ecocard').then(({ error }) => {
        if (error) throw error;
      });
      await loadMemberData();
      message.textContent = 'EcoCard issued.';
    } catch (error) {
      console.error('Could not issue EcoCard.', error);
      message.textContent = error.message || 'Could not issue an EcoCard.';
    } finally {
      button.disabled = false;
    }
  });

  document.getElementById('walletTopupForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const message = document.getElementById('walletMessage');
    try {
      const { error } = await db.rpc('recargar_monedero', {
        p_monto: Number(form.elements.amount.value),
        p_institucion_id: form.elements.institution_id.value,
        p_metodo_pago: form.elements.method.value,
        p_referencia_externa: null,
      });
      if (error) throw error;
      form.reset();
      await loadMemberData();
      message.textContent = 'Simulated top-up completed.';
    } catch (error) {
      console.error('Could not top up wallet.', error);
      message.textContent = error.message || 'Could not complete the simulated top-up.';
    }
  });

  document.getElementById('tripPaymentForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const message = document.getElementById('walletMessage');
    try {
      const { error } = await db.rpc('pagar_tramo', {
        p_ecocard_id: form.elements.ecocard_id.value.trim(),
        p_viaje_id: form.elements.trip_id.value.trim(),
        p_tramo_orden: Number(form.elements.segment_order.value),
        p_monto: Number(form.elements.amount.value),
      });
      if (error) throw error;
      form.reset();
      await loadMemberData();
      message.textContent = 'Simulated fare paid.';
    } catch (error) {
      console.error('Could not pay transit fare.', error);
      message.textContent = error.message || 'Could not pay this fare.';
    }
  });
}

function renderRewards(rewards, points) {
  const grid = document.getElementById('rewardsGrid');
  const status = document.getElementById('rewardsStatus');
  grid.replaceChildren();

  if (!rewards.length) {
    status.textContent = 'No partner rewards are available yet.';
    return;
  }
  status.textContent = '';

  rewards.forEach((reward) => {
    const card = document.createElement('article');
    card.className = 'reward_card';

    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'btn_main btn_small reward_btn';

    const cost = Number(reward.point_cost);
    const missing = cost - points;
    if (missing > 0) {
      button.disabled = true;
      button.textContent = `${missing} pts to go`;
    } else {
      button.textContent = `Redeem for ${cost.toLocaleString('en-US')} pts`;
      button.addEventListener('click', () => { void claimReward(reward, button); });
    }

    card.append(
      el('p', 'reward_org', reward.organization_name),
      el('h4', 'reward_name', reward.name),
      el('p', 'reward_category', reward.description || 'Partner reward'),
      el('p', 'reward_cost', `${cost.toLocaleString('en-US')} pts`),
      button
    );
    grid.append(card);
  });
}

function setupRewardRedemptions() {
  document.getElementById('hideRedemptionCode').addEventListener('click', () => {
    document.getElementById('redemptionBox').hidden = true;
  });
  document.getElementById('copyRedemptionCode').addEventListener('click', async () => {
    const button = document.getElementById('copyRedemptionCode');
    try {
      await navigator.clipboard.writeText(document.getElementById('redemptionCode').textContent);
      button.textContent = 'Copied!';
    } catch {
      button.textContent = 'Copy failed';
    }
    setTimeout(() => { button.textContent = 'Copy code'; }, 1500);
  });
}

function openRedemption(redemption) {
  const code = redemption.code || redemption.token;
  if (!code) throw new Error('The server did not return a reward code.');

  const payload = {
    version: 1,
    app: 'eKaizen',
    kind: 'reward_redemption',
    code,
    rewardName: redemption.rewardName || redemption.reward_name,
    organizationName: redemption.organizationName || redemption.organization_name,
    pointsCost: Number(redemption.pointsCost ?? redemption.point_cost),
  };
  document.getElementById('redemptionPartner').textContent =
    `${payload.rewardName} · ${payload.organizationName}`;
  document.getElementById('redemptionCode').textContent = `RDM-${String(code).toUpperCase()}`;
  renderQrCode(document.getElementById('redemptionQr'), JSON.stringify(payload));
  document.getElementById('redemptionBox').hidden = false;
}

function renderRedemptions(redemptions) {
  const list = document.getElementById('redemptionsList');
  list.replaceChildren();
  if (!redemptions.length) {
    list.append(el('p', 'org_item_meta', 'You have not claimed any rewards yet.'));
    return;
  }

  redemptions.forEach((redemption) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    const main = document.createElement('div');
    main.className = 'org_item_main';
    const statusLabel = {
      issued: 'Ready to use',
      redeemed: 'Redeemed',
      cancelled: 'Cancelled · points refunded',
    }[redemption.status] || redemption.status;
    main.append(
      el('h5', 'org_item_title', redemption.reward_name),
      el(
        'p',
        'org_item_meta',
        `${redemption.organization_name} · ${Number(redemption.point_cost).toLocaleString('en-US')} pts · ${statusLabel}`
      ),
      el('p', 'org_item_meta', `Claimed ${new Date(redemption.issued_at).toLocaleString()}`)
    );
    item.append(main);

    if (redemption.status === 'issued') {
      const actions = document.createElement('div');
      actions.className = 'org_item_actions';
      const showCode = el('button', 'btn_ghost btn_small', 'Show code');
      showCode.type = 'button';
      showCode.addEventListener('click', () => {
        try {
          openRedemption(redemption);
          document.getElementById('redemptionBox').scrollIntoView({ behavior: 'smooth', block: 'center' });
        } catch (error) {
          document.getElementById('rewardsStatus').textContent =
            error.message || 'Could not display the reward code.';
        }
      });
      const cancel = el('button', 'btn_ghost btn_small', 'Cancel and refund');
      cancel.type = 'button';
      cancel.addEventListener('click', () => { void cancelRedemption(redemption, cancel); });
      actions.append(showCode, cancel);
      item.append(actions);
    }
    list.append(item);
  });
}

async function cancelRedemption(redemption, button) {
  if (!window.confirm(
    `Cancel "${redemption.reward_name}"? The unused code will stop working and ` +
    `${Number(redemption.point_cost).toLocaleString('en-US')} EcoPoints will be refunded.`
  )) return;

  button.disabled = true;
  const status = document.getElementById('rewardsStatus');
  try {
    const { data, error } = await db.rpc('cancelar_canje', {
      p_redemption_id: redemption.redemption_id,
    });
    if (error) throw error;
    if (data?.pointsRemaining === undefined) {
      throw new Error('The server returned an invalid cancellation result.');
    }

    document.getElementById('pointsValue').textContent =
      Number(data.pointsRemaining).toLocaleString('en-US');
    const refreshed = await loadMemberData();
    status.textContent = `Reward cancelled. ${Number(redemption.point_cost).toLocaleString('en-US')} EcoPoints refunded.`;
    if (!refreshed) status.textContent += ' Your history may be stale; refresh the page.';
    document.getElementById('redemptionBox').hidden = true;
  } catch (error) {
    console.error('Could not cancel reward redemption.', error);
    status.textContent = error.message || 'Could not cancel this reward. Please try again.';
    button.disabled = false;
  }
}

async function claimReward(reward, button) {
  if (!window.confirm(
    `Redeem "${reward.name}" for ${Number(reward.point_cost).toLocaleString('en-US')} EcoPoints? ` +
    'Points will be deducted now. The partner must scan the code to complete redemption.'
  )) return;

  const status = document.getElementById('rewardsStatus');
  button.disabled = true;
  status.textContent = 'Claiming reward...';
  let redemption;
  try {
    const { data, error } = await db.rpc('reclamar_recompensa', { p_reward_id: reward.reward_id });
    if (error) throw error;
    if (!data?.code || data.pointsRemaining === undefined) {
      throw new Error('The server returned an invalid reward redemption.');
    }
    redemption = data;
  } catch (error) {
    console.error('Could not claim reward.', error);
    status.textContent = error.message || 'Could not claim this reward. Please try again.';
    button.disabled = false;
    return;
  }

  document.getElementById('pointsValue').textContent =
    Number(redemption.pointsRemaining).toLocaleString('en-US');
  let codeDisplayed = true;
  try {
    openRedemption(redemption);
  } catch (error) {
    console.error('The reward was claimed but its code could not be displayed.', error);
    codeDisplayed = false;
  }
  const refreshed = await loadMemberData();
  status.textContent = codeDisplayed
    ? 'Reward claimed. Show the code to the partner to complete redemption.'
    : 'Reward claimed, but the code could not be displayed. Open My redemptions to try again.';
  if (!refreshed) status.textContent += ' Your balance and history may be stale; refresh the page.';
  button.disabled = false;
}

// ---------- Temporary codes ----------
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
  const activityQr = document.getElementById('activityQr');
  const qrNote = document.getElementById('qrNote');

  let currentAction = null;
  let expiresAt = 0;
  let timerId = null;
  let requestSequence = 0;

  function tick() {
    const left = Math.max(0, Math.ceil((expiresAt - Date.now()) / 1000));
    if (left === 0) {
      clearInterval(timerId);
      codeBox.classList.add('is-expired');
      codeTimer.textContent = 'Code expired. Generate a new one.';
      copyBtn.disabled = true;
      activityQr.hidden = true;
      return;
    }
    const mm = String(Math.floor(left / 60)).padStart(2, '0');
    const ss = String(left % 60).padStart(2, '0');
    codeTimer.textContent = `Expires in ${mm}:${ss}`;
  }

  async function showCode(action) {
    const activityType = ACTIVITY_TYPES[action];
    if (!activityType) return;

    const requestId = ++requestSequence;
    currentAction = action;
    codeLabel.textContent = `${action} code`;
    codeValue.textContent = '';
    codeBox.hidden = false;
    codeBox.classList.remove('is-expired');
    copyBtn.disabled = true;
    copyBtn.textContent = 'Copy';
    newBtn.disabled = true;
    activityQr.hidden = true;
    qrNote.hidden = false;
    codeTimer.textContent = 'Requesting a one-time code...';

    earnButtons.forEach((b) => b.classList.toggle('is-active', b.dataset.action === action));
    earnButtons.forEach((button) => { button.disabled = true; });

    clearInterval(timerId);
    timerId = null;

    try {
      const { data, error } = await db.rpc('emitir_codigo_actividad', {
        p_activity_type: activityType,
      });
      if (error) throw error;
      if (requestId !== requestSequence) return;
      if (!data?.code || !data.expiresAt || data.accountId !== user.id) {
        throw new Error('The server returned an invalid activity code.');
      }

      expiresAt = new Date(data.expiresAt).getTime();
      if (!Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
        throw new Error('The activity code has already expired.');
      }
      codeValue.textContent = `KZN-${String(data.code).toUpperCase()}`;
      renderQrCode(activityQr, JSON.stringify(data));
      activityQr.hidden = false;
      copyBtn.disabled = false;
      timerId = setInterval(tick, 1000);
      tick();
    } catch (error) {
      if (requestId !== requestSequence) return;
      codeTimer.textContent = error.message || 'Could not create an activity code.';
      console.error('Could not create an activity code.', error);
    } finally {
      if (requestId === requestSequence) {
        earnButtons.forEach((button) => { button.disabled = false; });
        newBtn.disabled = false;
      }
    }
  }

  earnButtons.forEach((button) => {
    button.addEventListener('click', () => { void showCode(button.dataset.action); });
  });

  newBtn.addEventListener('click', () => {
    if (currentAction) void showCode(currentAction);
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