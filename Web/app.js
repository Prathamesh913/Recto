import {
  DEFAULT_MAX_EDGE,
  DEFAULT_QUALITY,
  PRESETS,
  createStoredZip,
  formatBytes,
  outputFileName,
  resolveTargetBytes,
  savingsPercent,
  shrinkErrorMessage,
  uniqueNames,
} from './cbz.js';

const els = {
  fileInput: document.getElementById('file-input'),
  chooseButton: document.getElementById('choose-button'),
  dropzone: document.getElementById('dropzone'),
  presetGrid: document.getElementById('preset-grid'),
  presetButtons: Array.from(document.querySelectorAll('[data-preset]')),
  customRow: document.getElementById('custom-row'),
  customInput: document.getElementById('custom-mb'),
  targetSummary: document.getElementById('target-summary'),
  queueList: document.getElementById('queue-list'),
  queueSummary: document.getElementById('queue-summary'),
  emptyQueue: document.getElementById('empty-queue'),
  notice: document.getElementById('notice'),
  shrinkButton: document.getElementById('shrink-button'),
  cancelButton: document.getElementById('cancel-button'),
  downloadAllButton: document.getElementById('download-all-button'),
  clearButton: document.getElementById('clear-button'),
};

const state = {
  preset: 'standard',
  customMb: 15,
  files: [],
  running: false,
  worker: null,
  activeJobId: null,
  notice: '',
};

let nextJobNumber = 1;
const pendingJobs = new Map();

function currentTargetBytes() {
  return resolveTargetBytes(state.preset, state.customMb);
}

function targetLabel(bytes) {
  return formatBytes(bytes).replace('.0 MB', ' MB');
}

function setNotice(message) {
  state.notice = message;
  els.notice.textContent = message;
  els.notice.hidden = !message;
}

function jobForActive() {
  return state.files.find((job) => job.id === state.activeJobId) || null;
}

function ensureWorker() {
  if (state.worker) {
    return state.worker;
  }
  const worker = new Worker(new URL('./shrink-worker.js', import.meta.url), { type: 'module' });
  worker.onmessage = (event) => {
    const { id, ok, status, buffer, outputBytes, message } = event.data || {};
    const pending = pendingJobs.get(id);
    if (!pending) {
      return;
    }
    pendingJobs.delete(id);
    if (ok) {
      pending.resolve({ buffer, outputBytes });
    } else {
      if (status === -5 || status === -6) {
        resetWorker();
      }
      pending.reject(new Error(shrinkErrorMessage(status, message || '')));
    }
  };
  worker.onerror = () => {
    resetWorker();
  };
  state.worker = worker;
  return worker;
}

function resetWorker(reason = new Error('The compression worker stopped unexpectedly.')) {
  for (const [id, pending] of pendingJobs) {
    pendingJobs.delete(id);
    pending.reject(reason);
  }
  if (state.worker) {
    state.worker.terminate();
    state.worker = null;
  }
}

function runJob(job) {
  return new Promise((resolve, reject) => {
    job.file.arrayBuffer().then((buffer) => {
      if (job.status !== 'processing') {
        reject(new Error('Cancelled.'));
        return;
      }
      pendingJobs.set(job.id, { resolve, reject });
      ensureWorker().postMessage(
        {
          id: job.id,
          buffer,
          maxEdge: DEFAULT_MAX_EDGE,
          quality: DEFAULT_QUALITY,
          targetBytes: job.targetBytes,
        },
        [buffer]
      );
    }).catch((error) => {
      reject(error instanceof Error ? error : new Error('The file could not be read.'));
    });
  });
}

function acceptFiles(fileList) {
  const incoming = Array.from(fileList || []);
  if (incoming.length === 0) {
    return;
  }
  let added = 0;
  let skippedType = 0;
  let skippedEmpty = 0;
  for (const file of incoming) {
    if (!file.name.toLowerCase().endsWith('.cbz')) {
      skippedType += 1;
      continue;
    }
    if (file.size === 0) {
      skippedEmpty += 1;
      continue;
    }
    state.files.push({
      id: `job-${nextJobNumber++}`,
      file,
      name: file.name,
      inputBytes: file.size,
      status: 'queued',
      outputBytes: 0,
      outputBuffer: null,
      outputName: outputFileName(file.name),
      message: '',
      targetBytes: 0,
      elapsedMs: 0,
    });
    added += 1;
  }
  const notes = [];
  if (added > 0) {
    notes.push(`Added ${added} comic${added === 1 ? '' : 's'}.`);
  }
  if (skippedType > 0) {
    notes.push(`Skipped ${skippedType} non-CBZ file${skippedType === 1 ? '' : 's'}.`);
  }
  if (skippedEmpty > 0) {
    notes.push(`Skipped ${skippedEmpty} empty file${skippedEmpty === 1 ? '' : 's'}.`);
  }
  setNotice(notes.join(' '));
  render();
}

