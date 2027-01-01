// Minimal bridge: V produces the HTML, this page displays it and sends events back.
// It preserves what V does not know about: focus, scrolling, filters.
const root = document.getElementById('root');
const toast = document.getElementById('toast');
const confirmBox = document.getElementById('confirm');
const running = new Set();
let lastCall = 0;
let toastTimer = 0;
let lastIndex = 0; // its position, in case it disappears
let lastItem = ''; // row the arrow keys start from, even once the message is closed
const tasks = new Set();

// Events without any user action: they must not disturb the user.
const background = new Set(['refresh', 'auto_sync', 'mail_changed']);
const syncInterval = 5 * 60 * 1000;

const byId = (id) => document.getElementById(id);

// A secret only leaves when saving; V never sends it back.
function payload(event) {
  const fields = {};
  for (const el of root.querySelectorAll('[name]:not(:disabled)')) {
    fields[el.name] = el.type === 'checkbox' ? (el.checked ? '1' : '') : el.value;
  }
  const password = byId('account_password');
  const saving = ['btn_save_account', 'btn_sign_in'].includes(event) && password;
  return JSON.stringify({ event, fields, password: saving ? password.value : '' });
}

// The page is loaded once, in English; V sends the texts of the current language.
let texts = {};
const tr = (text) => texts[text] ?? text;

function applyLanguage() {
  const { lang, texts: source } = root.querySelector('.shell').dataset;
  if (lang === document.documentElement.lang) return;
  document.documentElement.lang = lang;
  texts = JSON.parse(source);
  for (const el of document.querySelectorAll('[data-tr]')) el.textContent = tr(el.dataset.tr);
  for (const el of document.querySelectorAll('[data-tr-label]')) el.setAttribute('aria-label', tr(el.dataset.trLabel));
}

function notify(kind, text) {
  toast.textContent = text;
  toast.dataset.kind = kind;
  toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { toast.hidden = true; }, kind === 'error' ? 9000 : 4000);
}

function showError(err) {
  console.error(err);
  notify('error', String(err && err.message ? err.message : err));
}

// fold ignores accents and case.
const fold = (s) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

function applyFilter(input) {
  const list = byId(input.dataset.filter);
  if (!list) return;
  const words = fold(input.value).split(/\s+/).filter(Boolean);
  let visible = 0;
  for (const item of list.querySelectorAll('.item')) {
    const text = fold(item.textContent);
    item.hidden = !words.every((w) => text.includes(w));
    if (!item.hidden) visible++;
  }
  list.querySelector('.no-match').hidden = visible > 0;
  const everywhere = list.querySelector('[data-find]');
  if (everywhere) {
    const text = input.value.trim();
    everywhere.hidden = !text;
    everywhere.dataset.event = `find_${text}`;
    everywhere.querySelector('span').textContent = tr('Search for "{0}" in all folders').replace('{0}', () => text);
  }
}

function syncAllDay() {
  const box = byId('event_all_day');
  if (!box) return;
  for (const id of ['event_start_time', 'event_end_time']) byId(id).closest('.field').hidden = box.checked;
}

