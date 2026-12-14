const ORG_TYPE_LABELS = {
  MUNICIPIO: 'Municipality',
  EMPRESA_RECICLAJE: 'Recycling company',
  INSTITUCION_FINANCIERA: 'Financial institution',
  EMPRESA_TRANSPORTE: 'Transport company',
  COMERCIO: 'Business / shop',
  ONG_UNIVERSIDAD: 'NGO / university',
};

const ACTIVITY_LABELS = {
  recycling: 'Recycling',
  public_transport: 'Public transport',
  campaign: 'Campaign',
};

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
let organization = null;
let scannerStream = null;
let scannerFrame = null;

function setMessage(element, message, isError = false) {
  element.textContent = message;
  element.classList.toggle('is-error', isError);
}

function createElement(tag, className, text) {
  const element = document.createElement(tag);
  element.className = className;
  element.textContent = text;
  return element;
}

async function callRpc(name, args = {}) {
  const { data, error } = await db.rpc(name, args);
  if (error) throw error;
  return data;
}

function formatDate(value) {
  return new Intl.DateTimeFormat(undefined, { dateStyle: 'medium' }).format(new Date(value));
}

function setActiveTab(tabButton) {
  document.querySelectorAll('[data-org-tab]').forEach((button) => {
    const active = button === tabButton;
    button.classList.toggle('is-active', active);
    button.setAttribute('aria-selected', String(active));
    document.getElementById(button.dataset.orgTab).hidden = !active;
  });
}

function setupTabs() {
  document.querySelectorAll('[data-org-tab]').forEach((button) => {
    if (!button.hidden) button.addEventListener('click', () => setActiveTab(button));
  });
}

function setupPermissions() {
  const role = organization.role;
  const isManager = ['owner', 'admin', 'operator'].includes(role);
  const canManageStaff = ['owner', 'admin'].includes(role);
  const canVerify = organization.allowedActivities.length > 0 && isManager;
  const isTransport = organization.type === 'EMPRESA_TRANSPORTE';
  const canManageTransport = isTransport && isManager;
  const isFinancialInstitution = organization.type === 'INSTITUCION_FINANCIERA';
  const canManageApi = role === 'owner';

  document.getElementById('verifyTab').hidden = !canVerify;
  document.getElementById('orgVerification').hidden = !canVerify;
  document.getElementById('staffTab').hidden = !canManageStaff;
  document.getElementById('orgStaff').hidden = !canManageStaff;
  document.getElementById('staffInviteForm').hidden = !canManageStaff;
  document.getElementById('staffAdminOption').hidden = role !== 'owner';
  document.getElementById('campaignForm').hidden = !isManager;
  document.getElementById('rewardForm').hidden = !isManager;
  document.getElementById('profileForm').hidden = !canManageStaff;
  document.getElementById('transportTab').hidden = !canManageTransport;
  document.getElementById('orgTransport').hidden = !canManageTransport;
  document.getElementById('financeTab').hidden = !isFinancialInstitution || !isManager;
  document.getElementById('orgFinance').hidden = !isFinancialInstitution || !isManager;
  document.getElementById('institutionTopupForm').hidden = !isFinancialInstitution || !isManager;
  document.getElementById('apiTab').hidden = !canManageApi;
  document.getElementById('orgApi').hidden = !canManageApi;
  const isRecyclingOrganization = organization.type === 'EMPRESA_RECICLAJE';
  const recyclingDetails = document.getElementById('recyclingDetails');
  recyclingDetails.hidden = !isRecyclingOrganization;
  recyclingDetails.querySelectorAll('input').forEach((input) => {
    input.disabled = !isRecyclingOrganization;
  });

  if (!canVerify) {
    document.getElementById('verifyTab').setAttribute('aria-hidden', 'true');
  }
}

