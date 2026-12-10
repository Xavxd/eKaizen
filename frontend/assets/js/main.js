const prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const behavior = prefersReduced ? 'auto' : 'smooth';

// "Be part of the change" -> slide down to the proposal
document.getElementById('openProposal').addEventListener('click', (e) => {
  e.preventDefault();
  document.getElementById('proposal').scrollIntoView({ behavior, block: 'start' });
});

// "Back to top" -> slide back up
document.getElementById('backToTop').addEventListener('click', () => {
  window.scrollTo({ top: 0, behavior });
});

// Fade/slide each proposal block in as it enters the screen
const blocks = document.querySelectorAll('.proposal_header, .proposal_block');

if ('IntersectionObserver' in window) {
  const observer = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add('is-visible');
        observer.unobserve(entry.target);
      }
    });
  }, { threshold: 0.15 });

  blocks.forEach((block) => {
    block.classList.add('reveal');
    observer.observe(block);
  });
}

// ---------- Login modal ----------
const loginModal = document.getElementById('loginModal');
const loginForm = document.getElementById('loginForm');
const loginMessage = document.getElementById('loginMessage');
const loginEmail = document.getElementById('loginEmail');
const loginPassword = document.getElementById('loginPassword');
const togglePassword = document.getElementById('togglePassword');

document.getElementById('openLogin').addEventListener('click', (e) => {
  e.preventDefault();
  loginModal.showModal();
  loginEmail.focus();
});

document.getElementById('closeLogin').addEventListener('click', () => loginModal.close());

// Click on the dark backdrop closes it (clicks inside the form don't hit the dialog itself)
loginModal.addEventListener('click', (e) => {
  if (e.target === loginModal) loginModal.close();
});

// Reset everything whenever it closes (X, Esc or backdrop)
loginModal.addEventListener('close', () => {
  loginForm.reset();
  loginMessage.textContent = '';
  loginMessage.classList.remove('is-ok');
  loginPassword.type = 'password';
  togglePassword.textContent = 'Show';
});

togglePassword.addEventListener('click', () => {
  const hidden = loginPassword.type === 'password';
  loginPassword.type = hidden ? 'text' : 'password';
  togglePassword.textContent = hidden ? 'Hide' : 'Show';
});

async function getDashboardUrl() {
  const { data, error } = await db.rpc('ekaizen_get_org_context');
  if (error) throw error;
  return data ? 'organization-dashboard.html' : 'dashboard.html';
}

async function routeSignedInUser() {
  const { data, error } = await db.auth.getUser();
  if (error) {
    console.error('Could not check the current sign-in.', error);
    return;
  }
  if (!data.user) return;

  try {
    window.location.replace(await getDashboardUrl());
  } catch (routeError) {
    console.error('Could not select the account dashboard.', routeError);
  }
}

loginForm.addEventListener('submit', async (e) => {
  e.preventDefault();
  loginMessage.classList.remove('is-ok');

  const email = loginEmail.value.trim();
  const password = loginPassword.value;

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    loginMessage.textContent = 'Enter a valid email address.';
    return;
  }
  if (password.length < 8) {
    loginMessage.textContent = 'The password must have at least 8 characters.';
    return;
  }

  const submitButton = loginForm.querySelector('button[type="submit"]');
  submitButton.disabled = true;
  let signedIn = false;

  try {
    const { error } = await db.auth.signInWithPassword({ email, password });
    if (error) {
      loginMessage.textContent = error.message;
      return;
    }

    signedIn = true;
    window.location.replace(await getDashboardUrl());
  } catch (error) {
    console.error('Login request failed.', error);
    loginMessage.textContent = signedIn
      ? 'Signed in, but could not load your dashboard. Apply the Supabase migration and try again.'
      : 'Unable to log in right now. Please try again.';
  } finally {
    submitButton.disabled = false;
  }
});

void routeSignedInUser();

(async () => {
  const { data, error } = await db.rpc('contar_heroes');
  if (error) {
    console.error('Could not load the registered user count.', error);
    return;
  }
  const digits = String(Math.min(Number(data), 9999)).padStart(4, '0');
  ['digit1', 'digit2', 'digit3', 'digit4'].forEach((id, i) => {
    document.getElementById(id).textContent = digits[i];
  });
})();
