// The Settings tab: pause new orders, timing (preparation time, days ahead)
// and GCash (QR picture, number, name). Same fields and checks as the app's
// lib/store_side/store_settings.dart; the owner rules allow exactly these.

import {
  collection, doc, getDoc, runTransaction, serverTimestamp, Bytes,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { saveFields } from './save.js';
import {
  gcashNumber, gcashName, wholeIn, formatPhone, fitWithin, smallEnough,
  PREP, LEAD, GCASH_NUMBER, GCASH_NAME, MAX_QR_BYTES, CHOOSE_QR, QR_TOO_BIG,
} from '../lib/owner-settings.js';
import { NOT_SAVED } from '../lib/orders.js';
import { h, show, icon } from '../lib/dom.js';
import { withDeadline } from '../lib/deadline.js';

const MAX_SIDE = 1024;
const NOT_A_PICTURE = "That file isn't a picture. Choose a PNG or JPEG.";
const TIMEOUT_MS = 15_000;

/** The chosen file as a JPEG that fits the rules, or throws a message. */
async function qrPicture(file) {
  let bitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    throw new Error(NOT_A_PICTURE);
  }
  const { w, h: ht } = fitWithin(bitmap.width, bitmap.height, MAX_SIDE);
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = ht;
  const g = canvas.getContext('2d');
  g.fillStyle = '#fff'; // a see-through QR would turn black as a JPEG
  g.fillRect(0, 0, w, ht);
  g.drawImage(bitmap, 0, 0, w, ht);
  bitmap.close?.();
  const bytes = await smallEnough(async (quality) => {
    const blob = await new Promise((r) => canvas.toBlob(r, 'image/jpeg', quality));
    return new Uint8Array(await blob.arrayBuffer());
  }, MAX_QR_BYTES);
  if (!bytes) throw new Error(QR_TOO_BIG);
  return { bytes, w, h: ht };
}

function field(id, label, input, hint) {
  const error = h('p', { class: 'field__error', hidden: true });
  return {
    el: h('div', { class: 'field' }, h('label', { class: 'field__label', for: id }, label), input,
      hint ? h('p', { class: 'field__hint' }, hint) : null, error),
    error(message) {
      error.textContent = message ?? '';
      show(error, !!message);
      if (message) input.setAttribute('aria-invalid', 'true');
      else input.removeAttribute('aria-invalid');
    },
  };
}

function status() {
  const el = h('p', { class: 'settings-card__status', role: 'status' });
  return {
    el,
    set(text, kind = 'ok') {
      el.textContent = text ?? '';
      el.className = `settings-card__status settings-card__status--${kind}`;
    },
  };
}

function card(title, ...children) {
  return h('section', { class: 'settings-card', 'aria-label': title }, h('h2', { class: 'settings-card__title' }, title), ...children);
}