function renderImpact(impact) {
  document.getElementById('verifiedActivities').textContent =
    Number(impact.verifiedActivities).toLocaleString();
  document.getElementById('pointsAwarded').textContent =
    Number(impact.pointsAwarded).toLocaleString();

  const breakdown = document.getElementById('impactBreakdown');
  breakdown.replaceChildren();
  if (!impact.byActivity.length) {
    const row = document.createElement('tr');
    const cell = document.createElement('td');
    cell.colSpan = 3;
    cell.textContent = 'No verified activities yet.';
    row.append(cell);
    breakdown.append(row);
    return;
  }

  impact.byActivity.forEach((item) => {
    const row = document.createElement('tr');
    [ACTIVITY_LABELS[item.activity] || item.activity, item.count, item.points].forEach((value) => {
      const cell = document.createElement('td');
      cell.textContent = Number.isFinite(Number(value)) && typeof value !== 'string'
        ? Number(value).toLocaleString()
        : String(value);
      row.append(cell);
    });
    breakdown.append(row);
  });
}

function renderCampaigns(campaigns) {
  const list = document.getElementById('campaignList');
  list.replaceChildren();
  document.getElementById('activeCampaignCount').textContent =
    campaigns.filter((campaign) => campaign.status === 'active').length.toLocaleString();

  if (!campaigns.length) {
    list.append(createElement('p', 'org_item_meta', 'No campaigns have been created yet.'));
    return;
  }

  campaigns.forEach((campaign) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    const main = document.createElement('div');
    main.className = 'org_item_main';
    main.append(
      createElement('h4', 'org_item_title', campaign.title),
      createElement(
        'p',
        'org_item_meta',
        `${campaign.status} · ${formatDate(campaign.starts_at)} – ${formatDate(campaign.ends_at)}`
      ),
      createElement('p', 'org_item_meta', campaign.description || 'No description')
    );
    item.append(main);

    if (['owner', 'admin', 'operator'].includes(organization.role)) {
      const actions = document.createElement('div');
      actions.className = 'org_item_actions';
      const edit = createElement('button', 'btn_ghost btn_small', 'Edit');
      edit.type = 'button';
      edit.addEventListener('click', () => editCampaign(campaign));
      const remove = createElement('button', 'btn_ghost btn_small', 'Delete');
      remove.type = 'button';
      remove.addEventListener('click', () => deleteCampaign(campaign));
      actions.append(edit, remove);
      item.append(actions);
    }

    list.append(item);
  });
}

function renderRewards(rewards) {
  const list = document.getElementById('rewardList');
  list.replaceChildren();
  document.getElementById('activeRewardCount').textContent =
    rewards.filter((reward) => reward.is_active).length.toLocaleString();

  if (!rewards.length) {
    list.append(createElement('p', 'org_item_meta', 'No rewards have been created yet.'));
    return;
  }

  rewards.forEach((reward) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    const main = document.createElement('div');
    main.className = 'org_item_main';
    main.append(
      createElement('h4', 'org_item_title', reward.name),
      createElement(
        'p',
        'org_item_meta',
        `${Number(reward.point_cost).toLocaleString()} EcoPoints · ${reward.is_active ? 'Available' : 'Hidden'}`
      ),
      createElement('p', 'org_item_meta', reward.description || 'No description')
    );
    item.append(main);

    if (['owner', 'admin', 'operator'].includes(organization.role)) {
      const actions = document.createElement('div');
      actions.className = 'org_item_actions';
      const edit = createElement('button', 'btn_ghost btn_small', 'Edit');
      edit.type = 'button';
      edit.addEventListener('click', () => editReward(reward));
      const remove = createElement('button', 'btn_ghost btn_small', 'Delete');
      remove.type = 'button';
      remove.addEventListener('click', () => deleteReward(reward));
      actions.append(edit, remove);
      item.append(actions);
    }

    list.append(item);
  });
}

