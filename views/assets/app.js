// Pont minimal : V produit le HTML, cette page l'affiche et renvoie les clics.
const root = document.getElementById('root');

async function call(command, payload) {
  try {
    root.innerHTML = await window.__vulpi__.invoke(command, payload);
  } catch (err) {
    console.error(command, err);
    const status = document.getElementById('status_text');
    const message = 'Erreur : ' + (err && err.message ? err.message : err);
    if (status) status.textContent = message;
    else root.textContent = message;
  }
}

root.addEventListener('click', (e) => {
  const target = e.target.closest('[data-event]');
  if (target) call('ui.event', target.dataset.event);
});

call('ui.render', '');
