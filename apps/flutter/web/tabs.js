// N-25: the web app is active in one tab at a time, so two tabs never save over each other's
// data. A tab holds the "atlas-todo-active" Web Lock while it runs; another tab waits, and its
// "Use here" asks the active one (over a BroadcastChannel) to save and step aside: that tab saves,
// lets go of the lock and reloads, coming back as the waiting one.
(() => {
  const NAME = 'atlas-todo-active';
  const channel = 'BroadcastChannel' in self ? new BroadcastChannel('atlas-todo-tabs') : null;
  let release = null;
  let onHandOver = null;
  const hold = () => new Promise((resolve) => { release = resolve; });

  self.atlasTabs = {
    // True once this tab holds the lock; false when another tab does. A browser without Web
    // Locks has every tab active, as before.
    tryAcquire() {
      if (!navigator.locks) return Promise.resolve(true);
      return new Promise((resolve) => {
        navigator.locks.request(NAME, { ifAvailable: true }, (lock) => {
          if (!lock) { resolve(false); return undefined; }
          resolve(true);
          return hold();
        }).catch(() => resolve(true));
      });
    },
    // Asks the active tab to step aside; resolves once this tab holds the lock.
    takeOver() {
      if (!navigator.locks) return Promise.resolve();
      return new Promise((resolve) => {
        navigator.locks.request(NAME, () => { resolve(); return hold(); });
        if (channel) channel.postMessage('hand-over');
      });
    },
    // What the active tab does before it steps aside (save); returns a promise.
    onHandOver(callback) { onHandOver = callback; },
  };

  if (channel) {
    channel.addEventListener('message', async (event) => {
      if (event.data !== 'hand-over' || !release) return;
      try {
        if (onHandOver) await onHandOver();
      } finally {
        const done = release;
        release = null;
        done();
        location.reload();
      }
    });
  }
})();