function renderStaff(members) {
  const list = document.getElementById('staffList');
  list.replaceChildren();
  members.forEach((member) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    const main = document.createElement('div');
    main.className = 'org_item_main';
    main.append(
      createElement('h4', 'org_item_title', member.email),
      createElement('p', 'org_item_meta', `${member.role} · ${member.member_status}`)
    );
    item.append(main);

    if (member.role !== 'owner') {
      const actions = document.createElement('div');
      actions.className = 'org_item_actions';
      const roleSelect = document.createElement('select');
      roleSelect.className = 'login_input org_member_role';
      const roles = organization.role === 'owner'
        ? ['admin', 'operator', 'analyst']
        : ['operator', 'analyst'];
      roles.forEach((role) => {
        const option = document.createElement('option');
        option.value = role;
        option.textContent = role;
        roleSelect.append(option);
      });
      roleSelect.value = roles.includes(member.role) ? member.role : roles[0];
      const save = createElement('button', 'btn_ghost btn_small', 'Save role');
      save.type = 'button';
      save.addEventListener('click', () => updateMemberRole(member.member_id, roleSelect.value));
      const remove = createElement('button', 'btn_ghost btn_small', 'Remove');
      remove.type = 'button';
      remove.addEventListener('click', () => removeMember(member));
      actions.append(roleSelect, save, remove);
      item.append(actions);
    }

    list.append(item);
  });

  if (!members.length) {
    list.append(createElement('p', 'org_item_meta', 'No staff have been invited yet.'));
  }
}

function populateProfile() {
  document.getElementById('orgDisplayName').textContent = organization.name;
  document.getElementById('orgWelcomeName').textContent = organization.name;
  document.getElementById('orgDisplayType').textContent = ORG_TYPE_LABELS[organization.type] || organization.type;
  document.getElementById('orgRoleBadge').textContent = organization.role;
  document.getElementById('profileName').value = organization.name;
  document.getElementById('profileEmail').value = organization.contactEmail;
  document.getElementById('profileType').textContent = ORG_TYPE_LABELS[organization.type] || organization.type;
}

async function refreshDashboard() {
  const [impact, campaigns, rewards] = await Promise.all([
    callRpc('obtener_impacto_organizacion'),
    callRpc('listar_campanas_organizacion'),
    callRpc('listar_recompensas_organizacion'),
  ]);
  renderImpact(impact);
  renderCampaigns(campaigns);
  renderRewards(rewards);

  if (['owner', 'admin'].includes(organization.role)) {
    renderStaff(await callRpc('listar_miembros_organizacion'));
  }
}

function setupProfileForm() {
  document.getElementById('profileForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const message = document.getElementById('profileMessage');
    try {
      await callRpc('actualizar_perfil_organizacion', {
        p_name: form.elements.name.value.trim(),
        p_contact_email: form.elements.contact_email.value.trim(),
      });
      organization.name = form.elements.name.value.trim();
      organization.contactEmail = form.elements.contact_email.value.trim();
      populateProfile();
      setMessage(message, 'Organization profile saved.');
    } catch (error) {
      setMessage(message, error.message || 'Could not save the organization profile.', true);
    }
  });
}

function toLocalDateTime(value) {
  const date = new Date(value);
  date.setMinutes(date.getMinutes() - date.getTimezoneOffset());
  return date.toISOString().slice(0, 16);
}

function editCampaign(campaign) {
  const form = document.getElementById('campaignForm');
  form.elements.campaign_id.value = campaign.campaign_id;
  form.elements.title.value = campaign.title;
  form.elements.description.value = campaign.description;
  form.elements.starts_at.value = toLocalDateTime(campaign.starts_at);
  form.elements.ends_at.value = toLocalDateTime(campaign.ends_at);
  form.elements.status.value = campaign.status;
  document.getElementById('cancelCampaignEdit').hidden = false;
  setActiveTab(document.querySelector('[data-org-tab="orgCampaigns"]'));
  form.elements.title.focus();
}

