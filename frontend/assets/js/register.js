// ---------- Tabs ----------
const tabUser = document.getElementById('tabUser');
const tabOrg = document.getElementById('tabOrg');
const formUser = document.getElementById('formUser');
const formOrg = document.getElementById('formOrg');

function showTab(which) {
  const isUser = which === 'user';
  tabUser.classList.toggle('is-active', isUser);
  tabOrg.classList.toggle('is-active', !isUser);
  tabUser.setAttribute('aria-selected', String(isUser));
  tabOrg.setAttribute('aria-selected', String(!isUser));
  formUser.hidden = !isUser;
  formOrg.hidden = isUser;
}

tabUser.addEventListener('click', () => showTab('user'));
tabOrg.addEventListener('click', () => showTab('org'));

// ---------- Helpers ----------
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function setMessage(el, text, ok = false) {
  el.textContent = text;
  el.classList.toggle('is-ok', ok);
}

// Names: letters (with accents), spaces, apostrophes, dots and hyphens only
const NAME_NOT_ALLOWED = /[^\p{L}\p{M}' .-]/gu;
const NAME_RE = /^[\p{L}\p{M}][\p{L}\p{M}' .-]*$/u;

// Numbers and symbols are removed as the user types or pastes
['regNombre', 'regApellidos'].forEach((id) => {
  const input = document.getElementById(id);
  input.addEventListener('input', () => {
    const clean = input.value.replace(NAME_NOT_ALLOWED, '');
    if (clean !== input.value) input.value = clean;
  });
});

// ---------- Person form ----------
const userMessage = document.getElementById('userMessage');
const regPassword = document.getElementById('regPassword');
const regConfirm = document.getElementById('regConfirm');

document.getElementById('toggleRegPassword').addEventListener('click', (e) => {
  const hidden = regPassword.type === 'password';
  regPassword.type = regConfirm.type = hidden ? 'text' : 'password';
  e.currentTarget.textContent = hidden ? 'Hide' : 'Show';
});

formUser.addEventListener('submit', async (e) => {
  e.preventDefault();
  const f = formUser.elements;

  if (!NAME_RE.test(f.nombre.value.trim()) || !NAME_RE.test(f.apellidos.value.trim())) {
    return setMessage(userMessage, 'Names can only contain letters (no numbers or symbols).');
  }
  if (!EMAIL_RE.test(f.email.value.trim())) {
    return setMessage(userMessage, 'Enter a valid email address.');
  }
  if (f.password.value.length < 8) {
    return setMessage(userMessage, 'The password must have at least 8 characters.');
  }
  if (f.password.value !== f.confirm.value) {
    return setMessage(userMessage, 'The passwords do not match.');
  }
  if (!f.terms.checked) {
    return setMessage(userMessage, 'You must accept the terms to continue.');
  }

  const submitButton = formUser.querySelector('button[type="submit"]');
  submitButton.disabled = true;

  try {
    const { error } = await db.auth.signUp({
      email: f.email.value.trim(),
      password: f.password.value,
      options: {
        data: {
          nombre: f.nombre.value.trim(),
          apellidos: f.apellidos.value.trim(),
          telefono: f.telefono.value.trim(),
        },
        emailRedirectTo: new URL('index.html', location.href).href,
      },
    });

    if (error) {
      setMessage(userMessage, error.message);
      return;
    }

    formUser.reset();
    setMessage(userMessage, 'Account created. Check your email to confirm it.', true);
  } catch (error) {
    console.error('Account registration failed.', error);
    setMessage(userMessage, 'Unable to create the account right now. Please try again.');
  } finally {
    submitButton.disabled = false;
  }
});

// ---------- Organization form ----------
// Extra fields per type, matching the subtype tables in esquema.sql
const ORG_FIELDS = {
  MUNICIPIO: [
    { name: 'entidad_federativa', label: 'State', required: true },
    { name: 'clave_inegi', label: 'INEGI code' },
  ],
  EMPRESA_RECICLAJE: [
    { name: 'materiales_aceptados', label: 'Accepted materials' },
    { name: 'capacidad_kg', label: 'Capacity (kg)', type: 'number' },
  ],
  INSTITUCION_FINANCIERA: [
    { name: 'clave_regulatoria', label: 'Regulatory key' },
    { name: 'tipo_servicio', label: 'Service type' },
  ],
  EMPRESA_TRANSPORTE: [
    { name: 'modo_transporte', label: 'Transport mode', required: true },
    { name: 'concesion', label: 'Concession' },
  ],
  COMERCIO: [
    { name: 'giro', label: 'Business type' },
    { name: 'rfc', label: 'RFC' },
  ],
  ONG_UNIVERSIDAD: [
    { name: 'tipo_institucion', label: 'Institution type' },
    { name: 'sector', label: 'Sector' },
  ],
};

const orgMessage = document.getElementById('orgMessage');
const orgType = document.getElementById('orgType');
const orgExtra = document.getElementById('orgExtra');

orgType.addEventListener('change', () => {
  orgExtra.replaceChildren();

  (ORG_FIELDS[orgType.value] || []).forEach((field) => {
    const label = document.createElement('label');
    label.className = 'login_label';
    label.htmlFor = `org_${field.name}`;
    label.textContent = field.required ? field.label : `${field.label} (optional)`;

    const input = document.createElement('input');
    input.className = 'login_input';
    input.id = `org_${field.name}`;
    input.name = field.name;
    input.type = field.type || 'text';
    input.required = Boolean(field.required);
    if (input.type === 'number') {
      input.min = '0';
      input.step = '0.01';
    }

    orgExtra.append(label, input);
  });
});

formOrg.addEventListener('submit', async (e) => {
  e.preventDefault();
  const f = formOrg.elements;

  if (!f.nombre.value.trim()) {
    return setMessage(orgMessage, 'Enter the organization name.');
  }
  if (!orgType.value) {
    return setMessage(orgMessage, 'Select the organization type.');
  }
  if (!EMAIL_RE.test(f.email.value.trim())) {
    return setMessage(orgMessage, 'Enter a valid contact email.');
  }

  for (const input of orgExtra.querySelectorAll('input')) {
    if (input.required && !input.value.trim()) {
      return setMessage(orgMessage, 'Complete all the required fields.');
    }
    if (input.type === 'number' && input.value !== '' && Number(input.value) < 0) {
      return setMessage(orgMessage, 'The capacity cannot be negative.');
    }
  }

  const detalles = {};
  orgExtra.querySelectorAll('input').forEach((input) => {
    const v = input.value.trim();
    if (v !== '') detalles[input.name] = input.type === 'number' ? Number(v) : v;
  });

  const btn = formOrg.querySelector('button[type="submit"]');
  btn.disabled = true;

  try {
    const { error } = await db.rpc('ekaizen_submit_organization_request', {
      p_name: f.nombre.value.trim(),
      p_type: orgType.value,
      p_email: f.email.value.trim(),
      p_details: detalles,
    });

    if (error) {
      setMessage(orgMessage, error.message);
      return;
    }

    formOrg.reset();
    orgExtra.replaceChildren();
    setMessage(
      orgMessage,
      'Request sent for review. After approval, sign in with this contact email to access the organization dashboard.',
      true
    );
  } catch (error) {
    console.error('Organization request failed.', error);
    setMessage(orgMessage, 'Unable to send the request right now. Please try again.');
  } finally {
    btn.disabled = false;
  }
});