async function startShrinking() {
  if (state.running) {
    return;
  }
  if (!state.files.some((job) => job.status === 'queued')) {
    return;
  }
  state.running = true;
  setNotice('');
  render();
  try {
    while (state.running) {
      const job = state.files.find((item) => item.status === 'queued');
      if (!job) {
        break;
      }
      job.status = 'processing';
      job.targetBytes = currentTargetBytes();
      state.activeJobId = job.id;
      render();
      const startedAt = performance.now();
      try {
        const result = await runJob(job);
        job.elapsedMs = performance.now() - startedAt;
        job.outputBuffer = result.buffer;
        job.outputBytes = result.outputBytes;
        job.status = result.outputBytes < job.inputBytes ? 'done' : 'kept';
      } catch (error) {
        if (job.status !== 'cancelled') {
          job.status = 'error';
          job.message = error instanceof Error ? error.message : 'Compression failed.';
        }
      } finally {
        state.activeJobId = null;
        render();
      }
    }
  } finally {
    state.running = false;
    render();
  }
}

function cancelShrinking() {
  if (!state.running) {
    return;
  }
  const job = jobForActive();
  if (job) {
    job.status = 'cancelled';
  }
  state.running = false;
  resetWorker(new Error('Cancelled.'));
  render();
}

function removeJob(id) {
  const job = state.files.find((item) => item.id === id);
  if (!job || job.status === 'processing') {
    return;
  }
  state.files = state.files.filter((item) => item.id !== id);
  render();
}

function retryJob(id) {
  const job = state.files.find((item) => item.id === id);
  if (!job || job.status === 'processing' || state.running) {
    return;
  }
  job.status = 'queued';
  job.outputBuffer = null;
  job.outputBytes = 0;
  job.message = '';
  job.targetBytes = 0;
  job.elapsedMs = 0;
  render();
  startShrinking();
}

function clearAll() {
  if (state.running) {
    return;
  }
  state.files = [];
  setNotice('');
  render();
}

function downloadBlob(blob, filename) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  link.rel = 'noopener';
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1500);
}

function downloadJob(job) {
  if (!job.outputBuffer) {
    return;
  }
  downloadBlob(
    new Blob([job.outputBuffer], { type: 'application/vnd.comicbook+zip' }),
    job.outputName
  );
}

function downloadAll() {
  const finished = state.files.filter(
    (job) => (job.status === 'done' || job.status === 'kept') && job.outputBuffer
  );
  if (finished.length === 0) {
    return;
  }
  const names = uniqueNames(finished.map((job) => job.outputName));
  const entries = finished.map((job, index) => ({
    name: names[index],
    data: new Uint8Array(job.outputBuffer),
  }));
  const zip = createStoredZip(entries);
  downloadBlob(new Blob([zip], { type: 'application/zip' }), `recto-comics-${finished.length}.zip`);
}

function statusLabel(status) {
  switch (status) {
    case 'queued':
      return 'Queued';
    case 'processing':
      return 'Shrinking';
    case 'done':
      return 'Shrunk';
    case 'kept':
      return 'Kept original';
    case 'cancelled':
      return 'Cancelled';
    default:
      return 'Failed';
  }
}