function resetCampaignForm() {
  document.getElementById('campaignForm').reset();
  document.getElementById('campaignForm').elements.campaign_id.value = '';
  document.getElementById('cancelCampaignEdit').hidden = true;
}

async function deleteCampaign(campaign) {
  if (!window.confirm(`Delete "${campaign.title}"?`)) return;
  try {
    await callRpc('eliminar_campana', { p_campaign_id: campaign.campaign_id });
    await refreshDashboard();
  } catch (error) {
    setMessage(document.getElementById('campaignMessage'), error.message || 'Could not delete the campaign.', true);
  }
}

function setupCampaignForm() {
  const form = document.getElementById('campaignForm');
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const message = document.getElementById('campaignMessage');
    try {
      await callRpc('guardar_campana', {
        p_campaign_id: form.elements.campaign_id.value || null,
        p_title: form.elements.title.value.trim(),
        p_description: form.elements.description.value.trim(),
        p_starts_at: new Date(form.elements.starts_at.value).toISOString(),
        p_ends_at: new Date(form.elements.ends_at.value).toISOString(),
        p_status: form.elements.status.value,
      });
      resetCampaignForm();
      setMessage(message, 'Campaign saved.');
      await refreshDashboard();
    } catch (error) {
      setMessage(message, error.message || 'Could not save the campaign.', true);
    }
  });
  document.getElementById('cancelCampaignEdit').addEventListener('click', resetCampaignForm);
}

function editReward(reward) {
  const form = document.getElementById('rewardForm');
  form.elements.reward_id.value = reward.reward_id;
  form.elements.name.value = reward.name;
  form.elements.description.value = reward.description;
  form.elements.point_cost.value = reward.point_cost;
  form.elements.is_active.checked = reward.is_active;
  document.getElementById('cancelRewardEdit').hidden = false;
  setActiveTab(document.querySelector('[data-org-tab="orgRewards"]'));
  form.elements.name.focus();
}

function resetRewardForm() {
  document.getElementById('rewardForm').reset();
  document.getElementById('rewardForm').elements.reward_id.value = '';
  document.getElementById('cancelRewardEdit').hidden = true;
}

async function deleteReward(reward) {
  if (!window.confirm(`Delete "${reward.name}"?`)) return;
  try {
    await callRpc('eliminar_recompensa', { p_reward_id: reward.reward_id });
    await refreshDashboard();
  } catch (error) {
    setMessage(document.getElementById('rewardMessage'), error.message || 'Could not delete the reward.', true);
  }
}

function setupRewardForm() {
  const form = document.getElementById('rewardForm');
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const message = document.getElementById('rewardMessage');
    try {
      await callRpc('guardar_recompensa', {
        p_reward_id: form.elements.reward_id.value || null,
        p_name: form.elements.name.value.trim(),
        p_description: form.elements.description.value.trim(),
        p_point_cost: Number(form.elements.point_cost.value),
        p_is_active: form.elements.is_active.checked,
      });
      resetRewardForm();
      setMessage(message, 'Reward saved.');
      await refreshDashboard();
    } catch (error) {
      setMessage(message, error.message || 'Could not save the reward.', true);
    }
  });
  document.getElementById('cancelRewardEdit').addEventListener('click', resetRewardForm);
}

async function updateMemberRole(memberId, role) {
  try {
    await callRpc('actualizar_rol_miembro', { p_member_id: memberId, p_role: role });
    setMessage(document.getElementById('staffMessage'), 'Staff role updated.');
    renderStaff(await callRpc('listar_miembros_organizacion'));
  } catch (error) {
    setMessage(document.getElementById('staffMessage'), error.message || 'Could not update the staff role.', true);
  }
}

async function removeMember(member) {
  if (!window.confirm(`Remove ${member.email} from this organization?`)) return;
  try {
    await callRpc('eliminar_miembro_organizacion', { p_member_id: member.member_id });
    setMessage(document.getElementById('staffMessage'), 'Staff access removed.');
    renderStaff(await callRpc('listar_miembros_organizacion'));
  } catch (error) {
    setMessage(document.getElementById('staffMessage'), error.message || 'Could not remove staff access.', true);
  }
}