function display(html, isLatest, quiet) {
  const next = new DOMParser().parseFromString(html, 'text/html').body;
  const notice = next.querySelector('#notice');
  if (notice) {
    notice.remove();
    notify(notice.dataset.kind, notice.textContent);
  }
  if (next.querySelector('.shell[data-sync]')) runTask('mail.sync');
  if (next.querySelector('.shell[data-calendars]')) runTask('calendar.sync');
  if (next.querySelector('.shell[data-online]')) runTask('calendar.save');
  if (next.querySelector('.shell[data-mark]')) runTask('mail.mark_read');
  if (next.querySelector('.shell[data-move]')) runTask('mail.move');
  if (next.querySelector('.shell[data-download]')) runTask('mail.download');
  if (next.querySelector('.shell[data-layout]')) runTask('mail.html');
  if (next.querySelector('.shell[data-signin]')) runTask('account.sign_in');
  if (next.querySelector('.shell[data-remote]')) runTask('mail.search');
  if (!isLatest) return; // a more recent response takes priority

  // While the user is typing, only the sidebar is updated.
  if (quiet && document.activeElement?.closest('main [name]')) {
    root.querySelector('.rail').replaceWith(next.querySelector('.rail'));
    return;
  }

  const active = document.activeElement;
  const focused = active && root.contains(active) ? active.id : '';
  const caret = focused && 'selectionStart' in active ? [active.selectionStart, active.selectionEnd] : null;
  const scrolls = [...root.querySelectorAll('[data-scroll]')].map((el) => [el.id, el.scrollTop]);
  const kept = [...root.querySelectorAll('[data-keep]')].map((el) => [el.id, el.value]);
  const known = new Set([...root.querySelectorAll('[data-autofocus]')].map((el) => el.id));

  const openMenus = quiet ? [...root.querySelectorAll('.menu[open]')].map((el) => el.id) : [];
  const wasReading = root.querySelector('.reader');

  if (!quiet) {
    hideSender();
    hideSuggestions();
  }
  replacePage(next);
  applyLanguage();
  showLayout();

  for (const [id, value] of kept) if (byId(id)) byId(id).value = value;
  root.querySelectorAll('[data-filter]').forEach(applyFilter);
  syncAllDay();
  for (const [id, top] of scrolls) if (byId(id)) byId(id).scrollTop = top;

  for (const id of openMenus) if (byId(id)) byId(id).open = true;
  const current = root.querySelector('.list .item[aria-current]');
  if (current) {
    lastItem = current.id;
    lastIndex = visibleItems().indexOf(current);
  }
  // The reader shrinks the list: the chosen row must stay visible.
  if (current && !wasReading) current.scrollIntoView({ block: 'nearest' });

  // A form that has just opened takes the focus, otherwise it does not move.
  const opened = root.querySelector('[data-autofocus]:not(:disabled)');
  if (opened && !known.has(opened.id)) {
    opened.focus();
    // Cursor at the start of a reply, at the end of a field: nothing is selected.
    const at = opened.tagName === 'TEXTAREA' ? 0 : opened.value.length;
    opened.setSelectionRange(at, at);
  } else if (focused && byId(focused)) {
    byId(focused).focus({ preventScroll: true });
    if (caret && caret[0] !== null) byId(focused).setSelectionRange(...caret);
  }
  placeTour();
  byId('tour_main')?.focus({ preventScroll: true });
}

// Guided tour: the frame surrounds the described area, and the bubble goes where it
// fits without hiding it.
function placeTour() {
  const tour = byId('tour');
  if (!tour) return;
  const spot = byId('tour_spot');
  const bubble = byId('tour_bubble');
  const target = tour.dataset.target && root.querySelector(tour.dataset.target);
  spot.hidden = !target;
  tour.classList.toggle('dim', !target);
  const { innerWidth: width, innerHeight: height } = window;
  const { offsetWidth: w, offsetHeight: h } = bubble;
  let place = { left: (width - w) / 2, top: (height - h) / 2 };
  if (target) {
    target.scrollIntoView({ block: 'nearest' });
    const box = target.getBoundingClientRect();
    const left = Math.max(3, box.left - 4);
    const top = Math.max(3, box.top - 4);
    const right = Math.min(width - 3, box.right + 4);
    const bottom = Math.min(height - 3, box.bottom + 4);
    Object.assign(spot.style, { left: `${left}px`, top: `${top}px`, width: `${right - left}px`, height: `${bottom - top}px` });
    const places = [
      { left, top: bottom + 12 },
      { left, top: top - h - 12 },
      { left: right + 12, top },
      { left: left - w - 12, top },
    ];
    const x = (p) => Math.min(width - w - 12, Math.max(12, p.left));
    // In the sidebar, the bubble goes beside: below, it would hide the buttons.
    if (target.closest('.rail')) places.unshift({ left: right + 12, top: Math.max(12, Math.min(top, height - h - 12)) });
    const fits = (p) => p.top >= 12 && p.top + h <= height - 12 && (p.top >= bottom || p.top + h <= top || (p.left >= right && p.left + w <= width - 12) || (p.left >= 12 && p.left + w <= left));
    const found = places.find(fits);
    if (found) place = { left: x(found), top: found.top };
  }
  Object.assign(bubble.style, { left: `${place.left}px`, top: `${place.top}px` });
}
window.addEventListener('resize', placeTour);