function buildQueueItem(job) {
  const item = document.createElement('li');
  item.className = 'queue-item';
  item.dataset.jobId = job.id;
  item.dataset.status = job.status;
  item.dataset.inputBytes = String(job.inputBytes);
  item.dataset.outputBytes = String(job.outputBytes || 0);
  item.dataset.targetBytes = String(job.targetBytes || 0);

  const badge = document.createElement('div');
  badge.className = 'file-badge';
  badge.setAttribute('aria-hidden', 'true');
  badge.textContent = 'CBZ';

  const main = document.createElement('div');
  main.className = 'file-main';

  const top = document.createElement('div');
  top.className = 'file-top';
  const name = document.createElement('span');
  name.className = 'file-name';
  name.textContent = job.name;
  name.title = job.name;
  const pill = document.createElement('span');
  pill.className = 'status-pill';
  pill.textContent = statusLabel(job.status);
  top.append(name, pill);

  const meta = document.createElement('div');
  meta.className = 'file-meta';
  if (job.status === 'queued') {
    meta.textContent = `${formatBytes(job.inputBytes)} · waiting`;
  } else if (job.status === 'processing') {
    meta.textContent = `${formatBytes(job.inputBytes)} · target ${targetLabel(job.targetBytes)}`;
  } else if (job.status === 'done') {
    const savedBytes = Math.max(0, job.inputBytes - job.outputBytes);
    const percent = Math.round(savingsPercent(job.inputBytes, job.outputBytes));
    meta.textContent = `${formatBytes(job.inputBytes)} → ${formatBytes(job.outputBytes)} · saved ${formatBytes(savedBytes)} (${percent}%)`;
  } else if (job.status === 'kept') {
    meta.textContent = `${formatBytes(job.inputBytes)} · already compact, original kept`;
  } else if (job.status === 'cancelled') {
    meta.textContent = `${formatBytes(job.inputBytes)} · cancelled`;
  } else {
    meta.textContent = `${formatBytes(job.inputBytes)} · ${job.message || 'could not be compressed'}`;
  }

  const track = document.createElement('div');
  track.className = 'progress-track';
  track.setAttribute('aria-hidden', 'true');
  const bar = document.createElement('div');
  bar.className = 'progress-bar';
  track.appendChild(bar);

  main.append(top, meta, track);

  if (job.status === 'done' && job.targetBytes > 0 && job.outputBytes > job.targetBytes) {
    const warn = document.createElement('div');
    warn.className = 'file-message is-warn';
    warn.textContent = `Best effort: still above the ${targetLabel(job.targetBytes)} target at the 1080 px / quality 40 floor.`;
    main.appendChild(warn);
  } else if (job.status === 'error') {
    const message = document.createElement('div');
    message.className = 'file-message is-error';
    message.textContent = job.message;
    main.appendChild(message);
  }

  const actions = document.createElement('div');
  actions.className = 'file-actions';
  if (job.status === 'done' || job.status === 'kept') {
    const download = document.createElement('button');
    download.type = 'button';
    download.className = 'btn btn-small';
    download.dataset.action = 'download';
    download.textContent = 'Download';
    download.addEventListener('click', () => downloadJob(job));
    actions.appendChild(download);
  }
  if (job.status === 'error' || job.status === 'cancelled') {
    const retry = document.createElement('button');
    retry.type = 'button';
    retry.className = 'btn btn-small';
    retry.dataset.action = 'retry';
    retry.textContent = 'Retry';
    retry.disabled = state.running;
    retry.addEventListener('click', () => retryJob(job.id));
    actions.appendChild(retry);
  }
  const remove = document.createElement('button');
  remove.type = 'button';
  remove.className = 'btn btn-small btn-quiet';
  remove.dataset.action = 'remove';
  remove.textContent = 'Remove';
  remove.disabled = job.status === 'processing';
  remove.addEventListener('click', () => removeJob(job.id));
  actions.appendChild(remove);

  item.append(badge, main, actions);
  return item;
}