function setupStaffForm() {
  const form = document.getElementById('staffInviteForm');
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const email = form.elements.email.value.trim();
    const role = form.elements.role.value;
    const message = document.getElementById('staffMessage');

    try {
      await callRpc('invitar_miembro_organizacion', { p_email: email, p_role: role });
      const { error } = await db.auth.signInWithOtp({
        email,
        options: {
          emailRedirectTo: new URL('organization-dashboard.html', location.href).href,
        },
      });
      form.reset();
      if (error) {
        setMessage(message, `Invite saved, but the sign-in email could not be sent: ${error.message}`, true);
      } else {
        setMessage(message, `Invitation sent to ${email}.`);
      }
      renderStaff(await callRpc('listar_miembros_organizacion'));
    } catch (error) {
      setMessage(message, error.message || 'Could not invite staff.', true);
    }
  });
}

function codeFromInput(value) {
  const trimmed = value.trim();
  let token = trimmed;
  let kind = 'activity';

  if (trimmed.startsWith('{')) {
    const payload = JSON.parse(trimmed);
    if (!payload || typeof payload !== 'object'
        || payload.app !== 'eKaizen' || payload.version !== 1) {
      throw new Error('This QR code is not an eKaizen code.');
    }
    if (payload.kind === 'reward_redemption') {
      kind = 'reward';
    } else if (payload.kind == null && payload.action) {
      kind = 'activity';
    } else {
      throw new Error('This QR code is not a supported eKaizen code.');
    }
    token = payload.code;
  } else if (/^RDM-/i.test(token)) {
    kind = 'reward';
    token = token.replace(/^RDM-/i, '');
  } else {
    token = token.replace(/^KZN-/i, '');
  }

  token = String(token);
  if (!UUID_RE.test(token)) {
    throw new Error('Enter a valid activity/reward code or scan an eKaizen QR.');
  }
  return { kind, token };
}

async function verifyCode(value) {
  const message = document.getElementById('verifyMessage');
  const submit = document.getElementById('verifySubmit');
  let code;
  try {
    code = codeFromInput(value);
  } catch (error) {
    setMessage(message, error.message, true);
    return;
  }

  submit.disabled = true;
  try {
    const functionName = code.kind === 'reward'
      ? 'verificar_canje'
      : 'verify_activity_code';
    const args = code.kind === 'reward'
      ? { p_code: code.token }
      : {
          p_code: code.token,
          p_weight: Number(document.getElementById('recyclingWeight').value),
          p_material: document.getElementById('recyclingMaterial').value.trim() || 'varios',
          p_pieces: document.getElementById('recyclingPieces').value === ''
            ? null
            : Number(document.getElementById('recyclingPieces').value),
        };
    const result = await callRpc(functionName, args);
    const confirmation = code.kind === 'reward'
      ? `${result.rewardName} redemption completed. The reward code is now used.`
      : `${ACTIVITY_LABELS[result.activity] || result.activity} verified. ${Number(result.pointsAwarded).toLocaleString()} EcoPoints awarded.`;
    setMessage(message, confirmation);
    document.getElementById('verifyCode').value = '';
    try {
      await refreshDashboard();
    } catch (refreshError) {
      console.error('Verification succeeded, but dashboard data could not refresh.', refreshError);
      setMessage(message, `${confirmation} Dashboard data could not refresh; reload the page to update it.`, true);
    }
  } catch (error) {
    setMessage(message, error.message || 'Could not verify this activity code.', true);
  } finally {
    submit.disabled = false;
  }
}

