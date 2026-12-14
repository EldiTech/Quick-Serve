// How the download page words the app file's details. Pure, so it can be tested.

/** 62895763 -> "60 MB". Whole megabytes, because nobody needs the decimals. */
export function formatSize(bytes) {
  if (!Number.isFinite(bytes) || bytes <= 0) return '';
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  return `${Math.round(bytes / (1024 * 1024))} MB`;
}

/** "2026-12-14T07:53:00.000Z" -> "December 14, 2026". Empty when it isn't a date. */
export function formatDate(iso) {
  const when = new Date(iso);
  if (Number.isNaN(when.getTime())) return '';
  return when.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric', timeZone: 'Asia/Manila' });
}

/** The 64 letters and numbers of a SHA-256, in groups of 8 so they can be compared by eye. */
export function groupHash(hex) {
  return /^[0-9a-f]{64}$/i.test(hex ?? '') ? hex.toLowerCase().match(/.{8}/g).join(' ') : '';
}

/** Whether `info` (downloads/app.json) is complete enough to show on the page. */
export function readInfo(info) {
  if (!info || typeof info !== 'object') return null;
  const size = Number(info.sizeBytes);
  if (!info.file || typeof info.file !== 'string' || !info.version || !Number.isFinite(size) || size <= 0) return null;
  return {
    file: info.file,
    version: String(info.version),
    size: formatSize(size),
    date: formatDate(info.builtAt),
    sha256: groupHash(info.sha256),
    minAndroid: info.minAndroid ? String(info.minAndroid) : '',
  };
}