export function mountSettings(el, ctx) {
  const { db, storeId } = ctx;
  const storeRef = doc(db, 'stores', storeId);
  let store = null;
  let stopped = false;

  // ---------------------------------------------------------------- taking orders

  const pause = h('input', { type: 'checkbox', role: 'switch', id: 'set-paused' });
  const pauseStatus = status();
  let pausing = null; // the state just chosen, until the store shows it
  let pauseAttempts = 0; // counts saves tried, so a late answer can tell it's the latest
  pause.addEventListener('change', async () => {
    const on = pause.checked;
    const attempt = ++pauseAttempts;
    pausing = on;
    pauseStatus.set('');
    // Saved after "Not saved": clear the message; the live store sets the switch.
    const late = (ok) => { if (ok && !stopped && attempt === pauseAttempts) pauseStatus.set(''); };
    try {
      await saveFields(db, storeRef, { paused: on }, late);
    } catch {
      pausing = null;
      pause.checked = store?.paused === true;
      pauseStatus.set(NOT_SAVED, 'error');
    }
  });
  const ordersCard = card('Taking orders',
    h('label', { class: 'switch switch--field' }, pause, h('span', {}, 'Pause new orders')),
    h('p', { class: 'field__hint settings-card__hint' }, "Customers can't send new orders while this is on."),
    pauseStatus.el);

  // ---------------------------------------------------------------- timing

  const prepInput = h('input', { class: 'input input--short', id: 'set-prep', inputmode: 'numeric', autocomplete: 'off' });
  const leadInput = h('input', { class: 'input input--short', id: 'set-lead', inputmode: 'numeric', autocomplete: 'off' });
  const prep = field('set-prep', 'Preparation time (minutes)', prepInput);
  const lead = field('set-lead', 'Order ahead (days)', leadInput, '0 means same day only.');
  const timingStatus = status();
  let timingDirty = false;
  let timingAttempts = 0; // saves tried and edits made, so a late answer can tell nothing changed since
  for (const input of [prepInput, leadInput]) {
    input.addEventListener('input', () => { timingAttempts++; timingDirty = true; timingStatus.set(''); prep.error(null); lead.error(null); });
  }
  const timingSave = h('button', { class: 'btn btn--primary', type: 'submit' }, h('span', { class: 'btn__label' }, 'Save'));
  const timingForm = h('form', { novalidate: true }, h('div', { class: 'field-row' }, prep.el, lead.el),
    h('div', { class: 'settings-card__actions' }, timingSave, timingStatus.el));
  timingForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const p = wholeIn(prepInput.value, PREP.min, PREP.max);
    const l = wholeIn(leadInput.value, LEAD.min, LEAD.max);
    prep.error(p === null ? `Enter a whole number from ${PREP.min} to ${PREP.max}` : null);
    lead.error(l === null ? `Enter a whole number from ${LEAD.min} to ${LEAD.max}` : null);
    if (p === null) { prepInput.focus(); return; }
    if (l === null) { leadInput.focus(); return; }
    timingSave.disabled = true;
    timingStatus.set('Saving…', 'info');
    const attempt = ++timingAttempts;
    const late = (ok) => {
      if (!ok || stopped || attempt !== timingAttempts) return;
      timingDirty = false;
      timingStatus.set('Saved');
    };
    try {
      await saveFields(db, storeRef, { prepMinutes: p, leadDays: l }, late);
      // Edited while it saved: keep the edits (the live store mustn't
      // overwrite them) and don't call them saved.
      if (attempt === timingAttempts) {
        timingDirty = false;
        timingStatus.set('Saved');
      }
    } catch {
      timingStatus.set(NOT_SAVED, 'error');
    } finally {
      timingSave.disabled = false;
    }
  });
  const timingCard = card('Timing', timingForm);

  // ---------------------------------------------------------------- GCash

  let chosen = null;      // {bytes, w, h, url} picked, not saved yet
  let shownQrId = null;   // which saved QR the preview shows
  let savedUrl = null;
  const preview = h('div', { class: 'qr-preview' });
  const fileInput = h('input', { type: 'file', accept: 'image/*', id: 'set-qr', class: 'sr-only' });
  const qrError = h('p', { class: 'field__error', hidden: true });
  const qrErr = (m) => { qrError.textContent = m ?? ''; show(qrError, !!m); };
  const numberInput = h('input', { class: 'input', id: 'set-number', type: 'tel', inputmode: 'tel', autocomplete: 'off', placeholder: '0917 123 4567' });
  const nameInput = h('input', { class: 'input', id: 'set-name', autocomplete: 'off', maxlength: 60 });
  const number = field('set-number', 'GCash number', numberInput);
  const name = field('set-name', 'Name on GCash', nameInput);
  const gcashStatus = status();
  let gcashDirty = false;
  let gcashAttempts = 0; // saves tried and edits made, so a late answer can tell nothing changed since
  numberInput.addEventListener('input', () => { gcashAttempts++; gcashDirty = true; number.error(null); gcashStatus.set(''); });
  nameInput.addEventListener('input', () => { gcashAttempts++; gcashDirty = true; name.error(null); gcashStatus.set(''); });

  function drawPreview() {
    const url = chosen?.url ?? savedUrl;
    preview.replaceChildren(url
      ? h('img', { src: url, alt: chosen ? 'The QR picture you chose' : 'Your GCash QR' })
      : h('span', { class: 'qr-preview__none' }, icon('image'), h('span', {}, 'No QR yet')));
  }

  fileInput.addEventListener('change', async () => {
    const file = fileInput.files?.[0];
    fileInput.value = '';
    if (!file) return;
    qrErr(null);
    gcashStatus.set('');
    try {
      const pic = await qrPicture(file);
      if (chosen?.url) URL.revokeObjectURL(chosen.url);
      chosen = { ...pic, url: URL.createObjectURL(new Blob([pic.bytes], { type: 'image/jpeg' })) };
      gcashAttempts++;
      gcashDirty = true;
      drawPreview();
    } catch (err) {
      qrErr(err.message === QR_TOO_BIG ? QR_TOO_BIG : NOT_A_PICTURE);
    }
  });

  async function loadSavedQr(qr) {
    const id = qr && typeof qr.id === 'string' ? qr.id : null;
    if (id === shownQrId) return;
    shownQrId = id;
    if (savedUrl) { URL.revokeObjectURL(savedUrl); savedUrl = null; }
    drawPreview();
    if (!id) return;
    try {
      const snap = await getDoc(doc(db, 'stores', storeId, 'images', id));
      const data = snap.data();
      if (stopped || shownQrId !== id || !data?.data) return;
      savedUrl = URL.createObjectURL(new Blob([data.data.toUint8Array()], { type: data.type || 'image/jpeg' }));
      drawPreview();
    } catch (err) {
      console.error('QR failed to load', err);
    }
  }

  const gcashSave = h('button', { class: 'btn btn--primary', type: 'submit' }, h('span', { class: 'btn__label' }, 'Save'));
  const gcashForm = h('form', { novalidate: true },
    h('div', { class: 'qr-row' }, preview,
      h('div', { class: 'qr-row__pick' },
        fileInput,
        h('label', { class: 'btn btn--secondary', for: 'set-qr' }, icon('image'), h('span', { class: 'btn__label' }, 'Choose QR picture')),
        h('p', { class: 'field__hint' }, 'A screenshot of your GCash QR works best.'),
        qrError)),
    number.el, name.el,
    h('div', { class: 'settings-card__actions' }, gcashSave, gcashStatus.el));
  gcashForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const n = gcashNumber(numberInput.value);
    const nm = gcashName(nameInput.value);
    const hasQr = !!chosen || !!(store?.gcash?.qr?.id);
    number.error(n ? null : GCASH_NUMBER);
    name.error(nm ? null : GCASH_NAME);
    qrErr(hasQr ? null : CHOOSE_QR);
    if (!n) { numberInput.focus(); return; }
    if (!nm) { nameInput.focus(); return; }
    if (!hasQr) return;
    gcashSave.disabled = true;
    gcashStatus.set('Saving…', 'info');
    const pic = chosen;
    const attempt = ++gcashAttempts;
    const saved = () => {
      // The preview keeps showing this picture until the live store loads it.
      if (chosen === pic && pic) { URL.revokeObjectURL(pic.url); chosen = null; }
      // Edited while it saved: keep the edits (the live store mustn't
      // overwrite them) and don't call them saved.
      if (attempt !== gcashAttempts) return;
      gcashDirty = false;
      // As saved. (The store copy here may still be the one from before the
      // save; the live store fills the same values when it arrives.)
      numberInput.value = formatPhone(n);
      nameInput.value = nm;
      gcashStatus.set('GCash details saved');
    };
    // Saved after "Not saved", and nothing changed since: say so. A late
    // refusal (no QR any more, store gone) leaves "Not saved".
    const late = (ok, refusedLate) => {
      if (ok && refusedLate === null && !stopped && attempt === gcashAttempts) saved();
    };
    try {
      const refused = await withDeadline(runTransaction(db, async (tx) => {
        const snap = await tx.get(storeRef);
        if (!snap.exists()) return NOT_SAVED;
        const data = snap.data();
        const currentQr = data.gcash && typeof data.gcash.qr === 'object' && data.gcash.qr ? data.gcash.qr : null;
        let qr;
        if (pic) {
          const picture = doc(collection(db, 'stores', storeId, 'images'));
          const alt = `GCash QR for ${typeof data.name === 'string' ? data.name : 'this store'}`.slice(0, 160);
          tx.set(picture, {
            data: Bytes.fromUint8Array(pic.bytes), type: 'image/jpeg', w: pic.w, h: pic.h, alt, createdAt: serverTimestamp(),
          });
          qr = { id: picture.id, w: pic.w, h: pic.h, alt };
          if (typeof currentQr?.id === 'string' && currentQr.id) tx.delete(doc(db, 'stores', storeId, 'images', currentQr.id));
        } else {
          if (typeof currentQr?.id !== 'string') return CHOOSE_QR;
          qr = currentQr;
        }
        tx.update(storeRef, { gcash: { qr, number: n, name: nm }, updatedAt: serverTimestamp() });
        return null;
      }), TIMEOUT_MS, late);
      if (refused === CHOOSE_QR) { qrErr(CHOOSE_QR); gcashStatus.set(''); return; }
      if (refused) throw new Error(refused);
      saved();
    } catch (err) {
      console.error('GCash not saved', err);
      gcashStatus.set(NOT_SAVED, 'error');
    } finally {
      gcashSave.disabled = false;
    }
  });
  const gcashCard = card('GCash', gcashForm);

  // ---------------------------------------------------------------- live store

  function fill() {
    if (!store) return;
    const paused = store.paused === true;
    if (pausing === null || pausing === paused) { pausing = null; pause.checked = paused; }
    if (!timingDirty) {
      prepInput.value = String(typeof store.prepMinutes === 'number' ? store.prepMinutes : 15);
      leadInput.value = String(typeof store.leadDays === 'number' ? store.leadDays : 0);
    }
    const g = store.gcash && typeof store.gcash === 'object' ? store.gcash : null;
    if (!gcashDirty) {
      numberInput.value = typeof g?.number === 'string' ? formatPhone(g.number) : '';
      nameInput.value = typeof g?.name === 'string' ? g.name : '';
    }
    loadSavedQr(g?.qr);
  }

  el.replaceChildren(h('div', { class: 'settings' }, ordersCard, timingCard, gcashCard));
  drawPreview();
  const offStore = ctx.onStore((s) => { store = s; fill(); });

  return {
    stop() {
      stopped = true;
      offStore();
      if (savedUrl) URL.revokeObjectURL(savedUrl);
      if (chosen?.url) URL.revokeObjectURL(chosen.url);
    },
  };
}