// A frame moved within the page loses its content: if the same message stays open,
// everything around it is replaced.
function replacePage(next) {
  let kept = byId('mail_layout');
  let fresh = next.querySelector('#mail_layout');
  if (!kept || !fresh || kept.dataset.message !== fresh.dataset.message || kept.dataset.images !== fresh.dataset.images) {
    root.replaceChildren(...next.childNodes);
    return;
  }
  while (kept !== root) {
    const parent = kept.parentNode;
    const siblings = [...fresh.parentNode.childNodes];
    const place = siblings.indexOf(fresh);
    for (const el of [...parent.childNodes]) if (el !== kept) el.remove();
    kept.before(...siblings.slice(0, place));
    kept.after(...siblings.slice(place + 1));
    kept = parent;
    fresh = fresh.parentNode;
    if (kept !== root) {
      for (const { name } of [...kept.attributes]) if (!fresh.hasAttribute(name)) kept.removeAttribute(name);
      for (const { name, value } of [...fresh.attributes]) if (kept.getAttribute(name) !== value) kept.setAttribute(name, value);
    }
  }
}

// The message layout is written into a frame without scripts: V has already sanitized
// it, and its policy allows no requests.
async function showLayout() {
  const frame = byId('mail_layout');
  if (!frame) return;
  const notice = byId('blocked_images');
  if (frame.dataset.blocked && notice) notice.hidden = frame.dataset.blocked === '0';
  if (frame.dataset.blocked) return;
  frame.dataset.blocked = '0';
  try {
    const { html, blocked } = JSON.parse(await window.__vulpi__.invoke('mail.layout', frame.dataset.message));
    if (!frame.isConnected) return;
    frame.dataset.blocked = String(blocked);
    if (byId('blocked_images')) byId('blocked_images').hidden = blocked === 0;
    const page = frame.contentDocument;
    page.open();
    page.write(html);
    page.close();
    fitLayout(frame);
  } catch (err) {
    if (frame.isConnected) showError(err);
  }
}

// The frame takes the height of the message: it is the reader that scrolls.
function fitLayout(frame) {
  let changes = 0;
  const fit = () => {
    const page = frame.contentDocument?.body;
    if (!page) return;
    const height = Math.min(30000, Math.ceil(Math.max(page.scrollHeight, page.offsetHeight)) + 1);
    // A message whose height depends on the frame's would grow forever.
    if (Math.abs(height - frame.offsetHeight) > 1 && changes++ < 200) frame.style.height = `${height}px`;
  };
  fit();
  new ResizeObserver(fit).observe(frame.contentDocument.body);
}

// Keys typed in the frame do not reach this page: it takes the focus back.
window.addEventListener('blur', () => setTimeout(() => {
  if (document.activeElement?.id !== 'mail_layout') return;
  document.activeElement.blur();
  window.focus();
}));
document.addEventListener('copy', (e) => {
  const selected = byId('mail_layout')?.contentWindow.getSelection().toString();
  if (!selected || document.getSelection().toString()) return;
  e.clipboardData.setData('text/plain', selected);
  e.preventDefault();
});

// One background task at a time per command; the next rendering restarts the queue.
async function runTask(command, then = 'refresh') {
  if (tasks.has(command)) return;
  tasks.add(command);
  try {
    await window.__vulpi__.invoke(command, '');
  } catch (err) {
    showError(err);
    return;
  } finally {
    tasks.delete(command);
  }
  await send(then);
}

// The current message is saved shortly after each pause in typing.
const draftDelay = 600;
let draftTimer = 0;
let savingDraft = Promise.resolve();