function stopScanner() {
  if (scannerFrame !== null) cancelAnimationFrame(scannerFrame);
  scannerFrame = null;
  scannerStream?.getTracks().forEach((track) => track.stop());
  scannerStream = null;
  const video = document.getElementById('verifyVideo');
  video.pause();
  video.srcObject = null;
  video.hidden = true;
  document.getElementById('startScanner').hidden = false;
  document.getElementById('stopScanner').hidden = true;
}

async function startScanner() {
  const message = document.getElementById('verifyMessage');
  if (!('BarcodeDetector' in window) || !navigator.mediaDevices?.getUserMedia) {
    setMessage(message, 'Camera QR scanning is not supported here. Enter or paste the code instead.', true);
    return;
  }

  try {
    const detector = new BarcodeDetector({ formats: ['qr_code'] });
    scannerStream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: 'environment' },
      audio: false,
    });
    const video = document.getElementById('verifyVideo');
    video.srcObject = scannerStream;
    video.hidden = false;
    document.getElementById('startScanner').hidden = true;
    document.getElementById('stopScanner').hidden = false;
    await video.play();

    const scan = async () => {
      if (!scannerStream) return;
      try {
        const [result] = await detector.detect(video);
        if (result) {
          const value = result.rawValue;
          stopScanner();
          document.getElementById('verifyCode').value = value;
          await verifyCode(value);
          return;
        }
        scannerFrame = requestAnimationFrame(scan);
      } catch (error) {
        stopScanner();
        setMessage(message, error.message || 'Camera scanning failed. Enter the code manually.', true);
      }
    };
    await scan();
  } catch (error) {
    stopScanner();
    setMessage(message, error.message || 'Could not start the camera. Enter the code manually.', true);
  }
}

function setupVerification() {
  document.getElementById('verifyForm').addEventListener('submit', (event) => {
    event.preventDefault();
    void verifyCode(document.getElementById('verifyCode').value);
  });
  document.getElementById('startScanner').addEventListener('click', () => { void startScanner(); });
  document.getElementById('stopScanner').addEventListener('click', stopScanner);
  window.addEventListener('pagehide', stopScanner);
}

function setupLogout() {
  document.getElementById('orgLogoutBtn').addEventListener('click', async () => {
    const { error } = await db.auth.signOut();
    if (error) {
      console.error('Could not sign out.', error);
      setMessage(document.getElementById('orgDashboardMessage'), 'Could not log out. Please try again.', true);
      return;
    }
    window.location.replace('index.html');
  });
}

function setupTransportDashboard() {
  document.getElementById('tripStartForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const message = document.getElementById('tripMessage');
    try {
      const tripId = await callRpc('iniciar_viaje', {
        p_ecocard_id: form.elements.ecocard_id.value.trim(),
      });
      form.reset();
      document.getElementById('tripId').value = tripId;
      document.getElementById('closeTripId').value = tripId;
      setMessage(message, `Trip started: ${tripId}`);
    } catch (error) {
      setMessage(message, error.message || 'Could not start this trip.', true);
    }
  });

  document.getElementById('tripSegmentForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    try {
      await callRpc('agregar_tramo_viaje', {
        p_viaje_id: form.elements.trip_id.value.trim(),
        p_orden: Number(form.elements.segment_order.value),
        p_ruta: form.elements.route.value.trim(),
      });
      setMessage(document.getElementById('tripMessage'), 'Trip segment added.');
    } catch (error) {
      setMessage(document.getElementById('tripMessage'), error.message || 'Could not add the segment.', true);
    }
  });

  document.getElementById('tripCloseForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    try {
      const result = await callRpc('cerrar_viaje', {
        p_viaje_id: form.elements.trip_id.value.trim(),
      });
      setMessage(
        document.getElementById('tripMessage'),
        `Trip closed. ${Number(result.pointsAwarded).toLocaleString()} EcoPoints awarded.`
      );
      form.reset();
    } catch (error) {
      setMessage(document.getElementById('tripMessage'), error.message || 'Could not close the trip.', true);
    }
  });
}

