// The order chime: two short tones made with Web Audio (no sound file).
// Browsers keep sound off until the page has been clicked once; ring() then
// returns false, and the board asks for that click ("Turn on order sound").

let audio = null;

function context() {
  const Ctx = window.AudioContext ?? window.webkitAudioContext;
  if (!Ctx) return null;
  audio ??= new Ctx();
  return audio;
}

/** Tries to let sound play. Resolves true when it can. */
async function resume(ac) {
  if (ac.state === 'running') return true;
  // Without a click, resume() can wait for ever: give it a moment only.
  await Promise.race([ac.resume().catch(() => {}), new Promise((r) => setTimeout(r, 300))]);
  return ac.state === 'running';
}

function tone(ac, frequency, start, length) {
  const osc = ac.createOscillator();
  const gain = ac.createGain();
  osc.type = 'sine';
  osc.frequency.value = frequency;
  gain.gain.setValueAtTime(0.0001, start);
  gain.gain.exponentialRampToValueAtTime(0.35, start + 0.02);
  gain.gain.exponentialRampToValueAtTime(0.0001, start + length);
  osc.connect(gain).connect(ac.destination);
  osc.start(start);
  osc.stop(start + length + 0.05);
}

/** Plays the chime twice ("ding-dong, ding-dong"). False when the browser blocked sound. */
export async function ring() {
  try {
    const ac = context();
    if (!ac || !(await resume(ac))) return false;
    const t = ac.currentTime + 0.02;
    for (const offset of [0, 0.7]) {
      tone(ac, 880, t + offset, 0.3);
      tone(ac, 1318.5, t + offset + 0.22, 0.42);
    }
    return true;
  } catch {
    return false;
  }
}

/** Call from a click: lets later rings play. Plays nothing. True when sound is on. */
export async function allowSound() {
  try {
    const ac = context();
    if (!ac) return false;
    await ac.resume();
    return ac.state === 'running';
  } catch {
    return false;
  }
}