function saveDraft() {
  savingDraft = window.__vulpi__.invoke('draft.save', payload('')).catch(showError);
}

async function send(event) {
  // The input is sent again after the choice: the whole screen is then updated.
  if (event === 'btn_attach') {
    await runTask('mail.attach', 'files_attached');
    return;
  }
  const quiet = background.has(event);
  if (running.has(event) && !quiet) return;
  running.add(event);
  if (!quiet && toast.dataset.kind === 'error') toast.hidden = true; // the user has reacted
  // A late save would bring back a deleted or sent draft.
  clearTimeout(draftTimer);
  await savingDraft;
  const id = ++lastCall;
  try {
    display(await window.__vulpi__.invoke('ui.event', payload(event)), id === lastCall, quiet);
  } catch (err) {
    showError(err);
  } finally {
    running.delete(event);
  }
  if (event === 'btn_send_mail') {
    // Without a pending message, this command does nothing.
    try {
      await window.__vulpi__.invoke('mail.send', '');
      await send('refresh');
    } catch (err) {
      showError(err);
    }
  }
}

function trigger(el) {
  if (!el || el.disabled) return;
  if (!el.dataset.confirm) {
    send(el.dataset.event);
    return;
  }
  byId('confirm_text').textContent = el.dataset.confirm;
  confirmBox.returnValue = '';
  confirmBox.onclose = () => { if (confirmBox.returnValue === 'yes') send(el.dataset.event); };
  confirmBox.showModal();
}

root.addEventListener('click', (e) => trigger(e.target instanceof Element ? e.target.closest('[data-event]') : null));
document.addEventListener('pointerdown', (e) => {
  for (const menu of root.querySelectorAll('.menu[open]')) if (!menu.contains(e.target)) menu.open = false;
});
// A menu opened low in the window scrolls instead of overflowing it.
root.addEventListener('toggle', (e) => {
  const popup = e.target.open && e.target.querySelector('.popup');
  if (popup) popup.style.maxHeight = `min(60vh, ${window.innerHeight - popup.getBoundingClientRect().top - 8}px)`;
}, true);

// Hovering over a sender opens a bubble that adds them to the contacts. It goes
// beside the name: below, it would get in the way of the mouse moving down the list.
const senderBubble = byId('sender');
let senderTimer = 0;

function hideSender() {
  clearTimeout(senderTimer);
  senderBubble.hidden = true;
}

function showSender(name) {
  if (!name.isConnected || confirmBox.open) return;
  const known = 'known' in name.dataset;
  byId('sender_name').textContent = name.textContent;
  byId('sender_name').hidden = name.textContent === name.dataset.sender;
  byId('sender_address').textContent = name.dataset.sender;
  byId('sender_add').hidden = known;
  byId('sender_known').hidden = !known;
  byId('sender_add').dataset.event = `add_sender_${name.closest('.item').id.slice('email_'.length)}`;
  senderBubble.hidden = false;
  const box = name.getBoundingClientRect();
  const { offsetWidth: w, offsetHeight: h } = senderBubble;
  senderBubble.style.left = `${Math.min(box.right, window.innerWidth - w - 8)}px`;
  senderBubble.style.top = `${Math.max(8, Math.min((box.top + box.bottom - h) / 2, window.innerHeight - h - 8))}px`;
}

document.addEventListener('mouseover', (e) => {
  clearTimeout(senderTimer);
  if (senderBubble.contains(e.target)) return;
  const name = e.target instanceof Element ? e.target.closest('[data-sender]') : null;
  // The delay keeps it from flickering when the mouse crosses the list.
  senderTimer = name ? setTimeout(showSender, 350, name) : setTimeout(hideSender, 200);
});
document.documentElement.addEventListener('mouseleave', hideSender);
byId('sender_add').addEventListener('click', (e) => {
  hideSender();
  trigger(e.currentTarget);
});
for (const type of ['scroll', 'keydown', 'resize']) window.addEventListener(type, hideSender, true);