function setupFinancialInstitutionForm() {
  document.getElementById('institutionTopupForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const message = document.getElementById('institutionTopupMessage');
    try {
      const result = await callRpc('institucion_recargar_usuario', {
        p_email: form.elements.email.value.trim(),
        p_monto: Number(form.elements.amount.value),
        p_metodo_pago: form.elements.method.value,
      });
      form.reset();
      setMessage(message, `Simulated top-up completed. Wallet balance: ${Number(result.balance).toFixed(2)} MXN.`);
    } catch (error) {
      setMessage(message, error.message || 'Could not complete the simulated top-up.', true);
    }
  });
}

async function refreshApiCredentials() {
  const credentials = await callRpc('listar_credenciales_api');
  const list = document.getElementById('apiCredentialList');
  list.replaceChildren();
  if (!credentials.length) {
    list.append(createElement('p', 'org_item_meta', 'No API credentials have been created.'));
    return;
  }
  credentials.forEach((credential) => {
    const item = document.createElement('article');
    item.className = 'org_item';
    item.append(createElement(
      'p',
      'org_item_meta',
      `Created ${formatDate(credential.created_at)} · expires ${formatDate(credential.expires_at)} · ${credential.active ? 'active' : 'revoked'}`
    ));
    if (credential.active) {
      const revoke = createElement('button', 'btn_ghost btn_small', 'Revoke');
      revoke.type = 'button';
      revoke.addEventListener('click', async () => {
        revoke.disabled = true;
        try {
          await callRpc('revocar_credencial_api', { p_credential_id: credential.credential_id });
          await refreshApiCredentials();
        } catch (error) {
          setMessage(document.getElementById('apiMessage'), error.message || 'Could not revoke the API key.', true);
          revoke.disabled = false;
        }
      });
      item.append(revoke);
    }
    list.append(item);
  });
}

function setupApiCredentials() {
  document.getElementById('apiCredentialForm').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const permissions = [];
    if (form.elements.campaigns.checked) permissions.push('campaigns:read');
    if (form.elements.impact.checked) permissions.push('impact:read');
    const expiresAt = new Date(`${form.elements.expires_at.value}T23:59:59`).toISOString();
    const message = document.getElementById('apiMessage');
    try {
      const key = await callRpc('generar_credencial_api', {
        p_permisos: permissions,
        p_expira_en: expiresAt,
      });
      document.getElementById('apiKeyOnce').textContent = key;
      document.getElementById('apiKeyOnce').hidden = false;
      setMessage(message, 'Copy this key now. It cannot be retrieved again.');
      form.reset();
      await refreshApiCredentials();
    } catch (error) {
      setMessage(message, error.message || 'Could not create an API credential.', true);
    }
  });
}

function showFatalError(error) {
  document.body.hidden = false;
  document.getElementById('orgDashboardContent').hidden = true;
  setMessage(
    document.getElementById('orgDashboardMessage'),
    error.message || 'Could not load the organization dashboard. Check the Supabase migration and try again.',
    true
  );
  console.error('Organization dashboard initialization failed.', error);
}

async function loadOrganizationDashboard() {
  const { data: authData, error: authError } = await db.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) {
    window.location.replace('index.html');
    return;
  }

  const { data, error } = await db.rpc('organizacion_contexto');
  if (error) throw error;
  if (!data) {
    window.location.replace('dashboard.html');
    return;
  }

  organization = data;
  populateProfile();
  setupPermissions();
  setupTabs();
  setupProfileForm();
  setupCampaignForm();
  setupRewardForm();
  setupStaffForm();
  setupVerification();
  setupTransportDashboard();
  setupFinancialInstitutionForm();
  if (organization.role === 'owner') {
    setupApiCredentials();
    await refreshApiCredentials();
  }
  setupLogout();
  await refreshDashboard();
  document.getElementById('orgDashboardContent').hidden = false;
  document.body.hidden = false;
}

void loadOrganizationDashboard().catch(showFatalError);
