// Temporary front-end session. A real one must come from the backend.
const Session = {
  KEY: 'ekaizen_session',
  start(data) {
    sessionStorage.setItem(this.KEY, JSON.stringify(data));
  },
  get() {
    try {
      return JSON.parse(sessionStorage.getItem(this.KEY));
    } catch {
      return null;
    }
  },
  end() {
    sessionStorage.removeItem(this.KEY);
  },
};