// Typing a recipient suggests the matching contacts.
const recipientFields = ['compose_to', 'compose_cc', 'compose_bcc'];
const suggestions = byId('suggestions');
let people = [];
let matches = [];
let chosen = -1;

const isRecipient = (el) => el instanceof Element && recipientFields.includes(el.id);

function hideSuggestions() {
  suggestions.hidden = true;
  matches = [];
  const input = document.activeElement;
  if (isRecipient(input)) {
    input.setAttribute('aria-expanded', 'false');
    input.removeAttribute('aria-activedescendant');
  }
}

// currentPart delimits the address the cursor is in; a comma between quotes is part
// of the name.
function currentPart({ value, selectionStart }) {
  let start = 0;
  let end = value.length;
  let quoted = false;
  for (let i = 0; i < value.length; i++) {
    if (value[i] === '\\' && quoted) i++;
    else if (value[i] === '"') quoted = !quoted;
    else if (value[i] === ',' && !quoted) {
      if (i >= selectionStart) {
        end = i;
        break;
      }
      start = i + 1;
    }
  }
  return { start, end };
}

function choose(index) {
  chosen = index;
  [...suggestions.children].forEach((el, i) => el.setAttribute('aria-selected', i === index));
  const input = document.activeElement;
  if (index >= 0) input.setAttribute('aria-activedescendant', `suggestion_${index}`);
  else input.removeAttribute('aria-activedescendant');
}