function render() {
  const targetBytes = currentTargetBytes();
  els.targetSummary.textContent = targetLabel(targetBytes);
  for (const button of els.presetButtons) {
    button.setAttribute('aria-checked', button.dataset.preset === state.preset ? 'true' : 'false');
  }
  els.customRow.hidden = state.preset !== 'custom';

  const queued = state.files.filter((job) => job.status === 'queued').length;
  const finished = state.files.filter((job) => job.status === 'done' || job.status === 'kept');
  const totalInput = state.files.reduce((sum, job) => sum + job.inputBytes, 0);
  const totalOutput = finished.reduce((sum, job) => sum + job.outputBytes, 0);
  const totalFinishedInput = finished.reduce((sum, job) => sum + job.inputBytes, 0);

  els.emptyQueue.hidden = state.files.length > 0;
  els.shrinkButton.disabled = state.running || queued === 0;
  els.shrinkButton.textContent = queued > 1 ? `Shrink ${queued} comics` : queued === 1 ? 'Shrink comic' : 'Shrink comics';
  els.cancelButton.hidden = !state.running;
  els.downloadAllButton.hidden = finished.length === 0;
  els.downloadAllButton.disabled = finished.length === 0;
  els.clearButton.hidden = state.files.length === 0;
  els.clearButton.disabled = state.running;

  if (state.files.length === 0) {
    els.queueSummary.textContent = 'No comics yet.';
  } else if (state.running) {
    const processed = state.files.length - queued;
    els.queueSummary.textContent = `Shrinking ${Math.max(1, processed)} of ${state.files.length}…`;
  } else if (queued > 0) {
    els.queueSummary.textContent = `${state.files.length} comic${state.files.length === 1 ? '' : 's'} · ${formatBytes(totalInput)} · ${queued} ready`;
  } else if (finished.length > 0) {
    const saved = Math.max(0, totalFinishedInput - totalOutput);
    els.queueSummary.textContent = `Saved ${formatBytes(saved)} across ${finished.length} comic${finished.length === 1 ? '' : 's'}.`;
  } else {
    els.queueSummary.textContent = `${state.files.length} comic${state.files.length === 1 ? '' : 's'} · ${formatBytes(totalInput)}`;
  }

  const fragment = document.createDocumentFragment();
  for (const job of state.files) {
    fragment.appendChild(buildQueueItem(job));
  }
  els.queueList.replaceChildren(fragment);
}

function selectPreset(preset) {
  if (!PRESETS[preset] && preset !== 'custom') {
    return;
  }
  state.preset = preset;
  if (preset === 'custom') {
    // Focus after the row becomes visible.
    render();
    els.customInput.focus();
    els.customInput.select();
    return;
  }
  render();
}

els.chooseButton.addEventListener('click', () => els.fileInput.click());
els.fileInput.addEventListener('change', () => {
  acceptFiles(els.fileInput.files);
  els.fileInput.value = '';
});

for (const button of els.presetButtons) {
  button.addEventListener('click', () => selectPreset(button.dataset.preset));
}
els.customInput.addEventListener('input', () => {
  const value = Number(els.customInput.value);
  if (Number.isFinite(value) && value > 0) {
    state.customMb = value;
  }
  render();
});
els.customInput.addEventListener('change', () => {
  const value = Number(els.customInput.value);
  if (!Number.isFinite(value) || value <= 0) {
    state.customMb = 15;
  } else {
    state.customMb = Math.min(500, Math.max(1, value));
  }
  els.customInput.value = String(state.customMb);
  render();
});

els.shrinkButton.addEventListener('click', () => {
  startShrinking();
});
els.cancelButton.addEventListener('click', cancelShrinking);
els.downloadAllButton.addEventListener('click', downloadAll);
els.clearButton.addEventListener('click', clearAll);

let dragDepth = 0;
function isFileDrag(event) {
  const types = event.dataTransfer && event.dataTransfer.types;
  return Boolean(types && Array.from(types).includes('Files'));
}
window.addEventListener('dragenter', (event) => {
  if (!isFileDrag(event)) {
    return;
  }
  event.preventDefault();
  dragDepth += 1;
  els.dropzone.classList.add('is-dragging');
});
window.addEventListener('dragover', (event) => {
  if (!isFileDrag(event)) {
    return;
  }
  event.preventDefault();
  if (event.dataTransfer) {
    event.dataTransfer.dropEffect = 'copy';
  }
  els.dropzone.classList.add('is-dragging');
});
window.addEventListener('dragleave', (event) => {
  if (!isFileDrag(event)) {
    return;
  }
  dragDepth = Math.max(0, dragDepth - 1);
  if (dragDepth === 0) {
    els.dropzone.classList.remove('is-dragging');
  }
});
window.addEventListener('drop', (event) => {
  if (!isFileDrag(event)) {
    return;
  }
  event.preventDefault();
  dragDepth = 0;
  els.dropzone.classList.remove('is-dragging');
  acceptFiles(event.dataTransfer ? event.dataTransfer.files : null);
});

window.addEventListener('beforeunload', (event) => {
  if (state.running) {
    event.preventDefault();
    event.returnValue = '';
  }
});

render();
