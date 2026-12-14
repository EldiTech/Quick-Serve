// The download page: fills in the app file's details (version, size, date,
// checksum) from downloads/app.json, and says so plainly if the file is missing.
// The button is a plain link to the file, so it works even if this never runs.
// Loads no Firebase and never the owner login.
import { readInfo } from './lib/download-info.js';
import { setUpBar, setUpReveals } from './lib/page-motion.js';

const $ = (id) => document.getElementById(id);

function fill(id, text) {
  if (!text) return;
  $(id).hidden = false;
  $(id).querySelector('dd').textContent = text;
}

/** The details file, if it is there and complete. */
async function loadInfo() {
  try {
    const res = await fetch('downloads/app.json', { cache: 'no-store' });
    return res.ok ? readInfo(await res.json()) : null;
  } catch {
    return null;
  }
}

/** Whether the app file itself is there (answered without downloading it). */
async function fileIsThere(file) {
  try {
    return (await fetch(`downloads/${file}`, { method: 'HEAD', cache: 'no-store' })).ok;
  } catch {
    return false;
  }
}

/** One line for the phone the person is on, when it isn't an Android phone. */
function deviceNote() {
  const ua = navigator.userAgent;
  if (/Android/i.test(ua)) return '';
  if (/iPhone|iPad|iPod/i.test(ua)) return "QuickServe's app is for Android phones for now. You can still create your account here.";
  return 'On a computer? Open this page on your Android phone, or download here and send the file to your phone.';
}

async function show() {
  const note = deviceNote();
  if (note) { $('dl-device').textContent = note; $('dl-device').hidden = false; }

  const info = await loadInfo();
  if (info && !(await fileIsThere(info.file))) {
    $('dl-button').hidden = true;
    $('dl-status').hidden = false;
    return;
  }
  if (!info) {
    // No details to show: only say the file is missing if it really is.
    if (!(await fileIsThere('QuickServe.apk'))) {
      $('dl-button').hidden = true;
      $('dl-status').hidden = false;
    }
    return;
  }

  $('dl-button').href = `downloads/${info.file}`;
  fill('fact-version', info.version);
  fill('fact-size', info.size);
  fill('fact-date', info.date);
  if (info.minAndroid) $('fact-android').textContent = `Android ${info.minAndroid} or newer`;
  $('dl-meta').textContent = [`Version ${info.version}`, info.size, info.minAndroid && `Android ${info.minAndroid}+`].filter(Boolean).join(' · ');
  $('dl-meta').hidden = false;
  if (info.sha256) {
    $('verify-hash').textContent = info.sha256;
    $('verify').hidden = false;
  }
}

setUpReveals();
setUpBar();
show();