function suggest(input) {
  const { start, end } = currentPart(input);
  const typed = fold(input.value.slice(start, input.selectionStart).trim());
  const others = fold(`${input.value.slice(0, start)} ${input.value.slice(end)}`).split(/[\s,<>]+/);
  const words = typed.split(/\s+/);
  matches = !typed ? [] : people.filter(({ name, address }) => {
    const parts = fold(`${name} ${address}`).split(/[\s@._'’-]+/);
    return !others.includes(fold(address))
      && (fold(address).startsWith(typed) || fold(name).startsWith(typed) || words.every((w) => parts.some((p) => p.startsWith(w))));
  }).slice(0, 6);
  if (!matches.length) {
    hideSuggestions();
    return;
  }
  suggestions.replaceChildren(...matches.map(({ name, address }, i) => {
    const row = document.createElement('div');
    row.id = `suggestion_${i}`;
    row.setAttribute('role', 'option');
    for (const [tag, text] of [['strong', name], ['span', address]]) {
      if (!text) continue;
      const el = document.createElement(tag);
      el.textContent = text;
      row.append(el);
    }
    return row;
  }));
  const box = input.getBoundingClientRect();
  suggestions.style.left = `${box.left}px`;
  suggestions.style.top = `${box.bottom + 3}px`;
  suggestions.hidden = false;
  input.setAttribute('role', 'combobox');
  input.setAttribute('aria-controls', 'suggestions');
  input.setAttribute('aria-expanded', 'true');
  // An address that is already complete must not be replaced by Tab or Enter.
  choose(/@[^@\s]+\.[^@\s]+$/.test(typed) ? -1 : 0);
}

function accept({ name, address }) {
  const input = document.activeElement;
  if (!isRecipient(input)) return;
  const { start, end } = currentPart(input);
  const plain = /^[\p{L}\p{M}\p{N} '’-]+$/u.test(name);
  const label = plain ? name : `"${name.replace(/["\\]/g, '\\$&')}"`;
  const before = input.value.slice(0, start).trimEnd();
  const after = input.value.slice(end).replace(/^[\s,]+/, '');
  const head = `${before}${before ? ' ' : ''}${name ? `${label} <${address}>` : address}, `;
  input.value = head + after;
  input.setSelectionRange(head.length, head.length);
  hideSuggestions();
  // The draft is saved as after a keystroke.
  input.dispatchEvent(new Event('input', { bubbles: true }));
}

root.addEventListener('focusin', async (e) => {
  if (!isRecipient(e.target)) return;
  try {
    people = JSON.parse(await window.__vulpi__.invoke('contacts.addresses', ''));
  } catch (err) {
    console.error(err); // typing still works without suggestions
  }
});
root.addEventListener('focusout', hideSuggestions);
root.addEventListener('input', (e) => { if (isRecipient(e.target)) suggest(e.target); });
// Before the page shortcuts: Escape only closes the list.
root.addEventListener('keydown', (e) => {
  if (suggestions.hidden || !isRecipient(e.target) || e.isComposing || e.ctrlKey || e.altKey || e.metaKey) return;
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (step) choose(chosen < 0 ? (step > 0 ? 0 : matches.length - 1) : (chosen + step + matches.length) % matches.length);
  else if (e.key === 'Escape') hideSuggestions();
  else if ((e.key === 'Enter' || (e.key === 'Tab' && !e.shiftKey)) && chosen >= 0) accept(matches[chosen]);
  else return;
  e.preventDefault();
  e.stopPropagation();
});
// The field keeps the focus during the click.
suggestions.addEventListener('mousedown', (e) => e.preventDefault());
suggestions.addEventListener('click', (e) => {
  const index = [...suggestions.children].indexOf(e.target.closest('[role=option]'));
  if (index >= 0) accept(matches[index]);
});
suggestions.addEventListener('mouseover', (e) => {
  const index = [...suggestions.children].indexOf(e.target.closest('[role=option]'));
  if (index >= 0) choose(index);
});
window.addEventListener('resize', hideSuggestions);
root.addEventListener('scroll', hideSuggestions, true);

// An empty search field leads back to the folder.
async function search(text) {
  await send(`find_${text.trim()}`);
  byId('mail_search')?.focus();
}

// Height of the reader, as a percentage of the page; kept from one session to the
// next.
let readerSize = 58;
try { readerSize = Number(localStorage.getItem('reader')) || readerSize; } catch { /* storage unavailable */ }

function resizeReader(size) {
  readerSize = Math.min(80, Math.max(25, size));
  document.documentElement.style.setProperty('--reader', `${readerSize}%`);
}

function saveReader() {
  try { localStorage.setItem('reader', readerSize); } catch { /* storage unavailable */ }
}
resizeReader(readerSize);

root.addEventListener('pointerdown', (e) => {
  if (e.target.id !== 'splitter') return;
  e.preventDefault();
  const move = (m) => {
    const page = root.querySelector('.mail')?.getBoundingClientRect();
    if (page) resizeReader(((page.bottom - m.clientY) / page.height) * 100);
  };
  const stop = () => {
    document.removeEventListener('pointermove', move);
    saveReader();
  };
  document.addEventListener('pointermove', move);
  document.addEventListener('pointerup', stop, { once: true });
});
toast.addEventListener('click', () => { toast.hidden = true; });

root.addEventListener('input', (e) => {
  if (e.target.dataset.filter) applyFilter(e.target);
  if ((e.target.name || '').startsWith('compose_')) {
    clearTimeout(draftTimer);
    draftTimer = setTimeout(saveDraft, draftDelay);
  }
});

root.addEventListener('change', (e) => {
  const { id, value } = e.target;
  if (id === 'event_all_day') syncAllDay();
  if (id === 'compose_from') send('sender_changed'); // the signature changes too
  if (id === 'event_start_date' && byId('event_end_date').value < value) byId('event_end_date').value = value;
  const ports = { account_security: ['465', '587'], account_imap_security: ['993', '143'] }[id];
  if (ports) {
    const port = byId(id.replace('security', 'port'));
    if (ports.includes(port.value)) port.value = ports[value === 'starttls' ? 1 : 0];
  }
});

const visibleItems = () => [...root.querySelectorAll('.list .item:not([hidden])')];

function moveInList(step) {
  const items = visibleItems();
  if (!items.length) return;
  let index = items.findIndex((el) => el.hasAttribute('aria-current'));
  if (index < 0) index = items.findIndex((el) => el.id === lastItem);
  // Message deleted: the next one has taken its place.
  if (index < 0 && lastItem && !byId(lastItem)) index = step > 0 ? lastIndex - 1 : lastIndex;
  const next = items[index < 0 ? 0 : Math.min(items.length - 1, Math.max(0, index + step))];
  next.focus();
  next.scrollIntoView({ block: 'nearest' });
  trigger(next);
}

document.addEventListener('keydown', (e) => {
  if (confirmBox.open || e.isComposing) return;
  if (byId('tour')) {
    // Tab, Enter and Space keep their usual role on the buttons.
    if (e.key === 'F5') e.preventDefault();
    if (e.key === 'Escape') send('tour_end');
    else if (e.key === 'ArrowRight') trigger(root.querySelector('[data-tour=next]'));
    else if (e.key === 'ArrowLeft') trigger(root.querySelector('[data-tour=back]'));
    return;
  }
  const typing = e.target instanceof Element ? e.target.closest('input:not([type=checkbox]), textarea, select') : null;
  const menu = root.querySelector('.menu[open]');
  if (e.key === 'Escape' && menu) {
    menu.open = false;
    return;
  }
  if (e.key === 'Escape') {
    if (e.target.dataset.filter) {
      e.target.value = '';
      applyFilter(e.target);
      e.target.blur();
    } else if ('search' in e.target.dataset) {
      send('btn_close_search');
    } else {
      trigger(root.querySelector('[data-cancel]'));
    }
    return;
  }
  if (e.key === 'F5') {
    e.preventDefault();
    send('btn_sync');
    return;
  }
  if (e.key === 'Enter' && e.ctrlKey) {
    e.preventDefault();
    trigger(root.querySelector('[data-submit]'));
    return;
  }
  if (e.ctrlKey || e.altKey || e.metaKey) return;
  if (e.target.id === 'splitter' && ['ArrowUp', 'ArrowDown'].includes(e.key)) {
    e.preventDefault();
    resizeReader(readerSize + (e.key === 'ArrowUp' ? 4 : -4));
    saveReader();
    return;
  }
  // In a filter, the arrow keys go straight to the results.
  const inFilter = typing && (e.target.dataset.filter || 'search' in e.target.dataset);
  const isMail = inFilter && (e.target.dataset.filter === 'mail_items' || 'search' in e.target.dataset);
  if (e.key === 'Enter' && isMail) {
    e.preventDefault();
    if (e.target.value.trim() || 'search' in e.target.dataset) search(e.target.value);
    return;
  }
  if ((e.key === 'ArrowDown' || e.key === 'ArrowUp') && (!typing || inFilter)) {
    e.preventDefault();
    moveInList(e.key === 'ArrowDown' ? 1 : -1);
    return;
  }
  if (typing) return;
  const views = { 1: 'nav_mail', 2: 'nav_calendar', 3: 'nav_contacts', 4: 'nav_settings' };
  const key = e.key.toLowerCase();
  if (views[key]) send(views[key]);
  else if (key === 'n') { e.preventDefault(); send('btn_compose'); }
  else if (key === 'r') { e.preventDefault(); trigger(root.querySelector('[data-event=btn_reply]')); }
  else if (key === 'a') { e.preventDefault(); trigger(root.querySelector('[data-event=btn_reply_all]')); }
  else if (key === 'f') { e.preventDefault(); trigger(root.querySelector('[data-event=btn_forward]')); }
  else if (key === 'delete') { e.preventDefault(); trigger(root.querySelector('[data-event=btn_delete_mail]')); }
  else if (key === '/') { e.preventDefault(); root.querySelector('[data-filter], [data-search]')?.focus(); }
});

// Announcements from V: a server reports a message, or a notification is opened.
window.__vulpi__.listen?.('mail:changed', () => send('mail_changed'));
window.__vulpi__.listen?.('mail:write', (link) => send(link));
window.__vulpi__.listen?.('mail:open', (id) => send(`show_mail_${id}`));

send('auto_sync');
setInterval(() => send('auto_sync'), syncInterval);
