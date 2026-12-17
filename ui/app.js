/* Dragon Strap UI - talks JSON to the C++ backend over WebView2. */
(() => {
  'use strict';

  const bridge = window.chrome && window.chrome.webview ? window.chrome.webview : null;
  const $ = (id) => document.getElementById(id);

  const state = {
    app: { name: 'DragonStrap', version: '1.13' },
    paths: {},
    versions: [],
    selectedVersion: '',
    mods: [],
    flags: { flags: [], path: '', targetPath: '', enabled: false },
    sounds: { sounds: [], enabled: false },
    emoji: { sets: [], active: 'default', customName: '' },
    cursor: { styles: [], active: 'default', lock: false, center: false, customName: '' },
    optimize: { tweaks: [], display: {}, report: {}, flagsPath: '' },
    home: { games: null, friends: null },
    emojiDraft: 'default',
    cursorDraft: { style: 'default', lock: false, center: false },
    audio: null,
    tab: 'mods',
    rail: 'games',
    railData: { friends: null, groups: null, games: null },
    search: '',
    filter: 'all',
    modal: null,
    settings: null,
    draftFlags: [],
    flagQuery: '',
    presetQuery: '',
    launchBusy: false,
    accountsData: null,
    profileBusy: false,
    store: { products: null, selected: '', error: '' },
    setups: [],
    instances: [],
    instancesAccounts: [],
    miSettings: null,
    miCheckedInstances: [],
    miCheckedAccounts: [],
    premium: null,
    settingsUi: null,
    extras: null,
    servers: { placeId: '', items: [], filter: '' },
    groupSearchItems: null,
    flagsCatalog: null,
    ff: { catalog: null, query: '', type: '', page: 0, myQuery: '' },
  };

  /* ------------------------------------------------------------- bridge */

  let requestId = 0;
  const pending = new Map();

  function send(type, payload = {}) {
    if (!bridge) return mockSend(type, payload);
    return new Promise((resolve, reject) => {
      const id = ++requestId;
      pending.set(id, { resolve, reject });
      bridge.postMessage(JSON.stringify({ id, type, payload }));
      setTimeout(() => {
        if (!pending.has(id)) return;
        pending.delete(id);
        reject(new Error('The launcher did not answer in time.'));
      }, 15000);
    });
  }

  if (bridge) {
    bridge.addEventListener('message', (event) => {
      const message = event.data;
      if (!message || typeof message !== 'object') return;
      const slot = pending.get(message.id);
      if (!slot) {
        // Events pushed by the launcher (not answers to a request).
        if (message.type === 'window/maximized') {
          document.body.classList.toggle('is-maximized', Boolean(message.ok));
          return;
        }
        if (message.type === 'activity/notify') {
          if (message.message) toast('Roblox activity', message.message);
          return;
        }
        if (message.type === 'versions/installProgress') {
          const detail = $('latestVersionDetail');
          if (detail && message.message) detail.textContent = message.message;
          return;
        }
        if (message.type === 'versions/installDone') {
          toast(message.ok ? 'Version installed' : 'Install failed', message.message || '');
          refreshVersions();
          loadLatestVersion();
          return;
        }
        if (message.type === 'update/available') {
          try {
            const info = JSON.parse(message.message || '{}');
            showUpdatePill(info);
          } catch { }
          return;
        }
        if (message.type === 'update/downloadProgress') {
          const pct = parseInt(message.message || '0', 10) || 0;
          const el = $('updateStatus');
          if (el) el.textContent = `Downloading update… ${pct}%`;
          const fill = $('updateBarFill');
          if (fill) fill.style.width = pct + '%';
          const act = $('updateAvailableAction');
          if (act && state.updateInstalling) act.textContent = pct + '%';
          return;
        }
        if (message.type === 'update/installDone') {
          const el = $('updateStatus');
          const fill = $('updateBarFill');
          const pillBtn = $('updateAvailableBtn');
          const pillAct = $('updateAvailableAction');
          if (message.ok) {
            if (fill) fill.style.width = '100%';
            if (el) el.textContent = message.message || 'Opening installer…';
            if (pillBtn) pillBtn.disabled = true;
            if (pillAct) pillAct.textContent = 'Restarting…';
            // The app restarts into the new build; the pill must not linger.
            setTimeout(hideUpdatePill, 1200);
          } else {
            state.updateInstalling = false;
            if (el) el.textContent = message.message || 'Update failed.';
            if (pillBtn) pillBtn.disabled = false;
            if (pillAct) pillAct.textContent = 'Update';
          }
          toast(message.ok ? 'Update ready' : 'Update failed', message.message || '');
          return;
        }
        if (message.type === 'versions/newAvailable') {
          if (message.message) toast('New Roblox version', message.message);
          loadLatestVersion();
          return;
        }
        if (message.type === 'flags/applyMemoryDone') {
          if (message.ok) {
            toast('Flags applied live', message.message || 'Applied to the running client.');
          } else {
            toast('Live apply failed', message.message || 'Could not apply flags to the running client.');
          }
          return;
        }
        if (message.type === 'social/login') {
          if (message.ok) {
            toast('Signed in to Roblox', message.message || '');
            if (state.rail === 'friends') loadRail('friends');
          } else if (message.message) {
            toast('Roblox sign-in', message.message);
          }
        }
        return;
      }
      pending.delete(message.id);
      if (message.ok) slot.resolve(message.data);
      else slot.reject(new Error(message.error || 'The launcher rejected the request.'));
    });
  }

  /* -------------------------------------------------------------- icons */

  const ICON_PATHS = {
    multi: '<rect x="3" y="4.5" width="12" height="9" rx="2"/><rect x="9" y="10" width="12" height="9" rx="2"/>',
    shield: '<path d="M12 3 5 5.9v5.3c0 4 3 7.3 7 8.8 4-1.5 7-4.8 7-8.8V5.9L12 3Z"/>',
    power: '<path d="M12 3.5v7.8"/><path d="M7.4 6.4a7 7 0 1 0 9.2 0"/>',
    sliders: '<path d="M4 8.5h9M17.5 8.5H20M4 15.5h4.5M13 15.5h7"/><circle cx="15.2" cy="8.5" r="2.1"/><circle cx="10.5" cy="15.5" r="2.1"/>',
    emoji: '<circle cx="12" cy="12" r="8"/><path d="M9.2 10h.01M14.8 10h.01M8.8 14.2a4 4 0 0 0 6.4 0"/>',
    sound: '<path d="M5 9.8v4.4h2.8l3.7 3V6.8l-3.7 3H5Z"/><path d="M15 9.4a4 4 0 0 1 0 5.2M17.4 7a7.4 7.4 0 0 1 0 10"/>',
    sky: '<path d="M3.8 17.5a4.1 4.1 0 0 1 .9-8.1 5.7 5.7 0 0 1 10.9 1.2 3.5 3.5 0 0 1 .6 6.9H3.8Z"/><path d="M17.4 6.2h.01"/>',
    cursor: '<path d="m6 4 12 7.6-5.3 1.2-2.4 5L6 4Z"/>',
    cpu: '<rect x="5" y="5" width="14" height="14" rx="2.5"/><path d="M9.5 2.5v2.5M14.5 2.5v2.5M9.5 19v2.5M14.5 19v2.5M2.5 9.5H5M2.5 14.5H5M19 9.5h2.5M19 14.5h2.5"/>',
    close: '<path d="m6 6 12 12M18 6 6 18"/>',
    trash: '<path d="M5 7h14M10 7V5h4v2M8 7l.9 12h6.2L16 7"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    image: '<rect x="4" y="5" width="16" height="14" rx="2.5"/><circle cx="9" cy="10" r="1.6"/><path d="m5.2 17 4.4-4.4 2.8 2.8 2.4-2.4L18.8 17"/>',
    folder: '<path d="M4 7.5A2 2 0 0 1 6 5.5h3.8l2 2H18a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7.5Z"/>',
    check: '<path d="m5 12.5 4.4 4.4L19 7.2"/>',
    info: '<circle cx="12" cy="12" r="8"/><path d="M12 11v5M12 8.2h.01"/>',
    back: '<path d="M19 12H5M11 6l-6 6 6 6"/>',
    user: '<circle cx="12" cy="8.4" r="3.6"/><path d="M5 20c0-3.6 3.1-6 7-6s7 2.4 7 6"/>',
  };

  function icon(name, extra = '') {
    const path = ICON_PATHS[name] || ICON_PATHS.info;
    return `<svg class="icon ${extra}" viewBox="0 0 24 24" fill="none" stroke="currentColor"
      stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
  }

  /* ------------------------------------------------------------ helpers */

  const esc = (value) =>
    String(value ?? '').replace(/[&<>"']/g, (character) => {
      switch (character) {
        case '&': return '&amp;';
        case '<': return '&lt;';
        case '>': return '&gt;';
        case '"': return '&quot;';
        default: return '&#39;';
      }
    });

  const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`;

  function formatBytes(bytes) {
    if (!bytes) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    let value = bytes;
    let index = 0;
    while (value >= 1024 && index < units.length - 1) {
      value /= 1024;
      index += 1;
    }
    return `${value.toFixed(index > 0 && value < 10 ? 1 : 0)} ${units[index]}`;
  }

  function selectedVersion() {
    return state.versions.find((version) => version.folder === state.selectedVersion) || null;
  }

  const activeModCount = () => state.mods.filter((mod) => mod.enabled).length;

  /* ------------------------------------------------------------- toasts */

  function toast(title, message, timeout = 5000) {
    const host = $('toasts');
    const element = document.createElement('div');
    element.className = 'toast';
    element.innerHTML = `
      <div class="toast-head">
        <span class="toast-title">${esc(title)}</span>
        <button class="toast-x" type="button" aria-label="Dismiss">✕</button>
      </div>
      <p class="toast-msg">${esc(message)}</p>
      <div class="toast-bar"><i></i></div>`;

    const dismiss = () => {
      if (!element.isConnected || element.classList.contains('is-leaving')) return;
      element.classList.add('is-leaving');
      setTimeout(() => element.remove(), 240);
    };

    element.querySelector('.toast-x').addEventListener('click', dismiss);
    host.appendChild(element);
    setTimeout(dismiss, timeout);
  }

  /* -------------------------------------------------------------- views */

  function setTab(tab, options = {}) {
    const { save = true, animate = true } = options;
    state.tab = tab;

    document.querySelectorAll('.tab').forEach((button) => {
      const active = button.dataset.tab === tab;
      button.classList.toggle('is-active', active);
      button.setAttribute('aria-selected', String(active));
    });
    document.querySelectorAll('.view').forEach((view) => {
      view.hidden = view.dataset.view !== tab;
    });

    if (tab !== 'mods') closeModSettings(true);
    if (tab === 'mods') renderMods(animate);
    if (tab === 'launch') {
      renderLaunch();
      loadHome();
      loadCatalog();
    }
    if (tab === 'setups') loadSetups();
    if (tab === 'fastflags') renderFastflags();
    if (tab === 'premium') renderPremium();
    if (tab === 'servers') {
      const input = $('serversPlaceInput');
      if (input) setTimeout(() => input.focus(), 60);
    }
    if (tab === 'server') {
      const input = $('serverInput');
      if (input) setTimeout(() => input.focus(), 60);
    }
    if (tab === 'optimize') loadOptimize();
    if (tab === 'versions') { renderVersionLists(); loadInstances(); loadLatestVersion(); }
    if (tab === 'instances') { loadInstances(); renderPremium(); }
    if (tab === 'store') loadStore();
    if (tab === 'settings') { renderPaths(); renderSettingsUi(); loadGlobalSettings(); }
    if (tab === 'profile') renderProfile();
    document.querySelectorAll('.rail-btn').forEach((button) => {
      button.classList.toggle('is-active', button.dataset.rail === tab);
    });
    if (save) send('nav/save', { tab }).catch(() => {});
  }

  function renderAll() {
    renderVersionLists();
    renderMods(false);
    renderLaunch();
    renderPaths();
    renderSetups();
  }

  /* ------------------------------------------------------------- setups */

  const SETUP_ICONS = {
    sword: '<path d="M14.5 3.5 20.5 3.5 20.5 9.5 11 19 5 13 14.5 3.5Z"/><path d="m5 13 6 6M3.5 20.5l4-4"/>',
    bolt: '<path d="M13 2.5 5 13.6h5.4L9.6 21.5 18.5 10h-5.6l.1-7.5Z"/>',
    gem: '<path d="m6 4 12 0 4 6-10 11L2 10 6 4Z"/><path d="M2 10h20M9 4l-2 6 5 11 5-11-2-6"/>',
    refresh: '<path d="M20 11a8 8 0 1 0-2.3 6.4"/><path d="M20 4.5V11h-6.4"/>',
    star: '<path d="M12 3.2 14.4 8.6l5.9.7-4.3 4 1.1 5.8L12 16.3 6.9 19.1 8 13.3l-4.3-4 5.9-.7L12 3.2Z"/>',
    flame: '<path d="M12 3c1 3.2 4.5 4.6 4.5 9a4.5 4.5 0 0 1-9 0c0-2 1-3.4 2.2-4.7.3 1.3 1 2 1.9 2.4C11.6 7.6 11.4 5 12 3Z"/>',
  };

  const SETUP_TWEAK_TEXT = {
    renderer: { title: 'Renderer', v: { vulkan: 'Vulkan', opengl: 'OpenGL', d3d11: 'Direct3D 11' } },
    msaa: { title: 'Anti-aliasing', v: { 1: '1x', 2: '2x', 4: '4x' } },
    qualityLevel: { title: 'Graphics', v: { 1: 'Level 1', 3: 'Level 3', 5: 'Level 5', 10: 'Level 10' } },
    textureQuality: { title: 'Textures', v: { 0: 'Lowest', 50: 'Balanced', 100: 'Full detail' } },
    grass: { title: 'Grass', v: { off: 'Hidden' } },
    fpsCap: { title: 'FPS cap', v: { 60: '60', 120: '120', 144: '144', 240: '240', unlimited: 'Unlimited' } },
    lod: { title: 'Mesh detail', v: { far: 'Farther' } },
    sky: { title: 'Sky', v: { gray: 'Flat grey' } },
    manualFullscreen: { title: 'Alt+Enter', v: { on: 'Manual' } },
    fpsCounter: { title: 'FPS counter', v: { on: 'Shown' } },
    dpiScale: { title: 'DPI scaling', v: { off: 'Ignored' } },
  };

  function setupTraitList(setup) {
    const traits = [];
    (setup.tweaks || []).forEach((tweak) => {
      if (!tweak.value) return;
      const def = SETUP_TWEAK_TEXT[tweak.id];
      if (def) traits.push(`${def.title}: ${def.v[tweak.value] || tweak.value}`);
    });
    if (setup.width && setup.height) traits.push(`${setup.width} × ${setup.height}`);
    if (setup.framecap) traits.push(`${setup.framecap} FPS cap`);
    const modNames = { emojiChanger: 'Emoji Changer', soundChanger: 'Sound Changer', cursorChanger: 'Cursor Changer' };
    Object.entries(setup.mods || {}).forEach(([id, on]) => {
      if (on && modNames[id]) traits.push(modNames[id]);
    });
    if (!traits.length) traits.push('Stock values', 'No mods');
    return traits.slice(0, 5);
  }

  function setupCard(setup, index) {
    const glyph = SETUP_ICONS[setup.icon] || SETUP_ICONS.flame;
    const traits = setupTraitList(setup).map((trait) => `<span class="setup-trait">${esc(trait)}</span>`).join('');
    const modsOn = Object.values(setup.mods || {}).filter(Boolean).length;
    return `
      <article class="setup-card ${setup.active ? 'is-active' : ''}" style="--accent:${esc(setup.accent || '#a855f7')};--d:${index}">
        <div class="setup-top">
          <span class="setup-glyph"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7"
            stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${glyph}</svg></span>
          <div class="setup-pills">
            ${setup.builtin ? '' : '<span class="setup-pill setup-pill-custom">Custom</span>'}
            ${setup.active ? '<span class="setup-pill setup-pill-active">Active</span>' : ''}
          </div>
        </div>
        <h3 class="setup-name">${esc(setup.name)}</h3>
        <p class="setup-tagline">${esc(setup.tagline || '')}</p>
        <p class="setup-desc">${esc(setup.description || '')}</p>
        <div class="setup-traits">${traits}</div>
        <div class="setup-actions">
          <button class="btn ${setup.active ? 'btn-ghost' : 'btn-primary'} btn-sm" type="button"
                  data-setup-apply="${esc(setup.id)}">${setup.active ? 'Re-apply' : 'Apply setup'}</button>
          ${setup.builtin ? '' : `<button class="btn btn-ghost btn-sm setup-delete" type="button"
                  data-setup-delete="${esc(setup.id)}" title="Delete setup" aria-label="Delete setup">${icon('trash')}</button>`}
        </div>
      </article>`;
  }

  function renderSetups() {
    const host = $('setupsGrid');
    if (!host) return;
    const setups = state.setups || [];
    host.innerHTML = setups.map(setupCard).join('');
    const empty = $('setupsEmpty');
    if (empty) empty.hidden = setups.length > 0;
  }

  async function loadSetups() {
    try {
      const data = await send('setups/list');
      state.setups = data.setups || [];
      renderSetups();
    } catch (error) {
      toast('Could not read setups', error.message);
    }
  }

  async function applySetup(id) {
    try {
      const data = await send('setups/apply', { id });
      applyInit(data);
      const issues = Array.isArray(data.issues) ? data.issues : [];
      if (issues.length) {
        toast('Setup applied with notes', issues.join(' · '), 9000);
      } else {
        toast('Setup applied', data.message || 'Your tweaks and mods are dialed in.');
      }
    } catch (error) {
      toast('Could not apply setup', error.message);
    }
  }

  function openSaveSetup() {
    const body = `
      <p class="settings-note">Captures every optimization value and mod toggle exactly as they are right now.</p>
      <label class="setup-field">
        <span>Name</span>
        <input type="text" id="setupName" maxlength="40" placeholder="My PvP build" autocomplete="off" spellcheck="false" />
      </label>
      <label class="setup-field">
        <span>Description (optional)</span>
        <input type="text" id="setupDesc" maxlength="140" placeholder="What is this setup for?" autocomplete="off" />
      </label>`;
    openModal(modalShell(
      { title: 'Save current as setup', description: 'Keep this mix one click away.' },
      body,
      `<span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
       <button class="btn btn-primary" type="button" data-setup-save="1">Save setup</button>`
    ), 'setupSave');
    const input = $('setupName');
    if (input) setTimeout(() => input.focus(), 30);
  }

  async function saveCurrentSetup() {
    const name = ($('setupName') && $('setupName').value || '').trim();
    const description = ($('setupDesc') && $('setupDesc').value || '').trim();
    if (name.length < 2) {
      toast('Name needed', 'Give the setup a name first.');
      return;
    }
    try {
      const data = await send('setups/save', { name, description });
      state.setups = data.setups || [];
      closeModal();
      renderSetups();
      toast('Setup saved', data.message || `${name} is ready to use.`);
    } catch (error) {
      toast('Could not save setup', error.message);
    }
  }

  async function deleteSetup(id) {
    try {
      const data = await send('setups/delete', { id });
      state.setups = data.setups || [];
      renderSetups();
      toast('Setup removed', data.message || 'It is gone from your list.');
    } catch (error) {
      toast('Could not remove setup', error.message);
    }
  }

  /* ------------------------------------------------------------- mods UI */

  function modCard(mod, index) {
    const thumb = mod.asset && mod.asset.preview
      ? `<img src="${esc(mod.asset.preview)}" alt="" />`
      : icon(mod.icon);

    
    return `
      <article class="mod-card ${mod.enabled ? '' : 'is-off'}" role="listitem"
               style="--d:${index}" data-mod="${esc(mod.id)}">
        <div class="mod-icon">${thumb}</div>
        <div class="mod-body">
          <h4 class="mod-title">${esc(mod.title)}</h4>
          <p class="mod-desc">${esc(mod.description)}</p>
          ${isConfigurable(mod) ? `<button class="chip" type="button" data-settings="${esc(mod.id)}">Settings</button>` : ''}
        </div>
        <button class="toggle ${mod.enabled ? 'is-on' : ''}" type="button" role="switch"
                aria-checked="${mod.enabled ? 'true' : 'false'}"
                aria-label="${esc(mod.title)}" data-toggle="${esc(mod.id)}">
          <span class="knob"></span>
        </button>
      </article>`;
  }

  function renderMods(animate = false) {
    const query = state.search.trim().toLowerCase();
    const visible = state.mods.filter((mod) => {
      if (query && !`${mod.title} ${mod.description}`.toLowerCase().includes(query)) return false;
      if (state.filter === 'enabled' && !mod.enabled) return false;
      if (state.filter === 'disabled' && mod.enabled) return false;
      return true;
    });

    const list = $('modList');
    list.innerHTML = visible.map(modCard).join('');
    $('modEmpty').hidden = visible.length > 0;

    if (animate) {
      list.classList.add('animating');
      setTimeout(() => list.classList.remove('animating'), 1000);
    }
  }

  async function toggleMod(id, enabled) {
    const mod = state.mods.find((entry) => entry.id === id);
    if (!mod) return;
    const previous = mod.enabled;
    mod.enabled = enabled;
    renderMods(false);
    renderLaunch();

    try {
      const data = await send('mods/toggle', { id, enabled });
      if (data.mods) state.mods = data.mods;
      renderMods(false);
      renderLaunch();
      const current = state.mods.find((entry) => entry.id === id) || mod;
      toast(
        enabled ? 'Mod enabled' : 'Mod disabled',
        enabled
          ? `${current.title} is applied the next time Roblox starts.`
          : `${current.title} will be skipped the next time Roblox starts.`
      );
    } catch (error) {
      mod.enabled = previous;
      renderMods(false);
      renderLaunch();
      toast('Could not update mod', error.message);
    }
  }

  /* ------------------------------------------------- mod settings view */

  // Only mods with real options get a Settings button.
  const CONFIGURABLE_KINDS = ['flags', 'asset', 'emoji', 'sounds', 'cursor'];
  const isConfigurable = (mod) =>
    Boolean(mod && mod.hasSettings && CONFIGURABLE_KINDS.includes(mod.settingsKind));

  const settingsOpen = () => $('modsStage').classList.contains('is-settings');

  function openModSettings(mod) {
    if (!isConfigurable(mod)) return;

    state.settings = { modId: mod.id, kind: mod.settingsKind };
    $('modSettingsTitle').textContent = mod.title;
    $('modSettingsDesc').textContent = mod.description;
    $('modSettingsBody').className = 'mod-settings-body';
    $('modSettingsBody').innerHTML = '<p class="mod-settings-loading">Loading…</p>';
    $('modSettingsFoot').hidden = true;
    $('modSettingsFoot').innerHTML = '';

    $('modsListPane').inert = true;
    $('modSettingsPane').inert = false;
    $('modsStage').classList.add('is-settings');

    switch (mod.settingsKind) {
      case 'flags': loadFlagsSettings(mod); break;
      case 'asset': renderAssetSettings(mod.id); break;
      case 'emoji': loadEmojiSettings(); break;
      case 'sounds': loadSoundsSettings(); break;
      case 'cursor': loadCursorSettings(); break;
      default: closeModSettings();
    }
  }

  function closeModSettings(instant = false) {
    const stage = $('modsStage');
    if (!stage.classList.contains('is-settings') && !instant) return;

    const modId = state.settings ? state.settings.modId : null;
    state.settings = null;
    state.flagQuery = '';
    if (state.audio) {
      state.audio.pause();
      state.audio = null;
    }
    stage.classList.remove('is-settings');
    $('modsListPane').inert = false;
    $('modSettingsPane').inert = true;

    const clear = () => {
      if (stage.classList.contains('is-settings')) return;
      $('modSettingsBody').className = 'mod-settings-body';
      $('modSettingsBody').innerHTML = '';
      $('modSettingsFoot').hidden = true;
      $('modSettingsFoot').innerHTML = '';
    };

    if (instant) {
      clear();
      return;
    }

    setTimeout(clear, 400);
    const trigger = Array.from(document.querySelectorAll('[data-settings]'))
      .find((button) => button.dataset.settings === modId);
    if (trigger) requestAnimationFrame(() => trigger.focus({ preventScroll: true }));
  }

  async function loadFlagsSettings(mod) {
    let data;
    try {
      data = await send('flags/get');
    } catch (error) {
      toast('Could not read the flags', error.message);
      closeModSettings();
      return;
    }

    // The view may have been closed while the file was loading.
    if (!state.settings || state.settings.modId !== mod.id) return;

    state.flags = data;
    state.draftFlags = (data.flags || []).map((flag) => ({ key: flag.key, value: flag.value }));
    state.flagQuery = '';

    const body = $('modSettingsBody');
    body.className = 'mod-settings-body is-flags';
    body.innerHTML = `
      <div class="flags-toolbar">
        <label class="search">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6"
               stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="6" />
            <path d="m16 16 4 4" /></svg>
          <input type="search" data-flag-search="1" placeholder="Search flags..." autocomplete="off"
                 spellcheck="false" aria-label="Search flags" />
        </label>
        <button class="chip chip-inline" type="button" data-flag-presets="1">Presets</button>
        <button class="chip chip-inline" type="button" data-flag-import="1">Import</button>
        <button class="chip chip-inline" type="button" data-flag-add="1">Add flag</button>
      </div>
      <div class="flags-list" id="flagRows"></div>
      <div class="flags-meta" id="flagPath">${esc(data.path || '')}</div>`;

    const foot = $('modSettingsFoot');
    foot.hidden = false;
    foot.innerHTML = `
      <span class="flags-meta" id="flagCounter"></span>
      <span class="spacer"></span>
      <button class="btn btn-primary" type="button" data-flag-save="1">Save</button>`;

    renderFlagRows();
  }

  function renderAssetSettings(modId) {
    const mod = state.mods.find((entry) => entry.id === modId);
    if (!mod) {
      closeModSettings();
      return;
    }

    const asset = mod.asset || {};
    const hasFile = Boolean(asset.preview || asset.file);

    const body = $('modSettingsBody');
    body.className = 'mod-settings-body is-asset';
    body.innerHTML = `
      <div class="asset-preview ${hasFile && asset.preview ? '' : 'is-empty'}">
        ${asset.preview
          ? `<img src="${esc(asset.preview)}" alt="Preview of the selected file" />`
          : `<div class="asset-empty">${icon('image')}<span>${hasFile ? esc(asset.file) : 'No file selected yet'}</span></div>`}
      </div>
      <div class="asset-facts">
        <div class="asset-fact"><span>File</span><code>${esc(asset.file || 'None')}</code></div>
        <div class="asset-fact"><span>Overlay path</span><code>Mods\\${esc(asset.rel || mod.assetFolder)}</code></div>
        <div class="asset-fact"><span>Size</span><code>${formatBytes(asset.size)}</code></div>
      </div>
      <p class="asset-note">The file is copied into the Mods overlay and written over the selected
        Roblox version on every launch, so it survives updates. Cosmetic content only.</p>`;

    const foot = $('modSettingsFoot');
    foot.hidden = false;
    foot.innerHTML = `
      <button class="btn btn-ghost" type="button" data-asset-clear="1" ${hasFile ? '' : 'disabled'}>Remove</button>
      <span class="spacer"></span>
      <button class="btn btn-ghost" type="button" data-asset-pick="1">Choose file</button>
      <button class="btn btn-primary" type="button" data-asset-save="1">Save</button>`;
  }

  function saveAssetSettings() {
    const modId = state.settings ? state.settings.modId : null;
    const mod = state.mods.find((entry) => entry.id === modId);
    closeModSettings();
    toast('Saved', mod
      ? `${mod.title} is applied the next time Roblox starts.`
      : 'Your mod settings were saved.');
  }

  function selectEmojiSet(id) {
    state.emojiDraft = id;
    renderEmojiBody();
  }

  function selectCursorStyle(id) {
    state.cursorDraft.style = id;
    renderCursorBody();
  }

  function toggleCursorFlag(field) {
    state.cursorDraft[field] = !state.cursorDraft[field];
    renderCursorBody();
  }

  /* ------------------------------------------------------ Emoji settings */

  function ensureEmojiFaces() {
    let style = $('emojiFontFaces');
    if (!style) {
      style = document.createElement('style');
      style.id = 'emojiFontFaces';
      document.head.appendChild(style);
    }
    style.textContent = (state.emoji.sets || [])
      .filter((set) => set.previewUrl)
      .map((set) => `@font-face { font-family: "fs-emoji-${set.id}"; src: url("${set.previewUrl}") format("truetype"); font-display: swap; }`)
      .join('\n');
  }

  async function loadEmojiSettings() {
    try {
      const data = await send('emoji/get');
      if (!state.settings || state.settings.modId !== 'emojiChanger') return;
      state.emoji = data;
      state.emojiDraft = data.active || 'default';
      ensureEmojiFaces();
      renderEmojiBody();
    } catch (error) {
      toast('Could not read the emoji set', error.message);
      closeModSettings();
    }
  }

  function renderEmojiBody() {
    const sets = state.emoji.sets || [];
    const body = $('modSettingsBody');
    body.className = 'mod-settings-body is-emoji';
    body.innerHTML = `
      <p class="settings-note">Roblox draws chat emoji with a single font. Dragon Strap replaces
        <code>content\\fonts\\TwemojiMozilla.ttf</code> before launch; the previews below use the
        real fonts.</p>
      <div class="emoji-grid">
        ${sets.map((set) => `
          <button class="emoji-card ${state.emojiDraft === set.id ? 'is-active' : ''}"
                  type="button" data-emoji-set="${esc(set.id)}">
            <span class="emoji-sample" style="font-family:${set.previewUrl ? `"fs-emoji-${esc(set.id)}", "Segoe UI Emoji", sans-serif` : '"Segoe UI Emoji", sans-serif'}">😀 😂 ❤️ 🔥</span>
            <span class="emoji-name">${esc(set.label)}</span>
            <span class="emoji-desc">${esc(set.description)}</span>
          </button>`).join('')}
        <button class="emoji-card ${state.emojiDraft === 'custom' ? 'is-active' : ''}"
                type="button" data-emoji-set="custom">
          <span class="emoji-sample" style="font-family:'Segoe UI Emoji', sans-serif">🖼️</span>
          <span class="emoji-name">Custom font</span>
          <span class="emoji-desc">${state.emoji.customName ? esc(state.emoji.customName) : 'Use your own .ttf/.otf'}</span>
        </button>
      </div>
      <div class="settings-inline">
        <span class="settings-inline-text">Have your own emoji font?</span>
        <button class="chip chip-inline" type="button" data-emoji-custom="1">Choose font</button>
      </div>`;

    const foot = $('modSettingsFoot');
    foot.hidden = false;
    foot.innerHTML = `
      <span class="flags-meta">Applied to the Mods overlay</span>
      <span class="spacer"></span>
      <button class="btn btn-primary" type="button" data-emoji-save="1">Save</button>`;
  }

  async function saveEmoji() {
    try {
      const data = await send('emoji/apply', { id: state.emojiDraft });
      state.emoji = data;
      if (data.mods) state.mods = data.mods;
      renderMods(false);
      const enabled = Boolean((state.mods.find((mod) => mod.id === 'emojiChanger') || {}).enabled);
      closeModSettings();
      toast('Saved', enabled
        ? 'The emoji font is applied the next time Roblox starts.'
        : 'Saved. Turn on Emoji Changer in the Mods list to use it.');
    } catch (error) {
      toast('Could not apply the emoji set', error.message);
    }
  }

  async function pickEmojiCustom() {
    try {
      const data = await send('emoji/pickCustom');
      if (data.canceled) return;
      state.emoji = data;
      if (data.mods) state.mods = data.mods;
      state.emojiDraft = 'custom';
      renderMods(false);
      renderEmojiBody();
      toast('Font added', data.customName || 'Your emoji font is ready. Turn on Emoji Changer to use it.');
    } catch (error) {
      toast('Could not import the font', error.message);
    }
  }

  /* ------------------------------------------------------ Sound settings */

  async function loadSoundsSettings() {
    try {
      const data = await send('sounds/list');
      if (!state.settings || state.settings.modId !== 'soundChanger') return;
      state.sounds = data;
      renderSoundsBody();
    } catch (error) {
      toast('Could not read the sound list', error.message);
      closeModSettings();
    }
  }

  function renderSoundsBody() {
    const slots = state.sounds.sounds || [];
    const body = $('modSettingsBody');
    body.className = 'mod-settings-body is-sounds';
    body.innerHTML = `
      <p class="settings-note">These are the loose audio files shipped with the selected Roblox
        version. Each replacement keeps the original file name, so the client loads it normally.
        Upload a file with the same extension as the slot.</p>
      <div class="sound-list">
        ${slots.map((slot) => `
          <div class="sound-row ${slot.replaced ? 'is-replaced' : ''}" data-sound-row="${esc(slot.id)}">
            <div class="sound-main">
              <div class="sound-head">
                <span class="sound-label">${esc(slot.label)}</span>
                ${slot.replaced
                  ? `<span class="badge">${esc(slot.replacement)}</span>`
                  : '<span class="badge badge-muted">Original</span>'}
              </div>
              <code class="sound-path">content\\sounds\\${esc(slot.file)}</code>
              <span class="sound-meta">${slot.originalExists ? 'Found in this version' : 'Not in this Roblox version'}</span>
            </div>
            <div class="sound-actions">
              <button class="chip chip-inline" type="button" data-sound-play="${esc(slot.id)}"
                      data-original="1" ${slot.originalExists ? '' : 'disabled'}>Original</button>
              <button class="chip chip-inline" type="button" data-sound-play="${esc(slot.id)}"
                      data-original="0" ${slot.replaced ? '' : 'disabled'}>Replacement</button>
              <button class="chip chip-inline" type="button" data-sound-pick="${esc(slot.id)}">Upload</button>
              <button class="chip chip-inline chip-danger" type="button" data-sound-clear="${esc(slot.id)}"
                      ${slot.replaced ? '' : 'disabled'}>Remove</button>
            </div>
          </div>`).join('') || '<div class="flags-empty">No sounds found.</div>'}
      </div>`;

    const foot = $('modSettingsFoot');
    foot.hidden = false;
    foot.innerHTML = `
      <span class="flags-meta">${slots.filter((slot) => slot.replaced).length} replaced</span>
      <span class="spacer"></span>
      <button class="btn btn-primary" type="button" data-sound-save="1">Done</button>`;
  }

  async function pickSound(slotId) {
    try {
      const data = await send('sounds/pick', { slot: slotId });
      if (data.canceled) return;
      state.sounds = { ...state.sounds, sounds: data.sounds || state.sounds.sounds };
      renderSoundsBody();
      const enabled = Boolean((state.mods.find((mod) => mod.id === 'soundChanger') || {}).enabled);
      toast('Sound replaced', enabled
        ? 'It will play the next time Roblox starts.'
        : 'Saved. Turn on Sound Changer in the Mods list to use it.');
    } catch (error) {
      toast('Could not replace that sound', error.message);
    }
  }

  async function clearSound(slotId) {
    try {
      const data = await send('sounds/clear', { slot: slotId });
      state.sounds = { ...state.sounds, sounds: data.sounds || state.sounds.sounds };
      renderSoundsBody();
      toast('Sound restored', 'Roblox will use its own file again.');
    } catch (error) {
      toast('Could not restore that sound', error.message);
    }
  }

  async function playSound(slotId, original) {
    try {
      const data = await send('sounds/audio', { slot: slotId, original });
      if (state.audio) {
        state.audio.pause();
        state.audio = null;
      }
      const audio = new Audio(data.audio);
      state.audio = audio;
      audio.addEventListener('ended', () => {
        if (state.audio === audio) state.audio = null;
      });
      await audio.play();
    } catch (error) {
      toast('Could not play that sound', error.message);
    }
  }

  /* ----------------------------------------------------- Cursor settings */

  async function loadCursorSettings() {
    try {
      const data = await send('cursor/get');
      if (!state.settings || state.settings.modId !== 'cursorChanger') return;
      state.cursor = data;
      state.cursorDraft = {
        style: data.active || 'default',
        lock: Boolean(data.lock),
        center: Boolean(data.center),
      };
      renderCursorBody();
    } catch (error) {
      toast('Could not read the cursor settings', error.message);
      closeModSettings();
    }
  }

  function renderCursorBody() {
    const styles = state.cursor.styles || [];
    const draft = state.cursorDraft;
    const body = $('modSettingsBody');
    body.className = 'mod-settings-body is-cursor';
    body.innerHTML = `
      <p class="settings-note">The pointer images replace
        <code>content\\textures\\Cursors\\KeyboardMouse</code>. Lock and center are applied by a
        tiny helper while Roblox is running.</p>
      <div class="cursor-grid">
        ${styles.map((style) => `
          <button class="cursor-card ${draft.style === style.id ? 'is-active' : ''}"
                  type="button" data-cursor-style="${esc(style.id)}"
                  ${style.id === 'custom' && !style.preview ? 'disabled' : ''}>
            <span class="cursor-shot">${style.preview
              ? `<img src="${esc(style.preview)}" alt="" />`
              : icon('cursor')}</span>
            <span class="cursor-name">${esc(style.label)}</span>
            <span class="cursor-desc">${esc(style.description)}</span>
          </button>`).join('')}
      </div>

      <div class="settings-block">
        <div class="settings-row">
          <div>
            <strong>Lock cursor</strong>
            <p>Confines the pointer to the Roblox window while it is focused (ClipCursor).
              Press Esc or Alt, or close Dragon Strap, to get the pointer back; click the game
              to lock it again.</p>
          </div>
          <button class="toggle ${draft.lock ? 'is-on' : ''}" type="button" role="switch"
                  aria-checked="${draft.lock ? 'true' : 'false'}" data-cursor-lock="1"
                  aria-label="Lock cursor"><span class="knob"></span></button>
        </div>
        <div class="settings-row">
          <div>
            <strong>Center cursor on focus</strong>
            <p>Moves the pointer to the middle of the Roblox window whenever it gains focus.</p>
          </div>
          <button class="toggle ${draft.center ? 'is-on' : ''}" type="button" role="switch"
                  aria-checked="${draft.center ? 'true' : 'false'}" data-cursor-center="1"
                  aria-label="Center cursor on focus"><span class="knob"></span></button>
        </div>
      </div>

      <div class="settings-inline">
        <span class="settings-inline-text">${state.cursor.customName
          ? `Custom image: ${esc(state.cursor.customName)}`
          : 'Use your own image — PNG, JPG, GIF, BMP, WebP, ICO or TIFF (converted to PNG).'}</span>
        <button class="chip chip-inline" type="button" data-cursor-custom="1">Choose image</button>
      </div>

      <div class="settings-inline" style="margin-top:10px">
        <span class="settings-inline-text">Use your current Windows cursor:</span>
        <button class="chip chip-inline" type="button" data-cursor-pull="1">Pull Windows cursor</button>
      </div>

      <div class="settings-inline" style="margin-top:10px">
        <input class="ff-custom-name" id="cursorPresetName" type="text" placeholder="Preset name" spellcheck="false" aria-label="Cursor preset name" />
        <button class="chip chip-inline" type="button" data-cursor-preset-save="1">Save current as preset</button>
      </div>
      ${(Array.isArray(state.cursor.presets) && state.cursor.presets.length) ? `
      <div class="settings-inline" style="margin-top:10px;flex-wrap:wrap;gap:8px">
        ${state.cursor.presets.map((name) => `
          <span class="chip chip-inline" style="gap:8px">${esc(name)}
            <button class="chip-inline" type="button" data-cursor-preset-apply="${esc(name)}" style="border:0;background:transparent;color:var(--ember-2);cursor:pointer;font-weight:700">Use</button>
            <button class="chip-inline" type="button" data-cursor-preset-delete="${esc(name)}" style="border:0;background:transparent;color:var(--dim);cursor:pointer">Delete</button>
          </span>`).join('')}
      </div>` : ''}`;

    const foot = $('modSettingsFoot');
    foot.hidden = false;
    foot.innerHTML = `
      <span class="flags-meta">Cursor style + ${draft.lock ? 'lock' : 'no lock'}${draft.center ? ' · center' : ''}</span>
      <span class="spacer"></span>
      <button class="btn btn-primary" type="button" data-cursor-save="1">Save</button>`;
  }

  async function cursorPresetAction(type, payload) {
    try {
      const data = await send(type, payload);
      if (data.canceled) return;
      state.cursor = data;
      if (data.mods) state.mods = data.mods;
      state.cursorDraft = {
        style: data.active || 'custom',
        lock: Boolean(data.lock),
        center: Boolean(data.center),
      };
      renderCursorBody();
      renderMods(false);
      if (data.message) toast('Cursor', data.message);
    } catch (error) {
      toast('Cursor action failed', error.message, 9000);
    }
  }

  async function saveCursor() {
    try {
      const data = await send('cursor/save', {
        style: state.cursorDraft.style,
        lock: state.cursorDraft.lock,
        center: state.cursorDraft.center,
      });
      state.cursor = data;
      if (data.mods) state.mods = data.mods;
      const enabled = Boolean((state.mods.find((mod) => mod.id === 'cursorChanger') || {}).enabled);
      renderMods(false);
      closeModSettings();

      let detail;
      if (!enabled) {
        detail = 'Saved. Turn on Cursor Changer in the Mods list to use it.';
      } else if (data.appliedNow) {
        detail = `Written to the Mods folder and copied to ${data.appliedVersion || 'your client'} (${plural(data.appliedFiles || 0, 'file')}).`;
        if (data.robloxRunning) detail += ' Close Roblox and reopen it to see the new pointer.';
      } else {
        detail = 'Saved to the Mods folder. It is applied the next time you press Play.';
      }

      const issues = Array.isArray(data.issues) ? data.issues : [];
      if (issues.length) {
        toast('Cursor saved with warnings', issues.join(' · '), 9000);
      } else {
        toast('Cursor saved', detail);
      }
    } catch (error) {
      toast('Could not save the cursor', error.message, 9000);
    }
  }

  async function pickCursorCustom() {
    try {
      const data = await send('cursor/pickCustom');
      if (data.canceled) return;
      state.cursor = data;
      if (data.mods) state.mods = data.mods;
      state.cursorDraft.style = 'custom';
      renderMods(false);
      renderCursorBody();
      toast('Cursor added', data.customName || 'Your PNG is ready.');
    } catch (error) {
      toast('Could not import the cursor', error.message);
    }
  }

  /* -------------------------------------------------- Flag importing */

  // Accepts a JSON object, a [{key, value}] array, or "Name = value" lines.
  function parseFlagText(text) {
    const source = String(text || '').trim();
    if (!source) return [];

    try {
      const parsed = JSON.parse(source);
      const fromJson = [];
      if (Array.isArray(parsed)) {
        parsed.forEach((item) => {
          if (!item || typeof item !== 'object' || item.key === undefined) return;
          fromJson.push({ key: String(item.key).trim(), value: String(item.value ?? 'true') });
        });
      } else if (parsed && typeof parsed === 'object') {
        Object.entries(parsed).forEach(([key, value]) => {
          fromJson.push({
            key: key.trim(),
            value: typeof value === 'string' ? value : JSON.stringify(value),
          });
        });
      }
      return fromJson.filter((flag) => flag.key);
    } catch (error) {
      // Not JSON: parse it line by line below.
    }

    const flags = [];
    source.split(/\r?\n/).forEach((line) => {
      let row = line.trim();
      if (!row || row.startsWith('#') || row.startsWith('//')) return;
      row = row.replace(/^[-*]\s*/, '');
      const match = row.match(/^([^=:\s]+)\s*(?:[=:]\s*|\s+)(.+)$/);
      if (!match) {
        if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(row)) flags.push({ key: row, value: 'true' });
        return;
      }
      let value = match[2].trim().replace(/,$/, '');
      if (value.length >= 2) {
        const first = value[0];
        const last = value[value.length - 1];
        if ((first === '"' && last === '"') || (first === "'" && last === "'")) {
          value = value.slice(1, -1);
        }
      }
      flags.push({ key: match[1].trim(), value });
    });
    return flags.filter((flag) => flag.key);
  }

  function mergeDraftFlags(imported) {
    let added = 0;
    let updated = 0;
    imported.forEach((flag) => {
      const key = flag.key.toLowerCase();
      const existing = state.draftFlags.find((entry) => entry.key.toLowerCase() === key);
      if (existing) {
        existing.value = flag.value;
        updated += 1;
      } else {
        state.draftFlags.push({ key: flag.key, value: flag.value });
        added += 1;
      }
    });
    return { added, updated };
  }

  function applyFlagImport(text) {
    const imported = parseFlagText(text);
    if (!imported.length) {
      toast('Nothing imported', 'No flags were found in that text.', 7000);
      return;
    }
    const { added, updated } = mergeDraftFlags(imported);
    closeModal();
    renderFlagRows();
    toast('Flags imported',
      `${plural(added, 'flag')} added, ${updated} updated. Press Save to apply them.`, 8000);
  }

  function openFlagImport() {
    const body = `
      <p class="settings-note">Paste one flag per line (<code>FFlagName = true</code>) or a JSON
        object (<code>{"FFlagName": true}</code>). Names you already have are overwritten.</p>
      <textarea class="import-area" data-import-text="1" spellcheck="false"
                aria-label="Flags to import"
                placeholder="FFlagDebugDisplayFPS = true&#10;DFIntTaskSchedulerTargetFps = 60"></textarea>`;
    openModal(modalShell(
      { title: 'Import flags', description: 'From pasted text, JSON or a file.' },
      body,
      `<button class="btn btn-ghost" type="button" data-import-file="1">Choose file…</button>
       <span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
       <button class="btn btn-primary" type="button" data-import-apply="1">Import</button>`
    ), 'flagsImport');
  }

  async function importFlagsFromFile() {
    try {
      const data = await send('flags/pickFile');
      if (data.canceled) return;
      applyFlagImport(data.text || '');
    } catch (error) {
      toast('Could not import the file', error.message);
    }
  }

  /* ---------------------------------------- Friends / Groups / Games rail */

  const RAIL_VIEWS = { games: 'games', friends: 'friends', groups: 'groups' };
  const RAIL_LISTS = { friends: 'friendsList', groups: 'groupsList', games: 'gamesList' };
  const RAIL_META = { friends: 'friendsMeta', groups: 'groupsMeta', games: 'gamesMeta' };

  function setRail(rail) {
    const view = RAIL_VIEWS[rail] || 'games';
    state.rail = view;

    document.querySelectorAll('.rail-btn').forEach((button) => {
      button.classList.toggle('is-active', button.dataset.rail === view);
    });
    document.querySelectorAll('.tab').forEach((button) => {
      button.classList.remove('is-active');
      button.setAttribute('aria-selected', 'false');
    });
    document.querySelectorAll('.view').forEach((section) => {
      section.hidden = section.dataset.view !== view;
    });

    loadRail(view);
  }

  async function loadRail(rail) {
    state.railData[rail] = { loading: true, items: [], error: '' };
    renderRail(rail);

    try {
      const data = await send(`social/${rail}`);
      state.railData[rail] = {
        loading: false,
        items: data.items || [],
        error: data.error || '',
        count: data.count || 0,
        online: data.online || 0,
        signedIn: Boolean(data.signedIn),
        needsLogin: Boolean(data.needsLogin),
      };
    } catch (error) {
      state.railData[rail] = { loading: false, items: [], error: error.message };
    }

    renderRail(rail);
  }

  function railEmptyText(rail) {
    if (rail === 'friends') return 'No friends to show yet.';
    if (rail === 'groups') return 'This account is not in any group.';
    return 'Roblox has not joined a game on this PC yet.';
  }

  async function startRobloxSignIn() {
    const button = $('friendsSignIn');
    if (button) {
      button.disabled = true;
      button.textContent = 'Waiting for Roblox…';
    }
    try {
      await send('social/login');
    } catch (error) {
      toast('Could not open the Roblox sign-in', error.message);
      if (button) {
        button.disabled = false;
        button.textContent = 'Sign in to Roblox';
      }
    }
  }

  function railItem(thumb, name, meta, action = '') {
    return `
      <article class="rail-item">
        <span class="rail-thumb">${thumb}</span>
        <span class="rail-item-main">
          <span class="rail-item-name">${esc(name)}</span>
          <span class="rail-item-meta">${meta}</span>
        </span>
        ${action}
      </article>`;
  }

  function groupAction(group) {
    if (group.member) {
      return `<button class="chip chip-danger rail-action" type="button" data-group-leave="${esc(group.id)}">Leave</button>`;
    }
    return `<button class="chip rail-action" type="button" data-group-join="${esc(group.id)}">Join</button>`;
  }

  function renderGroupSearch(items) {
    const host = $('groupSearchResults');
    if (!host) return;
    if (!items) { host.innerHTML = ''; return; }
    host.innerHTML = items.length
      ? items.map((group) => {
          const thumb = group.emblem
            ? `<img src="${esc(group.emblem)}" alt="" />`
            : esc(initials(group.name));
          const detail = [group.member ? (group.role || 'Member') : '', group.members ? `${formatCount(group.members)} members` : '']
            .filter(Boolean).join(' · ');
          return railItem(thumb, group.name, esc(detail), groupAction(group));
        }).join('')
      : '<p class="rail-empty">No groups match that search.</p>';
  }

  async function searchGroups() {
    const input = $('groupSearchInput');
    const keyword = input ? input.value.trim() : '';
    if (keyword.length < 2) {
      toast('Search too short', 'Type at least 2 characters of a group name.');
      return;
    }
    const host = $('groupSearchResults');
    if (host) host.innerHTML = '<p class="rail-empty">Searching Roblox…</p>';
    try {
      const data = await send('social/groupsSearch', { keyword });
      state.groupSearchItems = data.items || [];
      renderGroupSearch(state.groupSearchItems);
    } catch (error) {
      if (host) host.innerHTML = `<p class="rail-empty">${esc(error.message)}</p>`;
    }
  }

  async function joinGroup(groupId) {
    try {
      const data = await send('social/groupJoin', { groupId: Number(groupId) });
      state.railData.groups = data;
      renderRail('groups');
      if (state.groupSearchItems) renderGroupSearch(state.groupSearchItems.map((g) => g.id == groupId ? { ...g, member: true, role: 'Member' } : g));
      toast('Group joined', data.message || 'You are now a member.');
    } catch (error) {
      toast('Could not join group', error.message, 9000);
    }
  }

  async function leaveGroup(groupId) {
    try {
      const data = await send('social/groupLeave', { groupId: Number(groupId) });
      state.railData.groups = data;
      renderRail('groups');
      if (state.groupSearchItems) renderGroupSearch(state.groupSearchItems.map((g) => g.id == groupId ? { ...g, member: false, role: '' } : g));
      toast('Group left', data.message || 'You left the group.');
    } catch (error) {
      toast('Could not leave group', error.message, 9000);
    }
  }

  function renderRail(rail) {
    const data = state.railData[rail] || { loading: false, items: [], error: '' };
    const list = $(RAIL_LISTS[rail]);
    const meta = $(RAIL_META[rail]);
    if (!list || !meta) return;

    if (data.loading) {
      list.innerHTML = '<p class="rail-empty">Loading…</p>';
      meta.textContent = 'Talking to Roblox…';
      return;
    }

    if (data.error) {
      const signIn = rail === 'friends' && data.needsLogin
        ? '<button class="btn btn-primary btn-sm rail-signin" type="button" id="friendsSignIn">Sign in to Roblox</button>'
        : '';
      list.innerHTML = `<p class="rail-empty">${esc(data.error)}</p>${signIn}`;
      meta.textContent = 'Nothing to show yet.';
      const button = $('friendsSignIn');
      if (button) button.addEventListener('click', startRobloxSignIn);
      return;
    }

    if (!data.items.length) {
      list.innerHTML = `<p class="rail-empty">${railEmptyText(rail)}</p>`;
      meta.textContent = 'Empty';
      return;
    }

    if (rail === 'friends') {
      meta.textContent = `${plural(data.count, 'friend')} · ${data.online} online`;
      list.innerHTML = data.items.map((friend) => {
        const name = friend.displayName || friend.name;
        const thumb = friend.headshot
          ? `<img src="${esc(friend.headshot)}" alt="" />`
          : esc(initials(name));
        const status = friend.online
          ? '<b class="online-dot"></b>Online'
          : `@${esc(friend.name)}`;
        return railItem(thumb, name, status);
      }).join('');
      return;
    }

    if (rail === 'groups') {
      meta.textContent = plural(data.count, 'group');
      list.innerHTML = data.items.map((group) => {
        const thumb = group.emblem
          ? `<img src="${esc(group.emblem)}" alt="" />`
          : esc(initials(group.name));
        const detail = [group.role, group.members ? `${formatCount(group.members)} members` : '']
          .filter(Boolean).join(' · ');
        return railItem(thumb, group.name, esc(detail), groupAction(group));
      }).join('');
      return;
    }

    meta.textContent = plural(data.count, 'game');
    list.innerHTML = data.items.map((game) => {
      const thumb = game.icon
        ? `<img src="${esc(game.icon)}" alt="" />`
        : esc(initials(game.name));
      const detail = [game.creator, game.playing ? `${formatCount(game.playing)} playing` : '']
        .filter(Boolean).join(' · ');
      return railItem(thumb, game.name, esc(detail));
    }).join('');
  }

  /* ------------------------------------------- Profile + saved accounts */

  function formatCount(value) {
    const count = Number(value) || 0;
    if (count >= 1000000) return `${(count / 1000000).toFixed(count % 1000000 === 0 ? 0 : 1)}M`;
    if (count >= 1000) return `${(count / 1000).toFixed(count % 1000 === 0 ? 0 : 1)}K`;
    return String(count);
  }

  function formatJoined(iso) {
    if (!iso) return '—';
    const date = new Date(iso);
    if (Number.isNaN(date.getTime())) return String(iso).slice(0, 10);
    return date.toLocaleDateString(undefined, { month: 'short', year: 'numeric' });
  }

  function initials(name) {
    const words = String(name || '').trim().split(/\s+/).filter(Boolean);
    if (!words.length) return '?';
    if (words.length === 1) return words[0].slice(0, 2).toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  function accountAvatar(account) {
    return account.headshot
      ? `<img src="${esc(account.headshot)}" alt="" />`
      : esc(initials(account.displayName || account.username));
  }

  // Averages the avatar so the cover picks up the account's own colour.
  function applyProfileAccent(image) {
    const hero = $('profileHero');
    if (!hero) return;
    try {
      const canvas = document.createElement('canvas');
      canvas.width = 32;
      canvas.height = 32;
      const context = canvas.getContext('2d', { willReadFrequently: true });
      if (!context) return;
      context.drawImage(image, 0, 0, 32, 32);

      const { data } = context.getImageData(0, 0, 32, 32);
      let red = 0;
      let green = 0;
      let blue = 0;
      let weight = 0;

      for (let index = 0; index < data.length; index += 4) {
        if (data[index + 3] < 160) continue;
        const max = Math.max(data[index], data[index + 1], data[index + 2]);
        const min = Math.min(data[index], data[index + 1], data[index + 2]);
        const saturation = max === 0 ? 0 : (max - min) / max;
        const w = 0.2 + saturation * saturation;
        red += data[index] * w;
        green += data[index + 1] * w;
        blue += data[index + 2] * w;
        weight += w;
      }

      if (!weight) return;
      hero.style.setProperty('--accent-rgb',
        `${Math.round(red / weight)}, ${Math.round(green / weight)}, ${Math.round(blue / weight)}`);
    } catch (error) {
      // Keep the default cover colour when the canvas is unavailable.
    }
  }

  function renderAccounts(data) {
    const list = $('accountList');
    if (!list) return;
    const accounts = Array.isArray(data.accounts) ? data.accounts : [];

    $('accountsMeta').textContent = accounts.length
      ? `${plural(accounts.length, 'login')} on this PC`
      : 'Nothing saved yet';

    if (!accounts.length) {
      list.innerHTML = `
        <div class="profile-empty">
          ${icon('user')}
          <span>${data.signedInId
            ? 'Roblox is signed in. Press <strong>Save current</strong> to keep this login here.'
            : 'Sign in to Roblox once, then press Save current to keep the login here.'}</span>
        </div>`;
      return;
    }

    list.innerHTML = accounts.map((account) => `
      <div class="account-row ${account.active ? 'is-active' : ''}" data-account="${account.userId}">
        <span class="account-avatar">${accountAvatar(account)}</span>
        <span class="account-main">
          <strong>${esc(account.displayName || account.username)}</strong>
          <span>@${esc(account.username)}${account.savedAt ? ` · ${esc(account.savedAt)}` : ''}</span>
        </span>
        <span class="account-actions">
          ${account.active
            ? '<span class="badge">Active</span>'
            : `<button class="chip" type="button" data-account-switch="${account.userId}">Switch</button>`}
          <button class="icon-btn-xs" type="button" data-account-remove="${account.userId}"
                  title="Remove this login" aria-label="Remove this login">${icon('trash')}</button>
        </span>
      </div>`).join('');
  }

  function updateRailAvatar() {
    const button = $('railAvatar');
    const image = $('railAvatarImg');
    const text = $('railAvatarText');
    if (!button || !image || !text) return;

    const data = state.accountsData || {};
    const profile = data.profile || null;
    const accounts = Array.isArray(data.accounts) ? data.accounts : [];
    const active = accounts.find((account) => account.active) || null;
    const picture = (profile && profile.headshot) || (active && active.headshot) || '';

    if (picture) {
      image.src = picture;
      image.hidden = false;
      text.hidden = true;
      button.classList.add('has-photo');
    } else {
      image.hidden = true;
      image.removeAttribute('src');
      text.hidden = false;
      text.textContent = profile ? initials(profile.displayName || profile.username) : 'FS';
      button.classList.remove('has-photo');
    }

    button.title = profile
      ? `${profile.displayName || profile.username} (@${profile.username})`
      : 'Roblox profile';
  }

  function renderProfile() {
    const data = state.accountsData || { accounts: [], profile: null };
    const profile = data.profile || null;
    const busy = state.profileBusy;
    const displayName = profile ? (profile.displayName || profile.username) : '';

    $('profileDisplayName').textContent = profile
      ? displayName
      : (busy ? 'Looking for your account…' : 'No account linked');

    $('profileUsername').textContent = profile
      ? `@${profile.username}`
      : (data.error || 'Sign in to Roblox once, then press Save current.');

    $('profileVerified').hidden = !(profile && profile.verified);
    $('profileBanned').hidden = !(profile && profile.banned);
    const preview = state.extras ? state.extras.preview : null;
    $('profileFriends').textContent = preview ? formatCount(preview.friendsCount) : '—';
    $('profileFollowers').textContent = profile ? formatCount(profile.followers) : '—';
    $('profileFollowing').textContent = profile ? formatCount(profile.following) : '—';
    $('profileJoined').textContent = profile ? formatJoined(profile.created) : '—';
    $('profileUserId').textContent = profile ? `ID ${profile.id}` : '';
    $('profileBio').textContent = profile
      ? (profile.description || 'This account has no description yet.')
      : 'Sign in to Roblox once and press Save current to see the profile here.';

    const avatarImage = $('profileAvatarImg');
    const avatarText = $('profileAvatarText');
    const picture = profile ? (profile.headshot || profile.bust || '') : '';

    if (picture) {
      if (avatarImage.getAttribute('src') !== picture) avatarImage.src = picture;
      avatarImage.hidden = false;
      avatarText.hidden = true;
    } else {
      avatarImage.hidden = true;
      avatarImage.removeAttribute('src');
      avatarText.hidden = false;
      avatarText.textContent = profile ? initials(displayName) : '?';
    }

    const coverImage = $('profileCoverImg');
    const cover = profile ? (profile.bust || profile.headshot || '') : '';

    if (cover) {
      if (coverImage.getAttribute('src') !== cover) {
        coverImage.src = cover;
        coverImage.hidden = false;
        if (coverImage.complete) applyProfileAccent(coverImage);
        else coverImage.addEventListener('load', () => applyProfileAccent(coverImage), { once: true });
      }
    } else {
      coverImage.hidden = true;
      coverImage.removeAttribute('src');
      $('profileHero').style.removeProperty('--accent-rgb');
    }

    renderAccounts(data);
    updateRailAvatar();
  }

  async function refreshProfile(force = false) {
    if (state.profileBusy) return;
    state.profileBusy = true;
    $('viewProfile').classList.add('is-loading');
    renderProfile();

    try {
      // Local data first so the list and the empty state show up instantly.
      const local = await send('accounts/get');
      state.accountsData = { ...local, profile: null };
      renderProfile();

      if (local.profileUserId) {
        const full = await send('accounts/profile', { userId: local.profileUserId, force });
        state.accountsData = full;
        loadExtras(local.profileUserId);
        loadAboutApp();
        if (force && full.error) toast('Roblox profile', full.error, 8000);
      }
    } catch (error) {
      toast('Could not load the profile', error.message, 9000);
    } finally {
      state.profileBusy = false;
      $('viewProfile').classList.remove('is-loading');
      renderProfile();
    }
  }

  function openProfile() {
    setTab('profile');
    document.querySelectorAll('.rail-btn').forEach((button) => {
      button.classList.toggle('is-active', button.dataset.rail === 'profile');
    });
    refreshProfile(false);
  }

  async function saveCurrentAccount() {
    const button = $('accountSave');
    const label = button.textContent;
    button.disabled = true;
    button.textContent = 'Saving…';

    try {
      const data = await send('accounts/save');
      state.accountsData = { ...(state.accountsData || {}), ...data };
      renderProfile();
      toast('Account saved', data.message || 'This login stays on this PC.', 7000);
      await refreshProfile(false);
    } catch (error) {
      toast('Could not save the account', error.message, 9000);
    } finally {
      button.disabled = false;
      button.textContent = label;
    }
  }

  async function switchAccount(userId) {
    try {
      const data = await send('accounts/switch', { userId });
      state.accountsData = { ...(state.accountsData || {}), ...data };
      renderProfile();
      toast('Account switched', data.message || 'Launch Roblox to use it.', 8000);
    } catch (error) {
      toast('Could not switch accounts', error.message, 9000);
    }
  }

  async function removeAccount(userId) {
    try {
      const data = await send('accounts/remove', { userId });
      state.accountsData = { ...(state.accountsData || {}), ...data };
      const profile = state.accountsData.profile;
      if (profile && profile.id === userId) state.accountsData.profile = null;
      renderProfile();
      toast('Account removed', 'Its saved login was deleted from this PC.');
    } catch (error) {
      toast('Could not remove the account', error.message);
    }
  }

  /* --------------------------------------------------------- versions UI */

  function renderVersionLists() {
    const side = $('versionList');
    if (!state.versions.length) {
      side.innerHTML = `<div class="empty-mini">No Roblox installs found.<br />
        Install Roblox, then press rescan.</div>`;
    } else {
      side.innerHTML = state.versions.map((version) => `
        <button class="version-item ${version.selected ? 'is-active' : ''}" type="button"
                data-version="${esc(version.folder)}" data-version-path="${esc(version.path)}"
                title="${esc(version.path)}">
          <span class="v-label">${esc(version.label)}</span>
          <span class="v-root">${esc(version.path.split('\\Versions\\')[0] || '')}</span>
        </button>`).join('');
    }

    const full = $('versionsFull');
    if (!state.versions.length) {
      full.innerHTML = `<div class="empty-mini">No Roblox installations were found under
        %LOCALAPPDATA%\\Roblox\\Versions.<br />Install the Roblox player and rescan.</div>`;
    } else {
      full.innerHTML = state.versions.map((version) => `
        <div class="version-row ${version.selected ? 'is-active' : ''}">
          <div class="v-main">
            <div class="v-name">
              <span>${esc(version.label)}</span>
              ${version.selected
                ? '<span class="badge">Selected</span>'
                : '<span class="badge badge-muted">Installed</span>'}
            </div>
            <div class="v-path" title="${esc(version.path)}">${esc(version.path)}</div>
          </div>
          <div class="v-date">${esc(version.modified || '—')}</div>
          ${version.selected
            ? '<button class="chip" type="button" data-open-version="1">Open folder</button>'
            : `<button class="chip" type="button" data-select-version="${esc(version.folder)}" data-select-path="${esc(version.path)}">Use</button>`}
        </div>`).join('');
    }

  }

  async function refreshVersions(announce = true) {
    try {
      const data = await send('versions/list');
      state.versions = data.versions || [];
      state.selectedVersion = data.selectedVersion || '';
      renderVersionLists();
      renderLaunch();
      if (announce) {
        toast('Versions refreshed',
          state.versions.length ? `${plural(state.versions.length, 'installation')} found.` : 'No Roblox installs found.');
      }
    } catch (error) {
      toast('Could not read versions', error.message);
    }
  }

  async function selectVersion(folder, path = '') {
    try {
      const data = await send('versions/select', { folder, path });
      state.versions = data.versions || state.versions;
      state.selectedVersion = data.selectedVersion || folder;
      renderVersionLists();
      renderLaunch();
      renderStore();
      toast('Version selected', data.label || 'The selected version will receive your mods.');
    } catch (error) {
      toast('Could not select version', error.message);
    }
  }

  /* --------------------------------------------------------------- store */

  const STORE_GLYPHS = {
    player: '<path d="M9.9 8.6 16 12l-6.1 3.4V8.6Z" fill="currentColor" stroke="none" />',
    studio: '<path d="M8.6 15.2 12 8.8l3.4 6.4" /><path d="M9.6 13.4h4.8" />',
    version: '<path d="M12 4.2 4.6 7.9 12 11.6l7.4-3.7L12 4.2Z" /><path d="m4.6 12 7.4 3.7L19.4 12" />',
  };

  function storeGlyph(kind) {
    const path = STORE_GLYPHS[kind] || STORE_GLYPHS.version;
    return `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"
      stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
  }

  function storeProductCard(product) {
    const active = state.store.selected === product.id;
    return `
      <button class="store-card ${active ? 'is-active' : ''}" type="button"
              data-store-product="${esc(product.id)}">
        <span class="store-art">${storeGlyph(product.id)}</span>
        <span class="store-foot">
          <span class="store-name">${esc(product.name)}</span>
          <span class="store-status">${product.installed ? esc(product.version) : 'Not installed'}</span>
        </span>
      </button>`;
  }

  function storeVersionCard(version) {
    const active = state.store.selected === `version:${version.path}`;
    return `
      <button class="store-card store-card-sm ${active ? 'is-active' : ''}" type="button"
              data-store-version="${esc(version.path)}">
        <span class="store-art">${storeGlyph('version')}</span>
        <span class="store-foot">
          <span class="store-name">Roblox Player</span>
          <span class="store-status">${esc(version.label)}${version.selected ? ' · Selected' : ''}</span>
        </span>
      </button>`;
  }

  function storeMeta(label, value) {
    return `<div class="store-meta">
      <span>${esc(label)}</span>
      <code title="${esc(value)}">${esc(value || '—')}</code>
    </div>`;
  }

  function renderStoreDetail() {
    const host = $('storeDetail');
    const products = state.store.products || [];
    let key = state.store.selected;
    if (!key && products.length) key = products[0].id;

    if (key && key.startsWith('version:')) {
      const path = key.slice('version:'.length);
      const version = state.versions.find((entry) => entry.path === path);
      if (!version) {
        host.innerHTML = '<p class="store-empty">That version is no longer installed.</p>';
        return;
      }
      host.innerHTML = `
        <span class="store-tag">${version.selected ? 'Selected' : 'Installed'}</span>
        <div class="store-detail-head">
          <span class="store-detail-icon">${storeGlyph('version')}</span>
          <div>
            <h3>Roblox Player</h3>
            <p>An installed client. Your mods and FastFlags are written over the version you select.</p>
          </div>
        </div>
        ${storeMeta('Version', version.label)}
        ${storeMeta('Modified', version.modified)}
        ${storeMeta('Location', version.path)}
        ${version.selected
          ? '<button class="btn btn-ghost store-action" type="button" data-store-open="version">Open folder</button>'
          : `<button class="btn btn-primary store-action" type="button"
                     data-store-use="${esc(version.path)}"
                     data-store-folder="${esc(version.folder)}">Use this version</button>`}`;
      return;
    }

    const product = products.find((entry) => entry.id === key);
    if (!product) {
      host.innerHTML = '<p class="store-empty">Pick a client to see its details.</p>';
      return;
    }

    host.innerHTML = `
      <span class="store-tag ${product.installed ? '' : 'is-muted'}">${product.installed ? 'Installed' : 'Not installed'}</span>
      <div class="store-detail-head">
        <span class="store-detail-icon">${storeGlyph(product.id)}</span>
        <div>
          <h3>${esc(product.name)}</h3>
          <p>${esc(product.description)}</p>
        </div>
      </div>
      ${storeMeta('Version', product.installed ? product.version : '')}
      ${storeMeta('Size', product.installed ? formatBytes(product.size) : '')}
      ${storeMeta('Location', product.path)}
      ${product.installed
        ? `<button class="btn btn-primary store-action" type="button"
                   data-store-open="${esc(product.id)}">Open folder</button>`
        : `<a class="btn btn-primary store-action" href="${esc(product.url)}"
              target="_blank" rel="noreferrer noopener">Install from roblox.com</a>`}`;
  }

  function renderStore() {
    const products = state.store.products;
    const productHost = $('storeProducts');
    const versionHost = $('storeVersions');
    if (!productHost || !versionHost) return;

    if (!products) {
      productHost.innerHTML = '<p class="store-empty">Looking for Roblox clients…</p>';
      versionHost.innerHTML = '';
      $('storeDetail').innerHTML = '';
      return;
    }

    productHost.innerHTML = products.length
      ? products.map((product) => storeProductCard(product)).join('')
      : '<p class="store-empty">No Roblox clients were found on this PC.</p>';
    versionHost.innerHTML = state.versions.length
      ? state.versions.map((version) => storeVersionCard(version)).join('')
      : '<p class="store-empty">No Roblox Player versions installed yet.</p>';

    renderStoreDetail();
  }

  async function loadStore(announce = false) {
    state.store.products = null;
    renderStore();
    try {
      const data = await send('store/products');
      state.store.products = data.products || [];
      state.store.error = '';
    } catch (error) {
      state.store.products = [];
      state.store.error = error.message;
    }
    renderStore();
    if (announce) {
      toast('Versions refreshed', state.store.error
        ? state.store.error
        : `${plural((state.store.products || []).length, 'client')} checked on this PC.`);
    }
  }

  function openStore() {
    setTab('store');
    document.querySelectorAll('.rail-btn').forEach((button) => {
      button.classList.toggle('is-active', button.dataset.rail === 'store');
    });
  }

  /* ----------------------------------------------------------- launch UI */

  function renderLaunch() {
    renderGreeting();
    const version = selectedVersion();
    const active = activeModCount();
    const total = state.mods.length || 5;
    const flagCount = (state.flags.flags || []).length;

    $('statVersion').textContent = version ? version.label : '—';
    $('statVersionMeta').textContent = version ? version.modified : 'Not detected';
    $('statMods').textContent = `${active} / ${total}`;
    $('statFlags').textContent = String(flagCount);
    $('statFlagsMeta').textContent = flagCount
      ? 'Stored in ClientAppSettings.json'
      : 'Not saved yet';
    $('launchVersionTag').textContent = version ? version.label : 'No version';
    $('launchModsTag').textContent = `${plural(active, 'mod')} active`;
    $('launchFlagsTag').textContent = plural(flagCount, 'flag');
    $('launchSubtitle').textContent = version
      ? `Mods are copied over ${version.label} right before Roblox starts.`
      : 'No Roblox installation found yet.';

    renderHomeMods();
    renderVersionPicker();
  }

  function renderVersionPicker() {
    const menu = $('versionPickerMenu');
    if (!menu) return;
    const versions = state.versions || [];
    menu.innerHTML = `<div class="version-picker-title">Select your version</div>` + (versions.length
      ? versions.map((v) => `
        <button class="version-picker-item ${v.selected ? 'is-selected' : ''}" type="button" role="option"
                aria-selected="${String(Boolean(v.selected))}" data-version-pick="${esc(v.folder)}" data-version-path="${esc(v.path || '')}">
          <span>${esc(v.folder)}</span>
          ${v.selected
            ? '<svg class="vp-check" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12.5 9.5 18 20 6.5" /></svg>'
            : '<span class="vp-empty"></span>'}
        </button>`).join('')
      : '<p class="rail-empty" style="padding:8px 10px">No Roblox versions installed yet.</p>');
  }

  async function launchRoblox(force = false) {
    if (state.launchBusy) return;
    const instanceSelect = $('instanceSelect');
    const instance = instanceSelect ? instanceSelect.value : 'main';
    if (instance && instance !== 'main' && !(state.premium && state.premium.active)) {
      toast('Premium required', 'Multi-instance is a Premium feature. Activate a key in the Premium tab (owner plan unlocks it automatically).', 9000);
      setTab('premium');
      return;
    }
    const running = state.robloxRunning;
    const promptMulti = state.settingsUi && state.settingsUi.promptMultiLaunch;
    if (!force && running && promptMulti) {
      openModal(modalShell(
        { title: 'Roblox is already running', description: 'Launching again opens another client. Your current game stays open unless you choose otherwise.' },
        '<p class="settings-note">Use an instance (sidebar → Versions → Instances) to run separate copies side-by-side with separate logins.</p>',
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-multi-confirm="1">Launch anyway</button>`
      ), 'multiLaunch');
      return;
    }
    const button = $('launchBtn');
    state.launchBusy = true;
    button.disabled = true;
    button.textContent = 'Launching…';

    try {
      const data = instance && instance !== 'main'
        ? await send('instances/launch', { name: instance })
        : await send('launch');
      state.robloxRunning = true;
      const files = Number(data.files) || 0;
      const flagCount = Number(data.flagCount) || 0;
      const applied = [];
      if (files > 0) applied.push(plural(files, 'overlay file'));
      if (data.flagsApplied) {
        applied.push(flagCount > 0 ? `FastFlags (${plural(flagCount, 'flag')})` : 'FastFlags');
      }
      if (applied.length) {
        toast('Launching Roblox', `${data.version} · ${applied.join(' + ')} applied.`);
      } else if (!data.clientWasRunning) {
        toast('Launching Roblox',
          `${data.version} started with its own files. Turn on a mod or a FastFlag preset to change it.`,
          9000);
      }
      if (Array.isArray(data.issues) && data.issues.length) {
        toast('Launch warnings', data.issues.join(' · '), 9000);
      }
      $('launchSubtitle').textContent = `Roblox started with ${data.version}.`;
    } catch (error) {
      toast('Launch failed', error.message);
    } finally {
      state.launchBusy = false;
      button.disabled = false;
      button.textContent = 'Launch Player';
    }
  }

  async function launchStudio() {
    if (state.launchBusy) return;
    const button = $('studioBtn');
    state.launchBusy = true;
    if (button) button.disabled = true;
    try {
      const data = await send('launch/studio');
      toast('Launching Roblox Studio',
        data.flagsApplied ? `${data.version} started, FastFlags written (${plural(data.flagCount, 'flag')}).` : `${data.version} started.`);
    } catch (error) {
      toast('Studio launch failed', error.message);
    } finally {
      state.launchBusy = false;
      if (button) button.disabled = false;
    }
  }

  function currentInstance() {
    const el = $('instanceSelect');
    return el && el.value ? el.value : 'main';
  }

  async function joinPlace() {
    const input = $('joinInput');
    const url = input ? input.value.trim() : '';
    if (!url) {
      toast('Nothing to join', 'Paste a place ID or a roblox.com/games link first.');
      return;
    }
    if (state.launchBusy) return;
    const button = $('joinBtn');
    state.launchBusy = true;
    if (button) button.disabled = true;
    try {
      const data = await send('launch/join', { url, instance: currentInstance() });
      toast('Joining place', data.placeId ? `Place ${data.placeId} — Roblox Player is opening.` : 'Roblox Player is opening.');
      if (input) input.value = '';
    } catch (error) {
      toast('Join failed', error.message);
    } finally {
      state.launchBusy = false;
      if (button) button.disabled = false;
    }
  }

  /* ---------------------------------------------------------- fastflags */

  const FF_PAGE = 50;
  const FF_PREFIX_FOR_TYPE = { bool: 'DFFlag', int: 'DFInt', float: 'DFFloat', string: 'DFString' };

  function ffTypeOf(name) {
    const prefixes = ['DFFlag', 'SFFlag', 'GFFlag', 'FFlag', 'DFInt', 'SFInt', 'FInt', 'DFLog', 'FLog', 'DFFloat', 'SFFloat', 'FFloat', 'DFString', 'SFString', 'FString'];
    for (const prefix of prefixes) {
      if (name.startsWith(prefix)) {
        if (prefix.endsWith('Flag')) return 'bool';
        if (prefix.endsWith('Int') || prefix.endsWith('Log')) return 'int';
        if (prefix.endsWith('Float')) return 'float';
        return 'string';
      }
    }
    return 'unknown';
  }

  function ffClean(name) {
    const prefixes = ['DFFlag', 'SFFlag', 'GFFlag', 'FFlag', 'DFInt', 'SFInt', 'FInt', 'DFLog', 'FLog', 'DFFloat', 'SFFloat', 'FFloat', 'DFString', 'SFString', 'FString'];
    for (const prefix of prefixes) if (name.startsWith(prefix)) return name.slice(prefix.length);
    return name;
  }

  function ffDefaultValue(type) {
    if (type === 'bool') return 'true';
    if (type === 'int' || type === 'float') return '0';
    return '';
  }

  function ffCatalogMetaText() {
    const info = state.flagsCatalog;
    const cat = state.ff.catalog;
    const count = cat ? cat.count : info ? info.count : 0;
    const version = cat ? cat.version : info ? info.version : '';
    const updated = cat ? cat.updated : info ? info.updated : '';
    if (!count) return 'No flag list bundled yet. Press “Update flag list” to download the current one.';
    return `${count.toLocaleString()} flags · client ${esc(version || 'bundled')} · updated ${esc(updated || 'bundled')}`;
  }

  async function loadFlagCatalog(force = false) {
    if (state.ff.catalog && !force) return state.ff.catalog;
    try {
      const res = await fetch('flags.json' + (force ? `?t=${Date.now()}` : ''), { cache: 'no-store' });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      state.ff.catalog = await res.json();
      state.flagsCatalog = {
        count: state.ff.catalog.count, version: state.ff.catalog.version,
        updated: state.ff.catalog.updated, source: state.ff.catalog.source,
      };
    } catch (error) {
      state.ff.catalog = null;
      toast('Could not load the flag list', 'The bundled flags.json was not served. In the app this loads from the local server.');
    }
    return state.ff.catalog;
  }

  function ffMyFlags() {
    return (state.flags && state.flags.flags) || [];
  }

  function ffIsAdded(name) {
    const clean = ffClean(name).toLowerCase();
    return ffMyFlags().some((flag) => ffClean(flag.key).toLowerCase() === clean);
  }

  async function ffSaveFlags(list, message) {
    try {
      const data = await send('flags/save', { flags: list });
      state.flags = data;
      renderFastflags(false);
      renderLaunch();
      if (message) toast('FastFlags saved', message);
      return data;
    } catch (error) {
      toast('Could not save flags', error.message);
      return null;
    }
  }

  function ffAddFlag(name, value) {
    const clean = ffClean(name).toLowerCase();
    const list = ffMyFlags().filter((flag) => ffClean(flag.key).toLowerCase() !== clean);
    list.push({ key: name, value: String(value ?? '') });
    list.sort((a, b) => a.key.localeCompare(b.key));
    return ffSaveFlags(list, `${name} added. It applies the next time Roblox launches.`);
  }

  function openAddFlag(entry) {
    const type = entry.t && entry.t !== 'unknown' ? entry.t : 'unknown';
    const needsPrefix = type === 'unknown';
    const typeField = needsPrefix
      ? `<label class="setup-field"><span>Type</span>
           <select class="opt-select" id="ffAddType" style="width:100%">
             <option value="bool">Boolean (DFFlag…)</option>
             <option value="int">Integer (DFInt…)</option>
             <option value="float">Decimal (DFFloat…)</option>
             <option value="string">Text (DFString…)</option>
           </select></label>`
      : `<p class="settings-note">This is a ${type} flag. Setting a value writes <code>${esc(entry.n)}</code> to ClientAppSettings.json.</p>`;
    const valueField = type === 'bool'
      ? `<label class="setup-field"><span>Value</span>
           <select class="opt-select" id="ffAddValue" style="width:100%">
             <option value="true">true</option><option value="false">false</option>
           </select></label>`
      : `<label class="setup-field"><span>Value</span>
           <input type="text" id="ffAddValue" value="${esc(ffDefaultValue(type))}" spellcheck="false" autocomplete="off" /></label>`;
    openModal(modalShell(
      { title: entry.n, description: needsPrefix ? 'Unknown type — pick how Roblox stores this flag.' : 'Add to your flags' },
      typeField + valueField,
      `<span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
       <button class="btn btn-primary" type="button" data-ff-confirm="1">Add flag</button>`
    ), 'ffAdd');
    state.ffPending = entry;
    const input = $('ffAddValue');
    if (input && input.tagName === 'INPUT') setTimeout(() => input.focus(), 30);
  }

  async function confirmAddFlag() {
    const entry = state.ffPending;
    if (!entry) return;
    let name = entry.n;
    if (entry.t === 'unknown' || !entry.t) {
      const type = ($('ffAddType') || {}).value || 'bool';
      name = (FF_PREFIX_FOR_TYPE[type] || 'DFFlag') + ffClean(entry.n);
    }
    const value = ($('ffAddValue') || {}).value ?? '';
    closeModal();
    await ffAddFlag(name, value);
  }

  function renderMyFlags() {
    const host = $('ffMyList');
    if (!host) return;
    const list = ffMyFlags();
    $('ffMyCount').textContent = plural(list.length, 'flag');
    const removeAll = $('ffRemoveAll');
    if (removeAll) removeAll.disabled = list.length === 0;
    if (!list.length) {
      host.innerHTML = '<p class="ff-empty">No flags yet. Search the full list below, or type a custom name above.</p>';
      return;
    }
    const query = (state.ff.myQuery || '').trim().toLowerCase();
    const visible = list
      .map((flag, index) => ({ flag, index }))
      .filter(({ flag }) => !query || flag.key.toLowerCase().includes(query));
    if (!visible.length) {
      host.innerHTML = '<p class="ff-empty">No flags match that filter.</p>';
      return;
    }
    host.innerHTML = visible.map(({ flag, index }) => {
      const type = ffTypeOf(flag.key);
      const tag = ffTag(flag.key);
      return `<div class="ff-my-row">
        <span class="ff-row-name" title="${esc(flag.key)}">${esc(flag.key)}<span class="ff-type-tag">${esc(type)}</span>${tag ? `<span class="ff-tag ${tag.cls}">${esc(tag.label)}</span>` : ''}</span>
        <input class="ff-value-input" data-ff-value="${index}" value="${esc(flag.value)}" spellcheck="false" aria-label="Value for ${esc(flag.key)}" />
        <button class="ff-remove" type="button" data-ff-remove="${index}" title="Remove flag" aria-label="Remove ${esc(flag.key)}">${icon('trash')}</button>
      </div>`;
    }).join('');
  }

  function ffFilteredCatalog() {
    const cat = state.ff.catalog;
    if (!cat || !Array.isArray(cat.flags)) return [];
    const q = state.ff.query.trim().toLowerCase();
    const type = state.ff.type;
    return cat.flags.filter((entry) => {
      if (type && entry.t !== type) return false;
      if (!q) return true;
      return entry.n.toLowerCase().includes(q) || ffClean(entry.n).toLowerCase().includes(q);
    });
  }

  function renderCatalogPage() {
    const host = $('ffResults');
    if (!host) return;
    const all = ffFilteredCatalog();
    const pages = Math.max(1, Math.ceil(all.length / FF_PAGE));
    if (state.ff.page >= pages) state.ff.page = pages - 1;
    if (state.ff.page < 0) state.ff.page = 0;
    const slice = all.slice(state.ff.page * FF_PAGE, state.ff.page * FF_PAGE + FF_PAGE);
    host.innerHTML = slice.length
      ? slice.map((entry) => {
          const added = ffIsAdded(entry.n);
          return `<div class="ff-result ${added ? 'is-added' : ''}">
            <span class="ff-row-name" title="${esc(entry.n)}">${esc(entry.n)}<span class="ff-type-tag">${esc(entry.t || 'unknown')}</span></span>
            <button class="chip ff-add" type="button" data-ff-add="${esc(entry.n)}" ${added ? 'disabled' : ''}>${added ? 'Added' : 'Add'}</button>
          </div>`;
        }).join('')
      : '<p class="ff-empty">No flags match that search.</p>';
    $('ffPageInfo').textContent = `${(state.ff.page * FF_PAGE + (slice.length ? 1 : 0)).toLocaleString()}–${(state.ff.page * FF_PAGE + slice.length).toLocaleString()} of ${all.length.toLocaleString()}`;
    $('ffPrev').disabled = state.ff.page <= 0;
    $('ffNext').disabled = state.ff.page >= pages - 1;
  }

  async function renderFastflags(reloadCatalog = true) {
    if (reloadCatalog) await loadFlagCatalog();
    const meta = $('ffCatalogMeta');
    if (meta) meta.innerHTML = ffCatalogMetaText();
    renderMyFlags();
    renderCatalogPage();
    loadHistory();
  }

  async function refreshFlagCatalog() {
    const button = $('ffRefreshCatalog');
    if (button) button.disabled = true;
    try {
      const data = await send('flags/refreshCatalog');
      state.flagsCatalog = data;
      state.ff.catalog = null;
      await loadFlagCatalog(true);
      state.ff.page = 0;
      await renderFastflags(false);
      toast('Flag list updated', data.message || `${(data.count || 0).toLocaleString()} flags.`);
    } catch (error) {
      toast('Could not update the flag list', error.message);
    } finally {
      if (button) button.disabled = false;
    }
  }

  async function writeFlagsNow() {
    const list = ffMyFlags();
    if (!list.length) {
      toast('No flags to write', 'Add at least one flag first.');
      return;
    }
    await ffSaveFlags(list, `${plural(list.length, 'flag')} written. They apply when Roblox launches with the FastFlags mod on.`);
  }

  function ffParseValue(text) {
    const value = String(text ?? '').trim();
    if (value.toLowerCase() === 'true') return true;
    if (value.toLowerCase() === 'false') return false;
    if (/^-?\d+$/.test(value)) return Number(value);
    if (/^-?\d+\.\d+$/.test(value)) return Number(value);
    return value;
  }

  function ffExportText() {
    const obj = {};
    ffMyFlags().forEach((flag) => { obj[flag.key] = ffParseValue(flag.value); });
    return JSON.stringify(obj, null, 2);
  }

  async function ffImport(mode) {
    const box = $('ffImportText');
    const text = box ? box.value.trim() : '';
    if (!text) {
      await ffImportFromFile(mode);
      return;
    }
    try {
      const data = await send('flags/importText', { text, merge: mode !== 'replace' });
      state.flags = data;
      renderFastflags(false);
      renderLaunch();
      box.value = '';
      const issues = Array.isArray(data.issues) ? data.issues : [];
      toast('Import done', (data.message || 'Flags imported.') + (issues.length ? ' ' + issues.join(' · ') : ''), issues.length ? 9000 : 5000);
    } catch (error) {
      toast('Import failed', error.message, 9000);
    }
  }

  function openClearAllFlags() {
    const count = ffMyFlags().length;
    if (!count) return;
    openModal(modalShell(
      { title: 'Remove all flags?', description: `${plural(count, 'flag')} will be cleared from your saved list and from the Roblox client file.` },
      '<p class="settings-note">This only clears Dragon Strap flags. Roblox itself is untouched, and you can re-add or re-import flags any time.</p>',
      `<span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
       <button class="btn btn-primary" type="button" data-ff-clear="1">Remove all flags</button>`
    ), 'ffClearAll');
  }

  async function ffClearAll() {
    try {
      const data = await send('flags/clear');
      state.flags = data;
      closeModal();
      renderFastflags(false);
      renderLaunch();
      toast('Flags cleared', data.message || 'All flags removed.');
    } catch (error) {
      toast('Could not clear flags', error.message);
    }
  }

  async function ffImportFromFile(mode = 'merge') {
    try {
      const picked = await send('flags/pickFile');
      if (!picked || picked.canceled) return;
      if (!picked.text) {
        toast('Import failed', 'That file had no readable text.');
        return;
      }
      const box = $('ffImportText');
      if (box) box.value = picked.text;
      await ffImport(mode);
    } catch (error) {
      toast('Import failed', error.message);
    }
  }

  async function ffExportToFile() {
    if (!ffMyFlags().length) {
      toast('Nothing to export', 'Add at least one flag first.');
      return;
    }
    try {
      const data = await send('flags/exportFile');
      if (data.canceled) return;
      toast('Exported', `${plural(data.count || 0, 'flag')} saved to ${data.path}`);
    } catch (error) {
      toast('Export failed', error.message);
    }
  }

  async function ffCopyJson() {
    const text = ffExportText();
    if (!ffMyFlags().length) {
      toast('Nothing to copy', 'Add at least one flag first.');
      return;
    }
    try {
      await navigator.clipboard.writeText(text);
      toast('Copied', `${plural(ffMyFlags().length, 'flag')} copied as JSON.`);
    } catch (error) {
      openModal(modalShell(
        { title: 'Your flags as JSON', description: 'Copy this into any other launcher.' },
        `<textarea class="import-area" readonly id="ffExportBox">${esc(text)}</textarea>`,
        `<span class="spacer"></span><button class="btn btn-primary" type="button" data-close="1">Close</button>`
      ), 'ffExport');
      const box = $('ffExportBox');
      if (box) { box.focus(); box.select(); }
    }
  }

  /* ------------------------------------------------- instances + catalog */

  function applyAppearance() {
    const ui = state.settingsUi || {};
    const content = document.querySelector('.content');
    if (content) {
      content.style.backgroundImage = ui.bgImage
        ? `url("https://assets.dragonstrap.local/${ui.bgImage}?v=${Date.now()}")`
        : '';
    }
    if (ui.fontFamily) {
      document.documentElement.style.setProperty('--font', `"${ui.fontFamily}", "Segoe UI Variable Text", "Segoe UI", sans-serif`);
    }
    document.body.style.zoom = ui.pageZoom ? String(ui.pageZoom / 100) : '';
  }

  async function loadInstances() {
    try {
      const data = await send('instances/list');
      state.instances = data.instances || [];
      try {
        const acc = await send('accounts/get');
        state.instancesAccounts = acc.accounts || [];
      } catch { state.instancesAccounts = []; }
      try {
        state.miSettings = await send('instances/settings');
      } catch { state.miSettings = null; }
      renderInstances();
      renderInstanceSelect();
      renderMiSettings();
    } catch { }
  }

  function requirePremiumUI() {
    if (state.premium && state.premium.active) return true;
    toast('Premium required', 'Multi-instance is a Premium feature. Activate a key in the Premium tab (owner plan unlocks it automatically).', 9000);
    setTab('premium');
    return false;
  }

  function miToggleOn(id) {
    const el = $(id);
    return Boolean(el && el.classList.contains('is-on'));
  }

  function setMiToggle(id, on) {
    const el = $(id);
    if (!el) return;
    el.classList.toggle('is-on', Boolean(on));
    el.setAttribute('aria-checked', String(Boolean(on)));
  }

  function renderMiSettings() {
    const s = state.miSettings;
    if (!s) return;
    const setNum = (id, value) => {
      const el = $(id);
      if (el && document.activeElement !== el) el.value = String(value == null ? 0 : value);
    };
    setNum('miMaxInstances', s.maxInstances);
    setNum('miLaunchDelay', s.launchDelaySec);
    setNum('miRelaunchDelay', s.relaunchDelaySec);
    setNum('miMaxRecent', s.maxRecentGames);
    setMiToggle('miAutoCookieRefreshToggle', s.autoCookieRefresh !== false);
    setMiToggle('miMultiRobloxToggle', s.multiRoblox !== false);
    renderMiRecents();
  }

  function renderMiRecents() {
    const host = $('miRecentList');
    if (!host) return;
    const places = (state.miSettings && state.miSettings.recentPlaces) || [];
    host.innerHTML = places.length
      ? `<span class="mi-recent-label">Recent:</span>` + places.map((p) =>
          `<button class="chip" type="button" data-mi-recent="${esc(p)}" title="Fill the join box with this place">${esc(p)}</button>`).join('')
      : '';
  }

  function renderInstanceSelect() {
    const sel = $('instanceSelect');
    if (!sel) return;
    const current = sel.value || 'main';
    const instances = state.instances || [];
    sel.innerHTML = instances.map((inst) => inst.main
      ? `<option value="main">Main instance</option>`
      : `<option value="${esc(inst.name)}">Instance: ${esc(inst.name)}</option>`).join('');
    if (instances.some((i) => (i.main ? 'main' : i.name) === current)) sel.value = current;
  }

  function instanceAccountOptions(inst) {
    const accounts = state.instancesAccounts || [];
    const current = Number(inst.accountUserId) || 0;
    return `<option value="0"${current === 0 ? ' selected' : ''}>No account — sign in here</option>` +
      accounts.map((a) => {
        const label = `${a.displayName || a.username} (@${a.username})`;
        return `<option value="${Number(a.userId)}"${Number(a.userId) === current ? ' selected' : ''}>${esc(label)}</option>`;
      }).join('');
  }

  function renderInstancesAccounts() {
    const host = $('instancesAccountsList');
    if (!host) return;
    const accounts = state.instancesAccounts || [];
    const count = $('instancesAccountsCount');
    if (count) count.textContent = String(accounts.length);
    host.innerHTML = accounts.length
      ? accounts.map((a) => {
          const label = `${a.displayName || a.username} (@${a.username})`;
          const checked = (state.miCheckedAccounts || []).includes(Number(a.userId));
          return `
            <div class="instance-row">
              <input class="mi-check" type="checkbox" data-acc-check="${esc(String(a.userId || ''))}" ${checked ? 'checked' : ''} aria-label="Select account ${esc(a.username || '')}" />
              <span class="instance-main">
                <strong>${esc(label)}${a.active ? ' <span class="ff-type-tag">active</span>' : ''}</strong>
                <span>User ID: ${esc(String(a.userId || ''))}${a.savedAt ? ` · saved ${esc(a.savedAt)}` : ''}</span>
              </span>
              <span class="mi-actions">
                <button class="chip" type="button" data-acc-use="${esc(String(a.userId || ''))}" title="Sign this account in on the main install">Use on main</button>
                <button class="chip chip-danger" type="button" data-acc-remove="${esc(String(a.userId || ''))}">Remove</button>
              </span>
            </div>`;
        }).join('')
      : '<p class="ff-empty">No saved Roblox accounts yet. Add one by cookie above, save the current login, or sign in inside an instance and press Save login on it.</p>';
  }

  function renderInstances() {
    const host = $('instancesList');
    const count = $('instancesCount');
    const instances = state.instances || [];
    if (count) count.textContent = String(instances.filter((i) => !i.main).length);
    if (host) {
      host.innerHTML = instances.length
        ? instances.map((inst) => {
            const runningBadge = inst.running ? ` <span class="badge badge-running">Running${inst.pid ? ` · ${esc(String(inst.pid))}` : ''}</span>` : '';
            const accountNote = !inst.main && inst.accountName ? ' · ' + esc(inst.accountName) : '';
            if (inst.main) {
              return `
                <div class="instance-row">
                  <span class="instance-main">
                    <strong>${esc(inst.name)} <span class="ff-type-tag">default</span>${runningBadge}</strong>
                    <span>${esc(inst.folder || '')}${inst.versionPath ? ' · ' + esc(inst.versionPath) : ''}</span>
                  </span>
                  <span class="badge">Current install</span>
                </div>`;
            }
            const checked = (state.miCheckedInstances || []).includes(inst.name);
            return `
          <div class="instance-row">
            <input class="mi-check" type="checkbox" data-inst-check="${esc(inst.name)}" ${checked ? 'checked' : ''} aria-label="Select instance ${esc(inst.name)}" />
            <span class="instance-main">
              <strong>${esc(inst.name)}${runningBadge}</strong>
              <span>${esc(inst.folder || '')}${inst.versionPath ? ' · ' + esc(inst.versionPath) : ''}${accountNote}</span>
            </span>
            <label class="mi-relaunch" title="Bring this client back after the relaunch delay when it closes or crashes">
              <input type="checkbox" data-inst-relaunch="${esc(inst.name)}" ${inst.autoRelaunch ? 'checked' : ''} /> Auto-relaunch
            </label>
            <select class="opt-select" data-inst-account="${esc(inst.name)}" aria-label="Account for ${esc(inst.name)}" title="Account used when this instance launches">${instanceAccountOptions(inst)}</select>
            <span class="mi-actions">
              <button class="chip" type="button" data-inst-launch="${esc(inst.name)}">Launch</button>
              <button class="chip" type="button" data-inst-close="${esc(inst.name)}" title="Close this instance client">Close</button>
              <button class="chip" type="button" data-inst-capture="${esc(inst.name)}" title="Save the login currently signed in inside this instance">Save login</button>
              <button class="chip chip-danger" type="button" data-inst-delete="${esc(inst.name)}">Delete</button>
            </span>
          </div>`;
          }).join('')
        : '<p class="ff-empty">No instances yet. Create one to run another Roblox account at the same time.</p>';
    }
    renderInstancesAccounts();
  }

  async function loadCatalog(force = false) {
    if (state.catalogLoaded && !force) return;
    const host = $('catalogGrid');
    if (!host) return;
    try {
      const data = await send('catalog/search', { category: 10, keyword: '' });
      state.catalogLoaded = true;
      const items = data.items || [];
      host.innerHTML = items.length
        ? items.map((item) => `
          <a class="catalog-card" href="https://www.roblox.com/catalog/${esc(item.id)}" target="_blank" rel="noreferrer noopener">
            <img src="${esc(item.thumbnail || `https://www.roblox.com/asset-thumbnail/image?assetId=${esc(item.id)}&width=150&height=150&format=png`)}" alt="" loading="lazy" />
            <strong>${esc(item.name)}</strong>
            <span>${esc(item.creator || '')}</span>
            <span class="catalog-price">${item.priceStatus === 'Free' || !item.price ? 'Free' : `R$ ${formatCount(item.price)}`}</span>
            <span>${esc(item.itemType || '')}</span>
          </a>`).join('')
        : '<p class="ff-empty">Catalog is empty right now.</p>';
    } catch (error) {
      host.innerHTML = `<p class="ff-empty">${esc(error.message)}</p>`;
    }
  }

  /* ------------------------------------------------------- latest version */

  async function loadLatestVersion() {
    const info = $('latestVersionInfo');
    const detail = $('latestVersionDetail');
    const installBtn = $('versionsInstallBtn');
    try {
      const data = await send('versions/latest');
      state.latestVersion = data;
      if (info) info.textContent = data.installed
        ? `${data.guid} · installed`
        : `${data.guid} · not installed`;
      if (detail) detail.textContent = data.installed
        ? `You are on the latest published build (${data.version || data.guid}). Older installed versions stay selectable above.`
        : `Roblox has published ${data.guid} (${data.version || ''}) and it is not installed yet. Install it, then Rescan and select it above.`;
      if (installBtn) installBtn.hidden = Boolean(data.installed);
    } catch (error) {
      if (info) info.textContent = 'Could not check';
      if (detail) detail.textContent = error.message;
    }
  }

  /* ---------------------------------------------------------- flag history */

  async function loadHistory() {
    const host = $('ffHistoryList');
    if (!host) return;
    try {
      const data = await send('flags/history');
      const items = data.items || [];
      const count = $('ffHistoryCount');
      if (count) count.textContent = plural(items.length, 'snapshot');
      host.innerHTML = items.length
        ? items.map((entry) => `
          <div class="ff-my-row" style="grid-template-columns:minmax(0,1.4fr) auto">
            <span class="ff-row-name">${esc(entry.ts)}<span class="ff-type-tag">${esc(entry.count)} flags</span></span>
            <button class="chip" type="button" data-history-restore="${esc(entry.index)}">Restore</button>
          </div>`).join('')
        : '<p class="ff-empty">No history yet. Changes snapshot automatically before they are saved.</p>';
    } catch { }
  }

  function ffTag(name) {
    if (/Graphics|Texture|Render|MSAA|Quality|Shadow|Vulkan|OpenGL|D3D|FSR/i.test(name)) return { label: 'Graphics', cls: 'ff-tag-graphics' };
    if (/Fps|Grass|LOD|Memory|Streaming|Physics|Telemetry|CSGLevelOfDetail/i.test(name)) return { label: 'Performance', cls: 'ff-tag-performance' };
    if (/Disable|Fix|Patch/i.test(name)) return { label: 'Fix', cls: 'ff-tag-fix' };
    return null;
  }

  /* --------------------------------------------------------------- premium */

  function renderPremium() {
    const premium = state.premium || { active: false, plan: 'none' };
    const status = $('premiumStatus');
    const detail = $('premiumDetail');
    const deactivate = $('premiumDeactivate');
    const badge = $('premiumBadge');
    const isOwner = premium.plan === 'owner';
    if (badge) badge.hidden = !premium.active;
    if (status) status.textContent = isOwner
      ? 'Owner plan — all features unlocked'
      : premium.active
        ? `Premium active${premium.keySuffix ? ` (key …${premium.keySuffix})` : ''}`
        : 'Free plan';
    if (detail) detail.textContent = isOwner
      ? "selcouth's PC — every feature, including multi-instance, is unlocked with no key needed."
      : premium.active
        ? 'Premium is active on this PC: multi-instance is unlocked. Thanks for supporting selcouth.'
        : "Free plan: mods, 19,000+ FastFlags with live apply, setups, optimize and private-server joins. Multi-instance is Premium-only — activate a key or run on selcouth's PC.";
    if (deactivate) deactivate.hidden = premium.active && !isOwner;
    const multiState = $('premiumMultiState');
    if (multiState) multiState.textContent = premium.active ? 'Unlocked' : 'Locked — activate Premium';
    const note = $('instancesPremiumNote');
    if (note) note.classList.toggle('is-locked', !premium.active);
    const locked = !premium.active;
    const lockEl = $('instancesLock');
    if (lockEl) lockEl.hidden = !locked;
    const content = $('instancesContent');
    if (content) {
      content.classList.toggle('is-locked', locked);
      if (locked) content.setAttribute('inert', '');
      else content.removeAttribute('inert');
    }
  }

  /* ------------------------------------------- settings: behavior/extras */

  function applyAccent(hex) {
    // Old red/gold defaults are remapped to the black-velvet accent.
    if (hex === '#c93b30' || hex === '#ff4a3a' || hex === '#ff4d3a') hex = '#a855f7';
    if (hex === '#c9a24d') hex = '#d6a7ff';
    if (hex && /^#[0-9a-f]{6}$/i.test(hex)) {
      document.documentElement.style.setProperty('--ember', hex);
      document.documentElement.style.setProperty('--gold', hex);
    }
  }

  function renderGreeting() {
    const el = $('launchGreeting');
    if (!el) return;
    const hour = new Date().getHours();
    el.textContent =
      hour >= 5 && hour < 12 ? 'Good morning.' :
      hour >= 12 && hour < 17 ? 'Good afternoon.' :
      'Good evening.';
  }

  // Keep the greeting in step with the PC clock while the app stays open.
  setInterval(renderGreeting, 30000);

  function renderSettingsUi() {
    const ui = state.settingsUi || {};
    document.querySelectorAll('[data-setting-toggle]').forEach((button) => {
      const on = Boolean(ui[button.dataset.settingToggle]);
      button.classList.toggle('is-on', on);
      button.setAttribute('aria-checked', String(on));
    });
    const accent = $('accentColor');
    if (accent && ui.accent) accent.value = ui.accent;
    const pre = $('preLaunchCmd');
    if (pre && document.activeElement !== pre) pre.value = ui.preLaunchCmd || '';
    const post = $('postLaunchCmd');
    if (post && document.activeElement !== post) post.value = ui.postLaunchCmd || '';
    const modsTarget = $('modsTargetSelect');
    if (modsTarget && ui.modsTarget) modsTarget.value = ui.modsTarget;
    const cpuLimit = $('cpuLimitSelect');
    if (cpuLimit) cpuLimit.value = String(ui.cpuLimit || 0);
    const zoom = $('pageZoomSelect');
    if (zoom) zoom.value = String(ui.pageZoom || 100);
    const font = $('fontFamilyInput');
    if (font && document.activeElement !== font) font.value = ui.fontFamily || '';
    renderServerLinks();
  }

  async function setSetting(key, value) {
    try {
      const data = await send('settings/set', { key, value });
      state.settingsUi = data;
      if (key === 'accent') applyAccent(data.accent);
      renderSettingsUi();
      return data;
    } catch (error) {
      toast('Could not save setting', error.message, 9000);
      renderSettingsUi();
      return null;
    }
  }

  async function loadGlobalSettings() {
    const host = $('globalList');
    if (!host) return;
    try {
      const data = await send('globalSettings/list');
      const pathEl = $('globalPath');
      if (pathEl) pathEl.textContent = data.path || '';
      const entries = data.entries || [];
      host.innerHTML = entries.length
        ? entries.map((entry) => `
          <div class="global-row">
            <span class="ff-row-name" title="${esc(entry.name)}">${esc(entry.name)}<span class="ff-type-tag">${esc(entry.kind)}</span></span>
            <input class="ff-value-input" data-global-value="${esc(entry.name)}" value="${esc(entry.value)}" spellcheck="false" aria-label="Value for ${esc(entry.name)}" />
            <button class="chip" type="button" data-global-save="${esc(entry.name)}">Save</button>
          </div>`).join('')
        : '<p class="ff-empty">No editable entries found. Launch Roblox once to create the file.</p>';
    } catch (error) {
      host.innerHTML = `<p class="ff-empty">${esc(error.message)}</p>`;
    }
  }

  /* ------------------------------------------------------ profile extras */

  function avatarStack(host, items) {
    if (!host) return;
    host.innerHTML = (items || []).slice(0, 8).map((item) => item.headshot
      ? `<img src="${esc(item.headshot)}" alt="" loading="lazy" />`
      : '').join('');
  }

  function renderProfileExtras() {
    const extras = state.extras;
    const preview = extras ? extras.preview : null;
    const stacks = $('socialStacks');
    if (stacks) stacks.hidden = !preview;
    if (preview) {
      avatarStack($('stackFriends'), preview.friends);
      avatarStack($('stackFollowers'), preview.followers);
      avatarStack($('stackFollowing'), preview.following);
    }

    const wearing = $('wearingGrid');
    if (wearing) {
      const items = extras ? extras.wearing || [] : [];
      $('wearingCount').textContent = items.length ? plural(items.length, 'item') : '';
      wearing.innerHTML = items.length
        ? items.map((item) => `
          <div class="wear-card">
            <img src="${esc(item.thumbnail)}" alt="" loading="lazy" />
            <strong title="${esc(item.name || item.id)}">${esc(item.name || `Item ${item.id}`)}</strong>
            <span>${esc(item.itemType || 'Avatar item')}</span>
          </div>`).join('')
        : '<p class="ff-empty">Nothing wearable reported for this account.</p>';
    }

    const favHost = $('favGames');
    if (favHost) {
      const favs = extras ? extras.favorites || [] : [];
      $('favCount').textContent = favs.length ? `${favs.length} on Roblox` : '';
      favHost.innerHTML = favs.length
        ? favs.map((game) => `
          <button class="acc-game" type="button" data-acc-place="${esc(game.placeId)}" title="Browse servers">
            ${game.icon ? `<img src="${esc(game.icon)}" alt="" loading="lazy" />` : '<span class="home-friend-thumb">?</span>'}
            <span class="acc-game-main"><strong>${esc(game.name)}</strong><span>${esc([game.creator, game.visits ? `${formatCount(game.visits)} visits` : ''].filter(Boolean).join(' · '))}</span></span>
          </button>`).join('')
        : '<p class="ff-empty">No favorites found.</p>';
    }

    const createdHost = $('createdGames');
    if (createdHost) {
      const created = extras ? extras.created || [] : [];
      $('createdCount').textContent = created.length ? plural(created.length, 'experience') : '';
      createdHost.innerHTML = created.length
        ? created.map((game) => `
          <button class="acc-game" type="button" data-acc-place="${esc(game.placeId)}" title="Browse servers">
            ${game.icon ? `<img src="${esc(game.icon)}" alt="" loading="lazy" />` : '<span class="home-friend-thumb">?</span>'}
            <span class="acc-game-main"><strong>${esc(game.name)}</strong><span>${esc([game.playing ? `${formatCount(game.playing)} playing` : '', game.visits ? `${formatCount(game.visits)} visits` : ''].filter(Boolean).join(' · '))}</span></span>
          </button>`).join('')
        : '<p class="ff-empty">This account has not created any experiences yet.</p>';
    }

    const groupsHost = $('profileGroups');
    if (groupsHost) {
      const groups = extras ? extras.groups || [] : [];
      $('commCount').textContent = groups.length ? plural(groups.length, 'joined') : '';
      groupsHost.innerHTML = groups.length
        ? groups.map((group) => `
          <div class="comm-card">
            ${group.emblem ? `<img src="${esc(group.emblem)}" alt="" loading="lazy" />` : '<span class="home-friend-thumb">?</span>'}
            <span><strong>${esc(group.name)}</strong><span>${esc(group.members ? `${formatCount(group.members)} members` : '')}</span></span>
          </div>`).join('')
        : '<p class="ff-empty">No communities to show.</p>';
    }
  }

  async function loadAboutApp() {
    const planEl = $('aboutPlan');
    const versionEl = $('aboutVersion');
    if (versionEl && state.app && state.app.version) versionEl.textContent = 'v' + state.app.version;
    try {
      const data = await send('license/status');
      if (planEl) {
        planEl.textContent = data.plan === 'owner'
          ? 'Owner plan (selcouth) — lifetime, no key needed on this PC'
          : data.licensed
            ? `Licensed${data.expires && data.expires !== 'never' ? ` · expires ${data.expires}` : ' · permanent'}`
            : 'No active license on this PC';
      }
    } catch {
      if (planEl) planEl.textContent = 'Could not check license status.';
    }
  }

  async function loadExtras(userId) {
    if (!userId) return;
    try {
      state.extras = await send('accounts/extras', { userId });
      renderProfileExtras();
      renderProfile();
    } catch (error) {
      // Extras are best-effort; the core profile still renders.
    }
  }

  /* ------------------------------------------------------------- servers */

  function parsePlaceId(text) {
    const value = String(text || '').trim();
    if (/^\d+$/.test(value)) return value;
    const match = value.match(/games\/(\d+)/);
    return match ? match[1] : '';
  }

  function renderServers() {
    const host = $('serversList');
    if (!host) return;
    const items = state.servers.items || [];
    const filter = (state.servers.filter || '').trim().toLowerCase();
    const visible = filter
      ? items.filter((s) => s.jobId.toLowerCase().includes(filter))
      : items;
    const meta = $('serversMeta');
    if (meta && state.servers.placeId) {
      meta.textContent = `${plural(items.length, 'server')} for place ${state.servers.placeId}${filter ? ` · ${visible.length} matching filter` : ''}`;
    }
    if (!items.length) return;
    host.innerHTML = visible.length
      ? visible.map((server) => `
        <article class="rail-item">
          <span class="rail-item-main" style="flex:1;min-width:0">
            <span class="server-job">${esc(server.jobId)}</span>
            <span class="rail-item-meta">${esc(server.playing)} / ${esc(server.maxPlayers)} players${server.fps ? ` · ${Math.round(server.fps)} fps` : ''}${server.ping ? ` · ${esc(server.ping)} ms` : ''}</span>
          </span>
          <button class="btn btn-primary btn-sm rail-action" type="button" data-server-join="${esc(server.jobId)}">Join</button>
        </article>`).join('')
      : '<p class="rail-empty">No servers match that filter.</p>';
  }

  async function loadServers() {
    const input = $('serversPlaceInput');
    const placeId = parsePlaceId(input ? input.value : '');
    if (!placeId) {
      toast('Place needed', 'Paste a place ID or a roblox.com/games link first.');
      return;
    }
    const host = $('serversList');
    if (host) host.innerHTML = '<p class="rail-empty">Asking Roblox for servers…</p>';
    const refresh = $('serversRefreshBtn');
    if (refresh) refresh.hidden = false;
    try {
      const data = await send('servers/list', { placeId: Number(placeId) });
      state.servers.placeId = placeId;
      state.servers.items = data.items || [];
      renderServers();
      if (!state.servers.items.length) {
        toast('No public servers', 'Roblox returned no public servers for that place right now.');
      }
    } catch (error) {
      if (host) host.innerHTML = `<p class="rail-empty">${esc(error.message)}</p>`;
    }
  }

  async function joinServer(placeId, jobId) {
    try {
      const url = `https://www.roblox.com/games/${placeId}/?jobId=${encodeURIComponent(jobId)}`;
      const data = await send('launch/join', { url, instance: currentInstance() });
      toast('Joining server', data.placeId ? `Opening place ${data.placeId} on that server.` : 'Opening that server.');
    } catch (error) {
      toast('Join failed', error.message, 9000);
    }
  }

  /* --------------------------------------------------------- account chip */

  async function refreshAccountChip() {
    try {
      const data = await send('accounts/get');
      state.accountsData = state.accountsData && state.accountsData.profile
        ? state.accountsData
        : data;
      const accounts = data.accounts || [];
      const active = accounts.find((a) => a.userId === data.activeUserId)
        || accounts.find((a) => a.userId === data.signedInId)
        || null;
      const profile = state.accountsData && state.accountsData.profile;
      const nameEl = $('accountChipText');
      const imgEl = $('accountChipImg');
      const display = profile ? (profile.displayName || profile.username) : active ? (active.displayName || active.username) : '';
      if (nameEl) nameEl.textContent = display || 'Account';
      const picture = profile ? (profile.headshot || profile.bust || '') : active ? (active.headshot || '') : '';
      if (imgEl) {
        imgEl.hidden = !picture;
        if (picture && imgEl.getAttribute('src') !== picture) imgEl.src = picture;
      }
      renderAccountMenu(data, active, profile);
    } catch { }
  }

  function renderAccountMenu(data, active, profile) {
    const nameEl = $('accountPopName');
    const handleEl = $('accountPopHandle');
    const imgEl = $('accountPopImg');
    const initialsEl = $('accountPopText');
    const display = profile ? (profile.displayName || profile.username) : active ? (active.displayName || active.username) : '';
    if (nameEl) nameEl.textContent = display || 'Not signed in';
    if (handleEl) handleEl.textContent = profile
      ? `@${profile.username}`
      : active ? `@${active.username}` : 'Sign in to Roblox once, then save the account.';
    const picture = profile ? (profile.headshot || profile.bust || '') : active ? (active.headshot || '') : '';
    if (imgEl) {
      imgEl.hidden = !picture;
      if (picture && imgEl.getAttribute('src') !== picture) imgEl.src = picture;
    }
    if (initialsEl) {
      initialsEl.hidden = Boolean(picture);
      initialsEl.textContent = display ? initials(display) : '?';
    }
    const list = $('accountSwitchList');
    if (!list) return;
    const accounts = data.accounts || [];
    list.innerHTML = accounts.length
      ? accounts.map((account) => `
        <div class="account-switch-row">
          ${account.headshot ? `<img src="${esc(account.headshot)}" alt="" loading="lazy" />` : '<span class="home-friend-thumb">?</span>'}
          <span class="account-main"><strong>${esc(account.displayName || account.username)}</strong><span>@${esc(account.username)}</span></span>
          ${account.userId === data.activeUserId
            ? '<span class="badge">Current</span>'
            : `<button class="chip chip-inline" type="button" data-account-switch="${esc(account.userId)}">Switch</button>`}
        </div>`).join('')
      : '<p class="rail-empty" style="padding:4px 8px">No saved accounts yet.</p>';
  }

  function renderServerLinks() {
    const host = $('serverLinksList');
    if (!host) return;
    const links = (state.settingsUi && state.settingsUi.serverLinks) || [];
    host.innerHTML = links.length
      ? links.map((link) => `
        <article class="rail-item">
          <span class="rail-item-main" style="flex:1;min-width:0">
            <span class="server-link-name">${esc(link.name || 'Server link')}</span>
            <span class="rail-item-meta server-job">${esc(link.url)}</span>
          </span>
          <button class="btn btn-primary btn-sm rail-action" type="button" data-serverlink-join="${esc(link.url)}">Join</button>
          <button class="chip chip-danger rail-action" type="button" data-serverlink-remove="${esc(link.url)}">Delete</button>
        </article>`).join('')
      : '';
  }

  /* ----------------------------------------------------------------- updates */

  function showUpdatePill(info) {
    if (!info || !info.version) return;
    state.pendingUpdate = info;
    state.updatePromptedFor = info.version;
    const pill = $('updateAvailableBtn');
    if (!pill) return;
    const ver = $('updateAvailableVer');
    if (ver) ver.textContent = 'v' + info.version + ' ready — tap to update';
    const act = $('updateAvailableAction');
    if (act && !state.updateInstalling) act.textContent = 'Update';
    pill.hidden = false;
  }

  function hideUpdatePill() {
    const pill = $('updateAvailableBtn');
    if (pill) pill.hidden = true;
  }

  function openUpdateModal(info, force = false) {
    if (!info || !info.version) return;
    if (!force && state.updatePromptedFor === info.version) return;
    state.updatePromptedFor = info.version;
    state.pendingUpdate = info;
    openModal(modalShell(
      { title: `Updating to Dragon Strap ${info.version}`, description: 'One-click update: download, install, restart.' },
      `${info.notes ? `<p class="settings-note">${esc(info.notes)}</p>` : ''}
       <p class="settings-note" id="updateStatus">Downloading inside Dragon Strap, then the installer runs and the app restarts automatically.</p>
       <div class="update-bar" aria-hidden="true"><i id="updateBarFill"></i></div>`,
      `<span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Later</button>
       <button class="btn btn-primary" type="button" disabled>Updating…</button>`
    ), 'update');
  }

  async function startUpdateInstall() {
    if (state.updateInstalling) return;
    const info = state.pendingUpdate || {};
    if (!info.url || !info.version) { toast('Update failed', 'No update info yet — use Check for updates in About.'); return; }
    state.updateInstalling = true;
    openUpdateModal(info, true);
    const status = $('updateStatus');
    const fill = $('updateBarFill');
    const pillBtn = $('updateAvailableBtn');
    const pillAct = $('updateAvailableAction');
    if (pillBtn) pillBtn.disabled = true;
    if (pillAct) pillAct.textContent = '0%';
    if (status) status.textContent = 'Downloading update… 0%';
    if (fill) fill.style.width = '0%';
    try {
      const data = await send('update/install', { url: info.url || '', version: info.version || '' });
      if (status) status.textContent = data.message || 'Downloading…';
      else toast('Updating', data.message || 'Downloading the update.');
      if (!bridge) {
        // Browser preview (mock backend): animate to completion.
        let pct = 0;
        const timer = setInterval(() => {
          pct = Math.min(100, pct + 9);
          const f = $('updateBarFill');
          const s = $('updateStatus');
          const a = $('updateAvailableAction');
          if (f) f.style.width = pct + '%';
          if (s) s.textContent = pct >= 100 ? 'Opening installer… (preview)' : `Downloading update… ${pct}%`;
          if (a) a.textContent = pct >= 100 ? 'Restarting…' : pct + '%';
          if (pct >= 100) {
            clearInterval(timer);
            state.updateInstalling = false;
            toast('Update ready', 'Preview complete — the real app opens the installer here.');
          }
        }, 110);
      }
    } catch (error) {
      state.updateInstalling = false;
      if (status) status.textContent = error.message;
      if (pillBtn) pillBtn.disabled = false;
      if (pillAct) pillAct.textContent = 'Update';
      toast('Update failed', error.message, 9000);
    }
  }

  async function checkForUpdates(manual = false) {
    try {
      const data = await send('update/check');
      if (data.available) {
        showUpdatePill({ version: data.latest, notes: data.notes, url: data.url });
        if (manual) toast('Update available', `Dragon Strap ${data.latest} is ready — click "Update available" above your profile to install it in one click.`);
      } else {
        hideUpdatePill();
        if (manual) {
          toast('Up to date', data.error
            ? `Could not check right now (${data.current}).`
            : `Dragon Strap ${data.current} is the latest version.`);
        } else if (data.error && !state.updateRetried) {
          // Launch-time check hit a network hiccup: retry once shortly after.
          state.updateRetried = true;
          setTimeout(() => checkForUpdates(false), 20000);
        }
      }
      return data;
    } catch (error) {
      if (manual) toast('Update check failed', error.message, 9000);
      else if (!state.updateRetried) {
        state.updateRetried = true;
        setTimeout(() => checkForUpdates(false), 20000);
      }
      return null;
    }
  }

  /* --------------------------------------------------------- settings UI */

  function renderPaths() {
    $('pathMods').textContent = state.paths.mods || '—';
    $('pathFlags').textContent = state.paths.flags || '—';
    $('pathAppData').textContent = state.paths.appData || '—';
  }

  async function openFolder(which, productId = '') {
    try {
      await send('settings/openFolder', { which, id: productId });
    } catch (error) {
      toast('Could not open the folder', error.message);
    }
  }

  /* -------------------------------------------------------------- modals */

  function openModal(html, kind, modId = null) {
    const root = $('modalRoot');
    root.innerHTML = html;
    root.hidden = false;
    state.modal = { kind, modId };
  }

  function closeModal() {
    const root = $('modalRoot');
    root.hidden = true;
    root.innerHTML = '';
    state.modal = null;
    state.flagQuery = '';
  }

    const modalShell = (mod, body, footer, options = {}) => `
    <div class="modal-overlay">
      <div class="modal ${options.wide ? 'is-wide' : ''}" role="dialog" aria-modal="true"
           aria-label="${esc(mod.title)}">
        <div class="modal-head">
          <div>
            <h3>${esc(mod.title)}</h3>
            <p>${esc(mod.description)}</p>
          </div>
          <button class="modal-x" type="button" data-close="1" aria-label="Close">${icon('close')}</button>
        </div>
        <div class="modal-body">${body}</div>
        <div class="modal-foot">${footer}</div>
      </div>
    </div>`;

  async function pickAsset() {
    const modId = state.settings ? state.settings.modId : null;
    if (!modId || state.settings.kind !== 'asset') return;
    try {
      const data = await send('mods/pickAsset', { id: modId });
      if (data.mods) state.mods = data.mods;
      renderMods(false);
      if (data.canceled) return;
      if (!state.settings || state.settings.modId !== modId) return;
      renderAssetSettings(modId);
      const mod = state.mods.find((entry) => entry.id === modId);
      toast('File added', `${mod ? mod.title : 'Mod'} uses ${mod && mod.asset ? mod.asset.file : 'your file'} from now on.`);
    } catch (error) {
      toast('Could not import the file', error.message);
    }
  }

  async function clearAsset() {
    const modId = state.settings ? state.settings.modId : null;
    if (!modId) return;
    try {
      const data = await send('mods/clearAsset', { id: modId });
      if (data.mods) state.mods = data.mods;
      renderMods(false);
      if (!state.settings || state.settings.modId !== modId) return;
      renderAssetSettings(modId);
      toast('File removed', 'The mod no longer replaces any file.');
    } catch (error) {
      toast('Could not remove the file', error.message);
    }
  }

  function renderFlagRows() {
    const host = $('flagRows');
    if (!host) return;
    const query = state.flagQuery.trim().toLowerCase();
    const rows = state.draftFlags
      .map((flag, index) => ({ flag, index }))
      .filter(({ flag }) => !query || flag.key.toLowerCase().includes(query));

    host.innerHTML = rows.length
      ? rows.map(({ flag, index }) => `
        <div class="flag-row">
          <input class="flag-key" data-flag-key="1" data-index="${index}" value="${esc(flag.key)}"
                 placeholder="FFlagName" spellcheck="false" aria-label="Flag name" />
          <input class="flag-value" data-flag-value="1" data-index="${index}" value="${esc(flag.value)}"
                 placeholder="true" spellcheck="false" aria-label="Flag value" />
          <button class="icon-btn-xs" type="button" data-flag-delete="${index}"
                  title="Delete flag" aria-label="Delete flag">${icon('trash')}</button>
        </div>`).join('')
      : '<div class="flags-empty">No flags yet. Add your first one below.</div>';

    const counter = $('flagCounter');
    if (counter) counter.textContent = plural(state.draftFlags.length, 'flag');
  }

  /* --------------------------------------------------- preset fast flags */

  // The flag names Velostrap and Bloxstrap keep as presets, plus the ones the
  // Optimization page writes. Roblox only honours allowlisted flags, so a preset
  // can still be refused: the Optimization page reports which ones were taken.
  const FLAG_PRESETS = [
    { id: 'vulkan', group: 'Rendering', label: 'Vulkan renderer',
      flags: [{ key: 'FFlagDebugGraphicsPreferVulkan', value: 'True' }] },
    { id: 'opengl', group: 'Rendering', label: 'OpenGL renderer',
      flags: [{ key: 'FFlagDebugGraphicsPreferOpenGL', value: 'True' }] },
    { id: 'd3d11', group: 'Rendering', label: 'Direct3D 11 renderer',
      flags: [{ key: 'FFlagDebugGraphicsPreferD3D11', value: 'True' }] },
    { id: 'msaa4', group: 'Rendering', label: 'Anti-aliasing 4x',
      flags: [{ key: 'FIntDebugForceMSAASamples', value: '4' }] },
    { id: 'msaa1', group: 'Rendering', label: 'Anti-aliasing 1x',
      flags: [{ key: 'FIntDebugForceMSAASamples', value: '1' }] },
    { id: 'quality1', group: 'Rendering', label: 'Graphics quality 1',
      flags: [{ key: 'DFIntDebugFRMQualityLevelOverride', value: '1' }] },
    { id: 'quality10', group: 'Rendering', label: 'Graphics quality 10',
      flags: [{ key: 'DFIntDebugFRMQualityLevelOverride', value: '10' }] },
    { id: 'textureFull', group: 'Rendering', label: 'Texture quality: full detail',
      flags: [{ key: 'FIntTextureStreamingFidelityBudgetPercent', value: '100' }] },
    { id: 'textureLow', group: 'Rendering', label: 'Texture quality: lowest',
      flags: [{ key: 'FIntTextureStreamingFidelityBudgetPercent', value: '0' }] },
    { id: 'fps240', group: 'Performance', label: 'FPS cap 240',
      flags: [{ key: 'DFIntTaskSchedulerTargetFps', value: '240' }] },
    { id: 'fps60', group: 'Performance', label: 'FPS cap 60',
      flags: [{ key: 'DFIntTaskSchedulerTargetFps', value: '60' }] },
    { id: 'grass', group: 'Performance', label: 'Hide terrain grass',
      flags: [{ key: 'FIntFRMMinGrassDistance', value: '0' },
              { key: 'FIntFRMMaxGrassDistance', value: '0' }] },
    { id: 'lod', group: 'Performance', label: 'Mesh detail distance',
      flags: [{ key: 'DFIntCSGLevelOfDetailSwitchingDistance', value: '100' },
              { key: 'DFIntCSGLevelOfDetailSwitchingDistanceL12', value: '200' },
              { key: 'DFIntCSGLevelOfDetailSwitchingDistanceL23', value: '300' },
              { key: 'DFIntCSGLevelOfDetailSwitchingDistanceL34', value: '400' }] },
    { id: 'fpsCounter', group: 'Interface', label: 'FPS counter',
      flags: [{ key: 'FFlagDebugDisplayFPS', value: 'True' }] },
    { id: 'dpiscale', group: 'Interface', label: 'Ignore Windows display scaling',
      flags: [{ key: 'DFFlagDisableDPIScale', value: 'True' }] },
    { id: 'altenter', group: 'Interface', label: 'Manual Alt+Enter fullscreen',
      flags: [{ key: 'FFlagHandleAltEnterFullscreenManually', value: 'True' }] },
    { id: 'skygray', group: 'Interface', label: 'Flat grey sky',
      flags: [{ key: 'FFlagDebugSkyGray', value: 'True' }] },
  ];

  function renderPresetRows() {
    const host = $('presetRows');
    if (!host) return;

    const query = (state.presetQuery || '').trim().toLowerCase();
    const matches = FLAG_PRESETS.filter((preset) => !query
      || preset.label.toLowerCase().includes(query)
      || preset.group.toLowerCase().includes(query)
      || preset.flags.some((flag) => flag.key.toLowerCase().includes(query)));

    if (!matches.length) {
      host.innerHTML = '<div class="flags-empty">No preset matches that name.</div>';
      return;
    }

    const groups = new Map();
    matches.forEach((preset) => {
      if (!groups.has(preset.group)) groups.set(preset.group, []);
      groups.get(preset.group).push(preset);
    });

    host.innerHTML = Array.from(groups.entries()).map(([group, presets]) => `
      <div class="preset-group-head">${esc(group)}</div>
      ${presets.map(presetRow).join('')}`).join('');
  }

  function presetRow(preset) {
    const added = preset.flags.every((flag) => state.draftFlags.some(
      (draft) => draft.key.toLowerCase() === flag.key.toLowerCase()));
    const values = preset.flags.map((flag) => `${flag.key} = ${flag.value}`).join(' · ');
    return `
      <button class="preset-row${added ? ' is-added' : ''}" type="button"
              data-preset="${esc(preset.id)}">
        <span class="preset-main">
          <strong>${esc(preset.label)}</strong>
          <code>${esc(values)}</code>
        </span>
        <span class="preset-add">${added ? 'Added' : 'Add'}</span>
      </button>`;
  }

  function openFlagPresets() {
    state.presetQuery = '';
    const body = `
      <label class="search flags-presets-search">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6"
             stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="6" />
          <path d="m16 16 4 4" /></svg>
        <input type="search" data-preset-search="1" placeholder="Search preset flags..."
               autocomplete="off" spellcheck="false" aria-label="Search preset flags" />
      </label>
      <div class="preset-list" id="presetRows"></div>
      <p class="settings-note">Each preset adds its flags to your list with the value shown.
        Roblox still only reads allowlisted flags, and the Optimization page tells you which
        ones your client took on its last run.</p>`;
    openModal(modalShell(
      { title: 'Preset flags', description: 'Known flags, one click away, like Velostrap.' },
      body,
      `<span class="spacer"></span>
       <button class="btn btn-primary" type="button" data-close="1">Done</button>`,
      { wide: true }
    ), 'flagsPresets');
    renderPresetRows();
  }

  function addPresetFlags(id) {
    const preset = FLAG_PRESETS.find((entry) => entry.id === id);
    if (!preset) return;
    mergeDraftFlags(preset.flags.map((flag) => ({ key: flag.key, value: flag.value })));
    renderFlagRows();
    renderPresetRows();
  }

  // Writes the editor rows to ClientAppSettings.json. Throws on failure so the
  // caller can decide what to report; the rows stay in place.
  async function persistFlags() {
    const flags = state.draftFlags
      .filter((flag) => flag.key.trim())
      .map((flag) => ({ key: flag.key.trim(), value: flag.value }));

    const data = await send('flags/save', { flags });
    state.flags = { ...state.flags, ...data };
    renderLaunch();
    return flags;
  }

  async function saveFlags() {
    try {
      await persistFlags();
      closeModSettings();
      toast('Saved', 'Your flags kick in the next time Roblox opens.');
    } catch (error) {
      toast('Save failed', error.message);
    }
  }

  function openResetDialog() {
    const body = `
      <p style="font-size:12px;color:#8a8a8a;line-height:1.6">
        This clears the saved toggles, the selected version and the last open tab. Mod files and
        FastFlags stay on disk.
      </p>`;
    openModal(modalShell(
      { title: 'Reset settings', description: 'Start over with the defaults.' },
      body,
      `<span class="spacer"></span>
       <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
       <button class="btn btn-primary" type="button" data-reset-confirm="1">Reset</button>`
    ), 'reset');
  }

  async function resetSettings() {
    try {
      const data = await send('settings/reset');
      closeModal();
      applyInit(data);
      toast('Settings reset', 'Dragon Strap is back to its defaults.');
    } catch (error) {
      toast('Could not reset', error.message);
    }
  }

  /* ------------------------------------------------------- home (launch) */

  function homeGameCard(game) {
    const art = game.icon
      ? `<img src="${esc(game.icon)}" alt="" />`
      : esc(initials(game.name));
    const detail = [game.creator, game.playing ? `${formatCount(game.playing)} playing` : '']
      .filter(Boolean).join(' · ');
    return `
      <article class="home-game">
        <div class="home-game-art">${art}</div>
        <strong class="home-game-name">${esc(game.name)}</strong>
        <span class="home-game-meta">${esc(detail || 'Recently played')}</span>
        ${game.placeId ? `<button class="chip chip-inline" type="button" data-acc-place="${esc(game.placeId)}" style="align-self:flex-start;margin-top:4px">Servers</button>` : ''}
      </article>`;
  }

  function renderHomeGames() {
    const host = $('homeGames');
    if (!host) return;
    const data = state.home.games || { items: [] };
    if (data.error) {
      host.innerHTML = `<p class="home-empty">${esc(data.error)}</p>`;
      return;
    }
    if (!data.items || !data.items.length) {
      host.innerHTML = '<p class="home-empty">Roblox has not joined a game on this PC yet.</p>';
      return;
    }
    host.innerHTML = data.items.slice(0, 8).map(homeGameCard).join('');
  }

  function renderHomeFriends() {
    const host = $('homeFriends');
    const meta = $('homeFriendsMeta');
    if (!host) return;
    const data = state.home.friends || { items: [] };
    if (data.error) {
      host.innerHTML = `<p class="home-empty">${esc(data.error)}</p>`;
      if (meta) meta.textContent = '';
      return;
    }
    const items = data.items || [];
    if (meta) meta.textContent = items.length ? `${data.online || 0} online` : '';
    host.innerHTML = items.length
      ? items.slice(0, 6).map((friend) => {
        const name = friend.displayName || friend.name;
        const thumb = friend.headshot
          ? `<img src="${esc(friend.headshot)}" alt="" />`
          : esc(initials(name));
        return `
          <div class="home-friend">
            <span class="home-friend-thumb">${thumb}</span>
            <span class="home-friend-name">${esc(name)}</span>
            <span class="home-friend-state">${friend.online ? '<b class="online-dot"></b>Online' : 'Offline'}</span>
          </div>`;
      }).join('')
      : '<p class="home-empty">No friends to show yet.</p>';
  }

  function renderHomeMods() {
    const host = $('homeMods');
    if (!host) return;
    const meta = $('homeModsMeta');
    const active = state.mods.filter((mod) => mod.enabled).length;
    if (meta) meta.textContent = `${active} / ${state.mods.length}`;
    host.innerHTML = state.mods.slice(0, 5).map((mod) => `
      <button class="home-mod${mod.enabled ? ' is-on' : ''}" type="button"
              data-home-mod="${esc(mod.id)}" aria-pressed="${mod.enabled ? 'true' : 'false'}">
        <span class="home-mod-icon">${icon(mod.icon)}</span>
        <span class="home-mod-name">${esc(mod.title)}</span>
        <span class="home-mod-state">${mod.enabled ? 'On' : 'Off'}</span>
      </button>`).join('');
  }

  function loadHome() {
    if (state.home.games) {
      renderHomeGames();
    } else {
      $('homeGames').innerHTML = '<p class="home-empty">Loading your games…</p>';
      send('social/games')
        .then((data) => { state.home.games = data; })
        .catch((error) => { state.home.games = { items: [], error: error.message }; })
        .finally(renderHomeGames);
    }

    if (state.home.friends) {
      renderHomeFriends();
    } else {
      $('homeFriends').innerHTML = '<p class="home-empty">Loading your friends…</p>';
      send('social/friends')
        .then((data) => { state.home.friends = data; })
        .catch((error) => { state.home.friends = { items: [], error: error.message }; })
        .finally(renderHomeFriends);
    }

    renderHomeMods();
  }

  /* ------------------------------------------------ Roblox Optimization */

  const optimizationTweaks = () => state.optimize.tweaks || [];

  function renderOptimize(options = {}) {
    const host = $('optGroups');
    if (!host) return;

    if (options.loading) {
      host.innerHTML = '<p class="opt-empty">Reading your flags…</p>';
      return;
    }
    if (options.error) {
      host.innerHTML = `<p class="opt-empty">${esc(options.error)}</p>`;
      return;
    }

    const groups = new Map();
    optimizationTweaks().forEach((tweak) => {
      const key = tweak.group || 'Rendering';
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(tweak);
    });

    host.innerHTML = Array.from(groups.entries()).map(([group, tweaks]) => `
      <section class="opt-group">
        <h3>${esc(group)}</h3>
        <div class="opt-rows">${tweaks.map(optRow).join('')}</div>
      </section>`).join('');

    const display = state.optimize.display || {};
    $('optWidth').value = display.width || '';
    $('optHeight').value = display.height || '';
    $('optCap').value = display.framecap || '';
    $('optDisplayPath').textContent = display.available
      ? display.path
      : 'Roblox has not written its settings file yet. Start Roblox once, then refresh.';

    const report = state.optimize.report || {};
    const reportHost = $('optReport');
    const total = Number(report.total) || 0;
    const denied = Number(report.denied) || 0;
    if (!total) {
      reportHost.textContent = 'Your FastFlags file is empty: nothing to send to the client yet.';
    } else if (!report.found) {
      reportHost.textContent =
        'No Roblox log yet. Launch the game once, then refresh to see what the client accepted.';
    } else {
      reportHost.innerHTML = `<b>${total - denied}</b> of ${total} flags in your file were ` +
        `accepted on the last run` +
        (denied ? ` · <b class="is-warn">${denied}</b> refused by Roblox` : '');
    }
  }

  function optRow(tweak) {
    const options = (tweak.options || []).map((option) =>
      `<option value="${esc(option.value)}"${option.value === tweak.value ? ' selected' : ''}>` +
      `${esc(option.label)}</option>`).join('');
    const badge = tweak.status === 'ignored'
      ? '<span class="opt-badge is-warn">Ignored by this client</span>'
      : tweak.status === 'applied'
        ? '<span class="opt-badge is-ok">Applied last run</span>'
        : '';
    return `
      <div class="opt-row${tweak.value ? ' is-set' : ''}">
        <div class="opt-main">
          <strong>${esc(tweak.title)}${badge}</strong>
          <p>${esc(tweak.description)}</p>
        </div>
        <select class="opt-select" data-opt="${esc(tweak.id)}"
                aria-label="${esc(tweak.title)}">${options}</select>
      </div>`;
  }

  async function loadOptimize() {
    renderOptimize({ loading: true });
    try {
      state.optimize = await send('opt/get');
      renderOptimize();
    } catch (error) {
      renderOptimize({ error: error.message });
    }
  }

  async function setOptimization(id, value) {
    try {
      const data = await send('opt/set', { id, value });
      state.optimize = data;
      if (data.mods) state.mods = data.mods;
      renderMods(false);
      renderLaunch();
      renderOptimize();
      const tweak = optimizationTweaks().find((entry) => entry.id === id);
      toast(value ? 'Optimization saved' : 'Back to default',
        `${tweak ? tweak.title : id}: ${value ? 'applied' : "Roblox's own value"}. ` +
        'It takes effect the next time Roblox starts.', 7000);
    } catch (error) {
      toast('Could not save that option', error.message);
    }
  }

  async function saveDisplay() {
    const width = Number($('optWidth').value) || 0;
    const height = Number($('optHeight').value) || 0;
    const framecap = Number($('optCap').value) || 0;
    try {
      state.optimize = await send('opt/display', { width, height, framecap });
      renderOptimize();
      toast('Display updated',
        `${width && height ? `${width}×${height}` : 'Window size kept'}` +
        `${framecap ? ` · ${framecap} FPS cap` : ''}. Roblox uses it the next time it opens.`);
    } catch (error) {
      toast('Could not change the resolution', error.message, 8000);
    }
  }

  /* ---------------------------------------------------------- bootstrap */

  function applyInit(data) {
    state.ready = true;
    state.app = data.app || state.app;
    const titlebarVersion = $('titlebarVersion');
    if (titlebarVersion && state.app && state.app.version) titlebarVersion.textContent = 'v' + state.app.version;
    const aboutVersionChip = $('aboutVersion');
    if (aboutVersionChip && state.app && state.app.version) aboutVersionChip.textContent = 'v' + state.app.version;
    state.paths = data.paths || {};
    state.versions = data.versions || [];
    state.selectedVersion = data.selectedVersion || '';
    state.mods = data.mods || [];
    state.flags = data.flags || state.flags;
    state.sounds = data.sounds || state.sounds;
    state.emoji = data.emoji || state.emoji;
    state.cursor = data.cursor || state.cursor;
    state.setups = data.setups || state.setups;
    state.flagsCatalog = data.flagsCatalog || state.flagsCatalog;
    state.premium = data.premium || state.premium;
    state.settingsUi = data.settingsUi || state.settingsUi;
    state.robloxRunning = Boolean(data.robloxRunning);
    if (data.settingsUi) {
      applyAccent(data.settingsUi.accent);
      applyAppearance();
      renderSettingsUi();
    }
    refreshAccountChip();
    loadInstances();

    closeModSettings(true);
    renderAll();
    const tab = data.tab || 'mods';
    const allowed = ['launch', 'setups', 'fastflags', 'optimize', 'mods', 'versions', 'settings', 'profile', 'store', 'premium', 'server', 'servers'];
    setTab(allowed.includes(tab) ? tab : 'mods', { save: false, animate: true });

    if (state.tab === 'profile') {
      document.querySelectorAll('.rail-btn').forEach((button) => {
        button.classList.toggle('is-active', button.dataset.rail === 'profile');
      });
      refreshProfile(false);
    }

    if (state.tab === 'store') {
      document.querySelectorAll('.rail-btn').forEach((button) => {
        button.classList.toggle('is-active', button.dataset.rail === 'store');
      });
    }
  }

  async function loadState() {
    try {
      const data = await send('app/init');
      applyInit(data);
      // Show the "Update available" pill on launch when a newer build exists
      // (the backend's startup prompt event can race page load and be missed).
      checkForUpdates(false).catch(() => {});
    } catch (error) {
      toast('Backend unavailable', error.message);
    }
  }

  function bootSplash() {
    const splash = $('splash');
    const progress = $('splashProgress');
    const bar = $('splashBar');
    const status = $('splashStatus');
    const duration = 1500;
    const started = performance.now();

    const paint = (percent) => {
      const value = Math.max(0, Math.min(100, Math.round(percent)));
      if (bar) bar.style.width = `${value}%`;
      if (progress) progress.setAttribute('aria-valuenow', String(value));
      if (status) status.textContent = `Loading ${value}%`;
    };

    // The bar eases toward 92% while waiting, then completes as soon as the
    // backend payload lands (with a short minimum display so it never flashes).
    const step = () => {
      const elapsed = Math.min(1, (performance.now() - started) / duration);
      const ready = Boolean(state.ready);
      const eased = (1 - Math.pow(1 - elapsed, 2.2)) * 100;
      paint(ready ? Math.max(eased, 55) : Math.min(eased, 92));
      const done = elapsed >= 1 || (ready && elapsed >= 0.3);
      if (!done) {
        // A timer instead of requestAnimationFrame: the bar still finishes when
        // the window is minimised and frames are throttled.
        setTimeout(step, 33);
        return;
      }
      paint(100);
      setTimeout(() => {
        splash.classList.add('hide');
        document.body.classList.add('revealed');
        renderMods(true);
        setTimeout(() => splash.remove(), 420);
      }, 60);
    };

    paint(0);
    setTimeout(step, 16);
  }

  /* ------------------------------------------------------------- events */

  function bindEvents() {
    document.querySelectorAll('.tab').forEach((button) => {
      button.addEventListener('click', () => setTab(button.dataset.tab));
    });

    // Frameless window: drag on the title bar, double click to maximize.
    const titlebar = $('titlebar');
    titlebar.addEventListener('mousedown', (event) => {
      if (event.button !== 0) return;
      if (event.target.closest('a, button, input, .tabs, .brand-wrap')) return;
      send('app/drag').catch(() => {});
    });
    titlebar.addEventListener('dblclick', (event) => {
      if (event.target.closest('a, button, input, .tabs, .brand-wrap')) return;
      send('app/maximize').catch(() => {});
    });

    $('btnMinimize').addEventListener('click', () => send('app/minimize').catch(() => {}));
    if ($('btnMaximize')) $('btnMaximize').addEventListener('click', () => send('app/maximize').catch(() => {}));
    $('btnClose').addEventListener('click', () => send('app/close').catch(() => {}));

    // Brand menu: the chevron next to the name opens the Discord invite.
    const brandMenu = $('brandMenu');
    const brandPop = $('brandPop');
    const closeBrandPop = () => {
      brandPop.hidden = true;
      brandMenu.setAttribute('aria-expanded', 'false');
    };
    brandMenu.addEventListener('click', (event) => {
      event.stopPropagation();
      brandPop.hidden = !brandPop.hidden;
      brandMenu.setAttribute('aria-expanded', String(!brandPop.hidden));
    });
    // The title bar starts a window drag on mousedown, which swallows the
    // click that would open a target=_blank link: hand the link to the host.
    brandPop.addEventListener('click', (event) => {
      const link = event.target.closest('a[href]');
      if (link && bridge) {
        event.preventDefault();
        send('app/openUrl', { url: link.href }).catch(() => {});
      }
      closeBrandPop();
    });
    document.addEventListener('click', (event) => {
      if (!event.target.closest('.brand-wrap')) closeBrandPop();
    });

    $('resizeLayer').addEventListener('mousedown', (event) => {
      const edge = event.target.dataset ? event.target.dataset.edge : null;
      if (!edge) return;
      event.preventDefault();
      send('app/resize', { edge }).catch(() => {});
    });

    $('modSearch').addEventListener('input', (event) => {
      state.search = event.target.value;
      renderMods(false);
    });

    const filterMenu = $('filterMenu');
    $('modFilter').addEventListener('click', (event) => {
      event.stopPropagation();
      filterMenu.hidden = !filterMenu.hidden;
      $('modFilter').setAttribute('aria-expanded', String(!filterMenu.hidden));
    });

    filterMenu.addEventListener('click', (event) => {
      const button = event.target.closest('[data-filter]');
      if (!button) return;
      state.filter = button.dataset.filter;
      filterMenu.querySelectorAll('[data-filter]').forEach((item) => {
        item.setAttribute('aria-checked', String(item === button));
      });
      filterMenu.hidden = true;
      renderMods(true);
    });

    document.addEventListener('click', (event) => {
      if (!event.target.closest('.filter-wrap')) {
        filterMenu.hidden = true;
        $('modFilter').setAttribute('aria-expanded', 'false');
      }
    });

    $('modList').addEventListener('click', (event) => {
      const toggle = event.target.closest('[data-toggle]');
      if (toggle) {
        toggleMod(toggle.dataset.toggle, !toggle.classList.contains('is-on'));
        return;
      }
      const settings = event.target.closest('[data-settings]');
      if (settings) {
        const mod = state.mods.find((entry) => entry.id === settings.dataset.settings);
        if (mod) openModSettings(mod);
      }
    });

    $('versionList').addEventListener('click', (event) => {
      const button = event.target.closest('[data-version]');
      if (button) selectVersion(button.dataset.version, button.dataset.versionPath || '');
    });

    $('versionsFull').addEventListener('click', (event) => {
      if (event.target.closest('[data-open-version]')) {
        openFolder('version');
        return;
      }
      const button = event.target.closest('[data-select-version]');
      if (button) selectVersion(button.dataset.selectVersion, button.dataset.selectPath || '');
    });

    $('refreshVersions').addEventListener('click', () => refreshVersions());
    $('versionsRefresh').addEventListener('click', () => refreshVersions());
    $('settingsRefresh').addEventListener('click', () => refreshVersions(true));
    $('openVersionsTab').addEventListener('click', () => setTab('versions'));
    $('launchBtn').addEventListener('click', launchRoblox);
    if ($('studioBtn')) $('studioBtn').addEventListener('click', launchStudio);
    if ($('joinBtn')) $('joinBtn').addEventListener('click', joinPlace);
    if ($('joinInput')) $('joinInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') joinPlace();
    });

    // FastFlags tab
    const ffSearch = $('ffSearch');
    if (ffSearch) {
      let ffTimer = null;
      ffSearch.addEventListener('input', () => {
        clearTimeout(ffTimer);
        ffTimer = setTimeout(() => {
          state.ff.query = ffSearch.value;
          state.ff.page = 0;
          renderCatalogPage();
        }, 120);
      });
    }
    if ($('ffTypeFilter')) $('ffTypeFilter').addEventListener('change', (event) => {
      state.ff.type = event.target.value;
      state.ff.page = 0;
      renderCatalogPage();
    });
    if ($('ffPrev')) $('ffPrev').addEventListener('click', () => { state.ff.page -= 1; renderCatalogPage(); });
    if ($('ffNext')) $('ffNext').addEventListener('click', () => { state.ff.page += 1; renderCatalogPage(); });
    if ($('ffRefreshCatalog')) $('ffRefreshCatalog').addEventListener('click', refreshFlagCatalog);
    const ffMySearch = $('ffMySearch');
    if (ffMySearch) ffMySearch.addEventListener('input', () => {
      state.ff.myQuery = ffMySearch.value;
      renderMyFlags();
    });
    if ($('ffImportMerge')) $('ffImportMerge').addEventListener('click', () => ffImport('merge'));
    if ($('ffImportReplace')) $('ffImportReplace').addEventListener('click', () => ffImport('replace'));
    if ($('ffImportFile')) $('ffImportFile').addEventListener('click', ffImportFromFile);
    if ($('ffExportFile')) $('ffExportFile').addEventListener('click', ffExportToFile);
    if ($('ffExportCopy')) $('ffExportCopy').addEventListener('click', ffCopyJson);
    if ($('ffWriteNow')) $('ffWriteNow').addEventListener('click', writeFlagsNow);
    if ($('ffApplyMemory')) $('ffApplyMemory').addEventListener('click', async () => {
      try {
        await send('flags/applyMemory');
        toast('Applying live', 'Writing your flags into the running Roblox client. The first time takes a few seconds while Dragon Strap finds the flag list.');
      } catch (error) {
        toast('Live apply failed', error.message);
      }
    });
    if ($('ffRemoveAll')) $('ffRemoveAll').addEventListener('click', openClearAllFlags);
    if ($('ffAddCustom')) $('ffAddCustom').addEventListener('click', () => {
      const name = ($('ffCustomName').value || '').trim();
      const value = ($('ffCustomValue').value || '').trim();
      if (!name) { toast('Flag name needed', 'Type a flag name like FFlagCustomName.'); return; }
      $('ffCustomName').value = '';
      $('ffCustomValue').value = '';
      ffAddFlag(name, value);
    });
    const ffMyList = $('ffMyList');
    if (ffMyList) {
      ffMyList.addEventListener('click', (event) => {
        const remove = event.target.closest('[data-ff-remove]');
        if (!remove) return;
        const list = ffMyFlags().slice();
        const [gone] = list.splice(Number(remove.dataset.ffRemove), 1);
        ffSaveFlags(list, gone ? `${gone.key} removed.` : 'Flag removed.');
      });
      ffMyList.addEventListener('change', (event) => {
        const input = event.target.closest('[data-ff-value]');
        if (!input) return;
        const list = ffMyFlags().map((flag) => ({ ...flag }));
        const item = list[Number(input.dataset.ffValue)];
        if (!item) return;
        item.value = input.value;
        ffSaveFlags(list, `${item.key} set to ${input.value || '“”'}.`);
      });
    }
    const ffResults = $('ffResults');
    if (ffResults) {
      ffResults.addEventListener('click', (event) => {
        const add = event.target.closest('[data-ff-add]');
        if (!add || add.disabled) return;
        const cat = state.ff.catalog;
        const entry = cat && cat.flags ? cat.flags.find((flag) => flag.n === add.dataset.ffAdd) : null;
        if (entry) openAddFlag(entry);
      });
    }
    $('homeGamesRefresh').addEventListener('click', () => {
      state.home.games = null;
      loadHome();
    });
    $('optRefresh').addEventListener('click', loadOptimize);
    $('optApplyDisplay').addEventListener('click', saveDisplay);
    $('viewOptimize').addEventListener('change', (event) => {
      const select = event.target.closest('[data-opt]');
      if (select) setOptimization(select.dataset.opt, select.value);
    });
    $('viewOptimize').addEventListener('click', (event) => {
      const preset = event.target.closest('[data-opt-size]');
      if (!preset) return;
      const [width, height] = preset.dataset.optSize.split('x');
      $('optWidth').value = width;
      $('optHeight').value = height;
      saveDisplay();
    });
    $('homeMods').addEventListener('click', (event) => {
      const button = event.target.closest('[data-home-mod]');
      if (!button) return;
      toggleMod(button.dataset.homeMod, button.getAttribute('aria-pressed') !== 'true');
    });
    $('settingsReset').addEventListener('click', openResetDialog);
    $('storeRefresh').addEventListener('click', () => loadStore(true));

    const setupsGrid = $('setupsGrid');
    if (setupsGrid) {
      setupsGrid.addEventListener('click', (event) => {
        const applyButton = event.target.closest('[data-setup-apply]');
        if (applyButton) {
          applySetup(applyButton.dataset.setupApply);
          return;
        }
        const deleteButton = event.target.closest('[data-setup-delete]');
        if (deleteButton) deleteSetup(deleteButton.dataset.setupDelete);
      });
    }
    if ($('setupsRefresh')) $('setupsRefresh').addEventListener('click', loadSetups);
    if ($('setupsSaveCurrent')) $('setupsSaveCurrent').addEventListener('click', openSaveSetup);

    $('viewStore').addEventListener('click', (event) => {
      const product = event.target.closest('[data-store-product]');
      if (product) {
        state.store.selected = product.dataset.storeProduct;
        renderStore();
        return;
      }
      const versionCard = event.target.closest('[data-store-version]');
      if (versionCard) {
        state.store.selected = `version:${versionCard.dataset.storeVersion}`;
        renderStore();
        return;
      }
      const openButton = event.target.closest('[data-store-open]');
      if (openButton) {
        const target = openButton.dataset.storeOpen;
        if (target === 'version') openFolder('version');
        else openFolder('product', target);
        return;
      }
      const useButton = event.target.closest('[data-store-use]');
      if (useButton) {
        selectVersion(useButton.dataset.storeFolder, useButton.dataset.storeUse);
      }
    });

    document.querySelectorAll('[data-open-folder]').forEach((button) => {
      button.addEventListener('click', () => openFolder(button.dataset.openFolder));
    });

    document.querySelectorAll('.rail-btn').forEach((button) => {
      button.addEventListener('click', () => {
        const rail = button.dataset.rail;
        if (rail === 'profile') {
          openProfile();
          return;
        }
        if (rail === 'store') {
          openStore();
          return;
        }
        if (RAIL_VIEWS[rail]) {
          setRail(rail);
          return;
        }
        document.querySelectorAll('.rail-btn').forEach((item) => item.classList.remove('is-active'));
        button.classList.add('is-active');
        const label = button.title || 'This shortcut';
        toast('Coming soon', `${label} is not part of this build yet.`);
      });
    });

    [['friendsRefresh', 'friends'], ['groupsRefresh', 'groups'], ['gamesRefresh', 'games']]
      .forEach(([id, rail]) => {
        const button = $(id);
        if (button) button.addEventListener('click', () => loadRail(rail));
      });

    // Groups: search + join/leave (buttons rendered inside rail rows)
    if ($('groupSearchBtn')) $('groupSearchBtn').addEventListener('click', searchGroups);
    if ($('groupSearchInput')) $('groupSearchInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') searchGroups();
    });
    document.addEventListener('click', (event) => {
      const join = event.target.closest('[data-group-join]');
      if (join) { joinGroup(join.dataset.groupJoin); return; }
      const leave = event.target.closest('[data-group-leave]');
      if (leave) { leaveGroup(leave.dataset.groupLeave); }
    });

    // Premium
    const premiumMessage = (text, ok) => {
      const el = $('premiumMessage');
      if (!el) return;
      el.hidden = !text;
      el.textContent = text || '';
      el.style.color = ok ? 'var(--gold)' : '#e0846f';
    };
    if ($('premiumActivate')) $('premiumActivate').addEventListener('click', async () => {
      const input = $('premiumKeyInput');
      const key = input ? input.value.trim() : '';
      if (!key) { premiumMessage('Paste a premium key first.'); toast('Key needed', 'Paste a premium key first.'); return; }
      premiumMessage('Checking key…', true);
      try {
        const data = await send('premium/activate', { key });
        state.premium = data;
        renderPremium();
        premiumMessage(data.message || 'Premium is active on this PC.', true);
        toast('Premium active', data.message || 'Premium is active on this PC.');
      } catch (error) {
        premiumMessage(error.message || 'That key could not be activated.');
        toast('Could not activate', error.message, 9000);
      }
    });
    if ($('premiumDeactivate')) $('premiumDeactivate').addEventListener('click', async () => {
      try {
        const data = await send('premium/deactivate');
        state.premium = data;
        renderPremium();
        premiumMessage('Premium deactivated. Multi-instance is locked again.');
        toast('Premium off', 'Multi-instance is locked again. Core features stay free.');
      } catch (error) {
        premiumMessage(error.message || 'Could not deactivate.');
        toast('Could not deactivate', error.message);
      }
    });

    // Private server join
    async function joinServerLink() {
      const input = $('serverInput');
      const url = input ? input.value.trim() : '';
      if (!url) {
        toast('No link yet', 'Paste a private-server link first.');
        return;
      }
      try {
        const data = await send('launch/join', { url, instance: currentInstance() });
        toast('Joining server', data.placeId ? `Opening place ${data.placeId} on your private server.` : 'Opening your private server.');
      } catch (error) {
        toast('Join failed', error.message, 9000);
      }
    }
    if ($('serverJoinBtn')) $('serverJoinBtn').addEventListener('click', joinServerLink);
    if ($('serverInput')) $('serverInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') joinServerLink();
    });

    // Saved server links
    if ($('serverSaveLink')) $('serverSaveLink').addEventListener('click', async () => {
      const url = ($('serverInput') || {}).value?.trim() || '';
      const name = ($('serverNameInput') || {}).value?.trim() || '';
      if (!url) { toast('No link to save', 'Paste a server link above first.'); return; }
      try {
        const data = await send('servers/saveLink', { name, url });
        state.settingsUi = data;
        renderServerLinks();
        toast('Link saved', 'Find it under Private Server any time.');
      } catch (error) { toast('Could not save link', error.message); }
    });
    document.addEventListener('click', async (event) => {
      const joinLink = event.target.closest('[data-serverlink-join]');
      if (joinLink) {
        try {
          await send('launch/join', { url: joinLink.dataset.serverlinkJoin, instance: currentInstance() });
          toast('Joining server', 'Opening your saved server.');
        } catch (error) { toast('Join failed', error.message, 9000); }
        return;
      }
      const removeLink = event.target.closest('[data-serverlink-remove]');
      if (removeLink) {
        try {
          const data = await send('servers/removeLink', { url: removeLink.dataset.serverlinkRemove });
          state.settingsUi = data;
          renderServerLinks();
          toast('Link removed', 'Saved server link deleted.');
        } catch (error) { toast('Could not remove link', error.message); }
      }
    });

    if ($('aboutCheckUpdate')) $('aboutCheckUpdate').addEventListener('click', () => checkForUpdates(true));
    if ($('updateAvailableBtn')) $('updateAvailableBtn').addEventListener('click', () => startUpdateInstall());

    // Instances + catalog + history + appearance extras
    if ($('openInstancesTabBtn')) $('openInstancesTabBtn').addEventListener('click', () => setTab('instances'));
    if ($('instancesRefreshBtn')) $('instancesRefreshBtn').addEventListener('click', async () => {
      await loadInstances();
      toast('Instances refreshed', `${(state.instances || []).filter((i) => !i.main).length} instance(s), ${(state.instancesAccounts || []).length} saved account(s).`);
    });
    if ($('instancesActivateBtn')) $('instancesActivateBtn').addEventListener('click', () => setTab('premium'));
    if ($('instancesRunAllBtn')) $('instancesRunAllBtn').addEventListener('click', async () => {
      if (!requirePremiumUI()) return;
      const targets = (state.instances || []).filter((i) => !i.main).map((i) => i.name);
      if (!targets.length) { toast('No instances', 'Create an instance first, then you can run them all at once.'); return; }
      try {
        const data = await send('instances/launchMany', { names: targets, uri: '' });
        if (data.count > 0) state.robloxRunning = true;
        const failed = data.failed || [];
        if (failed.length) toast('Run all finished with errors', `${data.count} launched, ${failed.length} failed. ${failed[0].name}: ${failed[0].message}`, 10000);
        else toast('All instances launched', data.message || '');
        await loadInstances();
      } catch (error) { toast('Run all failed', error.message, 9000); }
    });
    if ($('instancesLaunchCheckedBtn')) $('instancesLaunchCheckedBtn').addEventListener('click', async () => {
      if (!requirePremiumUI()) return;
      const names = (state.miCheckedInstances || []).filter((n) => (state.instances || []).some((i) => !i.main && i.name === n));
      if (!names.length) { toast('Nothing checked', 'Tick at least one instance first.'); return; }
      try {
        const data = await send('instances/launchMany', { names, uri: '' });
        if (data.count > 0) state.robloxRunning = true;
        const failed = data.failed || [];
        if (failed.length) toast('Launch finished with errors', `${data.count} launched, ${failed.length} failed. ${failed[0].name}: ${failed[0].message}`, 10000);
        else toast('Instances launched', data.message || '');
        await loadInstances();
      } catch (error) { toast('Launch failed', error.message, 9000); }
    });
    const miLaunchCheckedInto = async (inputId, emptyHint) => {
      if (!requirePremiumUI()) return;
      const names = (state.miCheckedInstances || []).filter((n) => (state.instances || []).some((i) => !i.main && i.name === n));
      if (!names.length) { toast('Nothing checked', 'Tick at least one instance first.'); return; }
      const input = $(inputId);
      const uri = input ? input.value.trim() : '';
      if (!uri) { toast('Paste a link first', emptyHint); if (input) input.focus(); return; }
      try {
        const data = await send('instances/launchMany', { names, uri });
        if (data.count > 0) state.robloxRunning = true;
        const failed = data.failed || [];
        if (failed.length) toast('Join finished with errors', `${data.count} launched, ${failed.length} failed. ${failed[0].name}: ${failed[0].message}`, 10000);
        else toast('Launched into server', data.message || '');
        await loadInstances();
      } catch (error) { toast('Join failed', error.message, 9000); }
    };
    if ($('instancesJoinCheckedBtn')) $('instancesJoinCheckedBtn').addEventListener('click', () =>
      miLaunchCheckedInto('instancesJoinInput', 'Enter a place ID or game link.'));
    if ($('miPrivateLaunchBtn')) $('miPrivateLaunchBtn').addEventListener('click', () =>
      miLaunchCheckedInto('miPrivateInput', 'Paste a private-server share link or VIP server link.'));
    if ($('miPrivateInput')) $('miPrivateInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') {
        event.preventDefault();
        const btn = $('miPrivateLaunchBtn');
        if (btn) btn.click();
      }
    });
    if ($('instancesJoinInput')) $('instancesJoinInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') {
        event.preventDefault();
        const btn = $('instancesJoinCheckedBtn');
        if (btn) btn.click();
      }
    });
    if ($('instancesShutdownAllBtn')) $('instancesShutdownAllBtn').addEventListener('click', () => {
      if (!requirePremiumUI()) return;
      openModal(modalShell(
        { title: 'Close all instances?', description: 'Every extra-instance Roblox client is closed. The main install is untouched.' },
        '<p class="settings-note">Auto-relaunch will not bring these back: closing from here suppresses it.</p>',
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-mi-shutdown-confirm="1">Close all instances</button>`
      ), 'miShutdownAll');
    });
    if ($('instancesLaunchAccountsBtn')) $('instancesLaunchAccountsBtn').addEventListener('click', async () => {
      if (!requirePremiumUI()) return;
      const userIds = [...(state.miCheckedAccounts || [])].map((n) => Number(n)).filter((n) => n > 0);
      if (!userIds.length) { toast('Nothing checked', 'Tick at least one saved account first.'); return; }
      const input = $('instancesJoinInput');
      const uri = input ? input.value.trim() : '';
      try {
        const data = await send('instances/launchAccounts', { userIds, uri });
        if (data.count > 0) state.robloxRunning = true;
        const failed = data.failed || [];
        if (failed.length) toast('Launch finished with errors', `${data.count} launched, ${failed.length} failed. ${failed[0].name}: ${failed[0].message}`, 10000);
        else toast('Accounts launched', data.message || '');
        await loadInstances();
      } catch (error) { toast('Launch failed', error.message, 9000); }
    });
    if ($('instancesAddCookieBtn')) $('instancesAddCookieBtn').addEventListener('click', () => {
      if (!requirePremiumUI()) return;
      openModal(modalShell(
        { title: 'Add account by cookie', description: 'Paste a .ROBLOSECURITY cookie. It is checked with Roblox and saved on this PC only.' },
        `<label class="setup-field"><span>.ROBLOSECURITY cookie</span>
           <textarea class="mi-cookie" id="miCookieInput" spellcheck="false" autocomplete="off" placeholder="Paste the cookie value here"></textarea></label>
         <p class="settings-note">Treat cookies like passwords: anyone with one can sign in as that account.</p>`,
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-mi-addcookie-confirm="1">Add account</button>`
      ), 'miAddCookie');
      const input = $('miCookieInput');
      if (input) setTimeout(() => input.focus(), 30);
    });
    if ($('instancesImportBtn')) $('instancesImportBtn').addEventListener('click', () => {
      if (!requirePremiumUI()) return;
      openModal(modalShell(
        { title: 'Import accounts', description: 'One .ROBLOSECURITY cookie per line. Each line that Roblox accepts becomes a saved account.' },
        `<label class="setup-field"><span>Cookies (one per line)</span>
           <textarea class="mi-cookie" id="miImportInput" spellcheck="false" autocomplete="off" placeholder="cookie-one&#10;cookie-two"></textarea></label>
         <p class="settings-note">Lines starting with # are skipped. Cookies are verified against Roblox one by one.</p>`,
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-mi-import-confirm="1">Import accounts</button>`,
        { wide: true }
      ), 'miImportCookies');
      const input = $('miImportInput');
      if (input) setTimeout(() => input.focus(), 30);
    });
    if ($('instancesSaveCurrentBtn')) $('instancesSaveCurrentBtn').addEventListener('click', async () => {
      if (!requirePremiumUI()) return;
      try {
        const data = await send('accounts/save', {});
        if (data.accounts) state.instancesAccounts = data.accounts;
        await loadInstances();
        toast('Account saved', data.message || 'Current login saved.');
      } catch (error) { toast('Could not save login', error.message, 9000); }
    });
    const miToggleIds = ['miAutoCookieRefreshToggle', 'miMultiRobloxToggle'];
    miToggleIds.forEach((id) => {
      const el = $(id);
      if (el) el.addEventListener('click', () => {
        const on = !el.classList.contains('is-on');
        el.classList.toggle('is-on', on);
        el.setAttribute('aria-checked', String(on));
      });
    });
    if ($('miSettingsSaveBtn')) $('miSettingsSaveBtn').addEventListener('click', async () => {
      if (!requirePremiumUI()) return;
      const num = (id) => {
        const el = $(id);
        const v = el ? parseInt(el.value || '0', 10) : 0;
        return Number.isFinite(v) ? v : 0;
      };
      try {
        const data = await send('instances/settingsSet', {
          maxInstances: num('miMaxInstances'),
          launchDelaySec: num('miLaunchDelay'),
          relaunchDelaySec: num('miRelaunchDelay'),
          maxRecentGames: num('miMaxRecent'),
          autoCookieRefresh: miToggleOn('miAutoCookieRefreshToggle'),
          multiRoblox: miToggleOn('miMultiRobloxToggle'),
        });
        state.miSettings = data.settings || state.miSettings;
        if (data.instances) state.instances = data.instances;
        renderMiSettings();
        renderInstances();
        toast('Settings saved', data.message || 'Multi Instances settings saved.');
      } catch (error) { toast('Could not save settings', error.message, 9000); }
    });
    if ($('miRecentList')) $('miRecentList').addEventListener('click', (event) => {
      const chip = event.target.closest('[data-mi-recent]');
      if (!chip) return;
      const input = $('instancesJoinInput');
      if (input) { input.value = chip.dataset.miRecent; input.focus(); }
    });
    if ($('instanceCreateBtn')) $('instanceCreateBtn').addEventListener('click', () => {
      if (!(state.premium && state.premium.active)) {
        toast('Premium required', 'Multi-instance is a Premium feature. Activate a key in the Premium tab (owner plan unlocks it automatically).', 9000);
        setTab('premium');
        return;
      }
      openModal(modalShell(
        { title: 'Create instance', description: 'A separate Roblox copy with its own login and settings.' },
        `<label class="setup-field"><span>Instance name</span>
           <input type="text" id="instanceNameInput" maxlength="30" placeholder="Alt account" spellcheck="false" autocomplete="off" /></label>
         <p class="settings-note">Hardlink-copies the selected version — fast and almost no extra disk space.</p>`,
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-inst-create-confirm="1">Create instance</button>`
      ), 'instanceCreate');
      const input = $('instanceNameInput');
      if (input) setTimeout(() => input.focus(), 30);
    });
    const instancesListEl = $('instancesList');
    if (instancesListEl) instancesListEl.addEventListener('change', async (event) => {
      const check = event.target.closest('[data-inst-check]');
      if (check) {
        const set = new Set(state.miCheckedInstances || []);
        if (check.checked) set.add(check.dataset.instCheck); else set.delete(check.dataset.instCheck);
        state.miCheckedInstances = [...set];
        return;
      }
      const relaunch = event.target.closest('[data-inst-relaunch]');
      if (relaunch) {
        try {
          const data = await send('instances/setAutoRelaunch', { name: relaunch.dataset.instRelaunch, on: Boolean(relaunch.checked) });
          state.instances = data.instances || state.instances;
          renderInstances();
          toast('Auto-relaunch', data.message || '');
        } catch (error) {
          toast('Could not update auto-relaunch', error.message, 9000);
          renderInstances();
        }
        return;
      }
      const sel = event.target.closest('[data-inst-account]');
      if (!sel) return;
      try {
        const data = await send('instances/setAccount', { name: sel.dataset.instAccount, userId: Number(sel.value) || 0 });
        state.instances = data.instances || state.instances;
        renderInstances();
        toast('Instance account', data.message || 'Account updated for this instance.');
      } catch (error) {
        toast('Could not set account', error.message, 9000);
        renderInstances();
      }
    });
    const instancesAccountsEl = $('instancesAccountsList');
    if (instancesAccountsEl) instancesAccountsEl.addEventListener('change', (event) => {
      const check = event.target.closest('[data-acc-check]');
      if (!check) return;
      const set = new Set((state.miCheckedAccounts || []).map((n) => Number(n)));
      const id = Number(check.dataset.accCheck);
      if (check.checked) set.add(id); else set.delete(id);
      state.miCheckedAccounts = [...set];
    });
    if (instancesAccountsEl) instancesAccountsEl.addEventListener('click', async (event) => {
      const use = event.target.closest('[data-acc-use]');
      if (use) {
        try {
          const data = await send('accounts/switch', { userId: Number(use.dataset.accUse) || 0 });
          if (data.accounts) state.instancesAccounts = data.accounts;
          await loadInstances();
          toast('Main account switched', data.message || 'Start Roblox again to use it.');
        } catch (error) { toast('Could not switch account', error.message, 9000); }
        return;
      }
      const remove = event.target.closest('[data-acc-remove]');
      if (remove) {
        const userId = Number(remove.dataset.accRemove) || 0;
        try {
          const data = await send('accounts/remove', { userId });
          if (data.accounts) state.instancesAccounts = data.accounts;
          state.miCheckedAccounts = (state.miCheckedAccounts || []).filter((n) => Number(n) !== userId);
          await loadInstances();
          toast('Account removed', 'Saved login removed from this PC.');
        } catch (error) { toast('Could not remove account', error.message, 9000); }
      }
    });
    if (instancesListEl) instancesListEl.addEventListener('click', async (event) => {
      const launch = event.target.closest('[data-inst-launch]');
      if (launch) {
        try {
          const data = await send('instances/launch', { name: launch.dataset.instLaunch });
          state.robloxRunning = true;
          toast('Instance launched', `${data.instance} started (pid ${data.pid}).`);
          await loadInstances();
        } catch (error) { toast('Instance launch failed', error.message, 9000); }
        return;
      }
      const closeBtn = event.target.closest('[data-inst-close]');
      if (closeBtn) {
        try {
          const data = await send('instances/close', { name: closeBtn.dataset.instClose });
          toast('Instance closed', data.message || '');
          await loadInstances();
        } catch (error) { toast('Close failed', error.message, 9000); }
        return;
      }
      const capture = event.target.closest('[data-inst-capture]');
      if (capture) {
        try {
          const data = await send('instances/captureLogin', { name: capture.dataset.instCapture });
          if (data.instances) state.instances = data.instances;
          await loadInstances();
          toast('Login saved', data.message || '');
        } catch (error) { toast('Could not save that login', error.message, 9000); }
        return;
      }
      const del = event.target.closest('[data-inst-delete]');
      if (del) {
        state.pendingInstanceDelete = del.dataset.instDelete;
        openModal(modalShell(
          { title: `Delete instance '${del.dataset.instDelete}'?`, description: 'Its Roblox copy and per-instance settings are removed. Other instances are untouched.' },
          '<p class="settings-note">Running clients of this instance are closed first.</p>',
          `<span class="spacer"></span>
           <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
           <button class="btn btn-primary" type="button" data-inst-delete-confirm="1">Delete instance</button>`
        ), 'instanceDelete');
      }
    });
    if ($('catalogRefresh')) $('catalogRefresh').addEventListener('click', () => loadCatalog(true));
    if ($('ffHistoryRefresh')) $('ffHistoryRefresh').addEventListener('click', loadHistory);
    document.addEventListener('click', async (event) => {
      const restore = event.target.closest('[data-history-restore]');
      if (!restore) return;
      try {
        const data = await send('flags/historyRestore', { index: Number(restore.dataset.historyRestore) });
        state.flags = data;
        renderFastflags(false);
        renderLaunch();
        toast('History restored', 'That flag set is live again.');
      } catch (error) { toast('Restore failed', error.message, 9000); }
    });
    if ($('versionsCheckBtn')) $('versionsCheckBtn').addEventListener('click', async () => {
      await loadLatestVersion();
      const latest = state.latestVersion;
      toast('Version check', latest
        ? latest.installed ? `Latest (${latest.guid}) is already installed.` : `New version available: ${latest.guid}.`
        : 'Could not check right now.');
    });
    if ($('versionsInstallBtn')) $('versionsInstallBtn').addEventListener('click', async () => {
      try {
        const data = await send('versions/installLatest');
        toast('Installing latest', data.message || 'Download started in the background.');
      } catch (error) { toast('Install failed', error.message, 9000); }
    });
    if ($('versionsInstallGuidBtn')) $('versionsInstallGuidBtn').addEventListener('click', async () => {
      const input = $('installGuidInput');
      const guid = input ? input.value.trim().toLowerCase() : '';
      if (!/^version-[0-9a-f]{16}$/.test(guid)) {
        toast('Invalid version', 'Paste a full version GUID like version-70bb79661b974de9.');
        return;
      }
      try {
        const data = await send('versions/installGuid', { guid });
        toast('Installing version', data.message || `Installing ${guid} in the background.`);
      } catch (error) { toast('Install failed', error.message, 9000); }
    });
    if ($('reinstallPlayerBtn')) $('reinstallPlayerBtn').addEventListener('click', () => {
      openModal(modalShell(
        { title: 'Reinstall Roblox Player?', description: 'Downloads the official installer from roblox.com and runs it.' },
        '<p class="settings-note">Your mods and flags stay in Dragon Strap. The installer repairs/reinstalls the standard Roblox location.</p>',
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-reinstall-confirm="1">Download and run installer</button>`
      ), 'reinstall');
    });
    if ($('bgImageBtn')) $('bgImageBtn').addEventListener('click', async () => {
      const data = await setSetting('bgImage', '');
      if (data) applyAppearance();
    });
    const fontInput = $('fontFamilyInput');
    if (fontInput) fontInput.addEventListener('change', () => setSetting('fontFamily', fontInput.value.trim()));
    const zoomSelect = $('pageZoomSelect');
    if (zoomSelect) zoomSelect.addEventListener('change', async () => {
      await setSetting('pageZoom', Number(zoomSelect.value));
      applyAppearance();
    });
    const modsTargetSelect = $('modsTargetSelect');
    if (modsTargetSelect) modsTargetSelect.addEventListener('change', () => setSetting('modsTarget', modsTargetSelect.value));
    const cpuSelect = $('cpuLimitSelect');
    if (cpuSelect) cpuSelect.addEventListener('change', () => setSetting('cpuLimit', Number(cpuSelect.value)));

    // Servers browser
    if ($('serversLoadBtn')) $('serversLoadBtn').addEventListener('click', loadServers);
    if ($('serversRefreshBtn')) $('serversRefreshBtn').addEventListener('click', loadServers);
    if ($('serversPlaceInput')) $('serversPlaceInput').addEventListener('keydown', (event) => {
      if (event.key === 'Enter') loadServers();
    });
    const serversFilter = $('serversFilter');
    if (serversFilter) serversFilter.addEventListener('keydown', async (event) => {
      if (event.key !== 'Enter') return;
      const value = serversFilter.value.trim();
      if (value.startsWith('http') || value.startsWith('roblox-player://')) {
        try {
          await send('launch/join', { url: value, instance: currentInstance() });
          toast('Joining server', 'Opening that link.');
        } catch (error) { toast('Join failed', error.message, 9000); }
        return;
      }
      state.servers.filter = value;
      renderServers();
    });
    if (serversFilter) serversFilter.addEventListener('input', () => {
      state.servers.filter = serversFilter.value;
      renderServers();
    });
    const serversListEl = $('serversList');
    if (serversListEl) serversListEl.addEventListener('click', (event) => {
      const join = event.target.closest('[data-server-join]');
      if (join) joinServer(state.servers.placeId, join.dataset.serverJoin);
    });

    // Profile extras: game cards jump to the Servers browser
    document.addEventListener('click', (event) => {
      const place = event.target.closest('[data-acc-place]');
      if (!place) return;
      const input = $('serversPlaceInput');
      if (input) input.value = place.dataset.accPlace;
      setTab('servers');
      loadServers();
    });

    // Version picker (Launch view)
    const versionPickerBtn = $('versionPickerBtn');
    const versionPickerMenu = $('versionPickerMenu');
    if (versionPickerBtn && versionPickerMenu) {
      versionPickerBtn.addEventListener('click', (event) => {
        event.stopPropagation();
        renderVersionPicker();
        const open = versionPickerMenu.hidden;
        versionPickerMenu.hidden = !open;
        versionPickerBtn.setAttribute('aria-expanded', String(open));
      });
      document.addEventListener('click', (event) => {
        if (!versionPickerMenu.hidden && !event.target.closest('.version-picker')) {
          versionPickerMenu.hidden = true;
          versionPickerBtn.setAttribute('aria-expanded', 'false');
        }
      });
      versionPickerMenu.addEventListener('click', (event) => {
        const item = event.target.closest('[data-version-pick]');
        if (!item) return;
        versionPickerMenu.hidden = true;
        versionPickerBtn.setAttribute('aria-expanded', 'false');
        selectVersion(item.dataset.versionPick, item.dataset.versionPath || '');
      });
    }

    // Account chip + popover
    const accountChip = $('accountChip');
    const accountPop = $('accountPop');
    if (accountChip && accountPop) {
      accountChip.addEventListener('click', (event) => {
        event.stopPropagation();
        const open = accountPop.hidden;
        accountPop.hidden = !open;
        accountChip.setAttribute('aria-expanded', String(open));
        if (open) refreshAccountChip();
      });
      document.addEventListener('click', (event) => {
        if (!accountPop.hidden && !event.target.closest('.account-wrap')) {
          accountPop.hidden = true;
          accountChip.setAttribute('aria-expanded', 'false');
        }
      });
    }
    if ($('accountPopAdd')) $('accountPopAdd').addEventListener('click', () => {
      if (accountPop) accountPop.hidden = true;
      saveCurrentAccount();
    });
    if ($('accountPopSettings')) $('accountPopSettings').addEventListener('click', () => {
      if (accountPop) accountPop.hidden = true;
      openProfile();
    });
    if ($('accountPopSignOut')) $('accountPopSignOut').addEventListener('click', () => {
      if (accountPop) accountPop.hidden = true;
      openModal(modalShell(
        { title: 'Sign out of Roblox?', description: 'This PC will no longer be signed in. Saved accounts stay encrypted in Dragon Strap.' },
        '<p class="settings-note">Roblox will forget this PC\'s login. You can switch back with any saved account above.</p>',
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-signout-confirm="1">Sign out</button>`
      ), 'signOut');
    });

    // Settings: toggles, accent, hooks, global settings
    document.querySelectorAll('[data-setting-toggle]').forEach((button) => {
      button.addEventListener('click', () => {
        const key = button.dataset.settingToggle;
        const next = !(state.settingsUi && state.settingsUi[key]);
        setSetting(key, next);
      });
    });
    const accentInput = $('accentColor');
    if (accentInput) accentInput.addEventListener('change', () => {
      applyAccent(accentInput.value);
      setSetting('accent', accentInput.value);
    });
    [['preLaunchCmd', 'preLaunchCmd'], ['postLaunchCmd', 'postLaunchCmd']].forEach(([id, key]) => {
      const input = $(id);
      if (input) input.addEventListener('change', () => setSetting(key, input.value.trim()));
    });
    const globalList = $('globalList');
    if (globalList) globalList.addEventListener('click', async (event) => {
      const save = event.target.closest('[data-global-save]');
      if (!save) return;
      const input = globalList.querySelector(`[data-global-value="${CSS.escape(save.dataset.globalSave)}"]`);
      try {
        const data = await send('globalSettings/set', { name: save.dataset.globalSave, value: input ? input.value : '' });
        loadGlobalSettings();
        toast('Setting saved', `${save.dataset.globalSave} updated.`);
      } catch (error) {
        toast('Could not save setting', error.message, 9000);
      }
    });

    // Rejoin + clean old versions
    if ($('rejoinBtn')) $('rejoinBtn').addEventListener('click', async () => {
      try {
        await send('launch/rejoin');
        toast('Rejoining', 'Restarting Roblox into your last place/server.');
      } catch (error) {
        toast('Rejoin failed', error.message, 9000);
      }
    });
    if ($('versionsClean')) $('versionsClean').addEventListener('click', () => {
      openModal(modalShell(
        { title: 'Clean old versions?', description: 'Deletes every Roblox version folder except the selected one. This frees disk space and cannot be undone.' },
        '<p class="settings-note">Roblox will re-download the current version next launch if the selected one is ever removed, so cleaning is safe — but do it with Roblox closed.</p>',
        `<span class="spacer"></span>
         <button class="btn btn-ghost" type="button" data-close="1">Cancel</button>
         <button class="btn btn-primary" type="button" data-clean-confirm="1">Clean old versions</button>`
      ), 'cleanVersions');
    });

    $('railAvatar').addEventListener('click', openProfile);

    $('viewProfile').addEventListener('click', (event) => {
      if (event.target.closest('#profileRefresh')) {
        refreshProfile(true);
        return;
      }
      if (event.target.closest('#accountSave')) {
        saveCurrentAccount();
        return;
      }
      const switchButton = event.target.closest('[data-account-switch]');
      if (switchButton) {
        switchAccount(Number(switchButton.dataset.accountSwitch));
        return;
      }
      const removeButton = event.target.closest('[data-account-remove]');
      if (removeButton) removeAccount(Number(removeButton.dataset.accountRemove));
    });

    // Modal interactions.
    const modalRoot = $('modalRoot');

    modalRoot.addEventListener('click', (event) => {
      if (event.target.classList.contains('modal-overlay')) {
        closeModal();
        return;
      }
      if (event.target.closest('[data-close]')) {
        closeModal();
        return;
      }
      if (event.target.closest('[data-reset-confirm]')) {
        resetSettings();
        return;
      }
      if (event.target.closest('[data-import-apply]')) {
        const area = modalRoot.querySelector('[data-import-text]');
        applyFlagImport(area ? area.value : '');
        return;
      }
      const presetButton = event.target.closest('[data-preset]');
      if (presetButton) {
        addPresetFlags(presetButton.dataset.preset);
        return;
      }
      if (event.target.closest('[data-import-file]')) {
        importFlagsFromFile();
        return;
      }
      if (event.target.closest('[data-setup-save]')) {
        saveCurrentSetup();
        return;
      }
      if (event.target.closest('[data-ff-confirm]')) {
        confirmAddFlag();
        return;
      }
      if (event.target.closest('[data-ff-clear]')) {
        ffClearAll();
        return;
      }
      if (event.target.closest('[data-update-install]')) {
        startUpdateInstall();
        return;
      }
      if (event.target.closest('[data-multi-confirm]')) {
        closeModal();
        launchRoblox(true);
        return;
      }
      if (event.target.closest('[data-inst-create-confirm]')) {
        (async () => {
          const name = (($('instanceNameInput') || {}).value || '').trim();
          if (!name) { toast('Name needed', 'Give the instance a name first.'); return; }
          try {
            const data = await send('instances/create', { name });
            closeModal();
            state.instances = data.instances || state.instances;
            renderInstances();
            renderInstanceSelect();
            toast('Instance created', data.message || `Instance '${name}' ready.`);
          } catch (error) { toast('Could not create instance', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-mi-addcookie-confirm]')) {
        (async () => {
          const cookie = (($('miCookieInput') || {}).value || '').trim();
          if (!cookie) { toast('Cookie needed', 'Paste a .ROBLOSECURITY cookie first.'); return; }
          try {
            const data = await send('accounts/addCookie', { cookie });
            closeModal();
            if (data.accounts) state.instancesAccounts = data.accounts;
            if (data.savedUserId) {
              state.miCheckedAccounts = [...new Set([...(state.miCheckedAccounts || []), Number(data.savedUserId)])];
            }
            await loadInstances();
            toast('Account added', data.message || 'Saved account added.');
          } catch (error) { toast('Could not add that cookie', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-mi-import-confirm]')) {
        (async () => {
          const text = (($('miImportInput') || {}).value || '').trim();
          if (!text) { toast('Nothing to import', 'Paste at least one cookie.'); return; }
          try {
            const data = await send('accounts/importCookies', { text });
            closeModal();
            if (data.accounts) state.instancesAccounts = data.accounts;
            await loadInstances();
            toast('Import finished', data.message || '', data.failed > 0 ? 10000 : 6000);
          } catch (error) { toast('Import failed', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-mi-shutdown-confirm]')) {
        (async () => {
          try {
            const data = await send('instances/shutdownAll', {});
            closeModal();
            if (data.instances) state.instances = data.instances;
            await loadInstances();
            toast('Instances closed', data.message || '');
          } catch (error) { toast('Close all failed', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-inst-delete-confirm]')) {
        (async () => {
          try {
            const data = await send('instances/delete', { name: state.pendingInstanceDelete || '' });
            closeModal();
            await loadInstances();
            toast('Instance deleted', data.message || 'Instance removed.');
          } catch (error) { toast('Delete failed', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-reinstall-confirm]')) {
        (async () => {
          try {
            const data = await send('manager/reinstallPlayer');
            closeModal();
            toast('Installer started', data.message || 'Finish the Roblox installer, then Rescan in Versions.');
          } catch (error) { toast('Reinstall failed', error.message, 9000); }
        })();
        return;
      }
      if (event.target.closest('[data-signout-confirm]')) {
        (async () => {
          try {
            const data = await send('accounts/signOut');
            state.accountsData = data;
            state.extras = null;
            closeModal();
            renderProfile();
            renderProfileExtras();
            refreshAccountChip();
            toast('Signed out', data.message || 'Signed out of Roblox on this PC.');
          } catch (error) {
            toast('Sign out failed', error.message, 9000);
          }
        })();
        return;
      }
      if (event.target.closest('[data-clean-confirm]')) {
        (async () => {
          try {
            const data = await send('versions/cleanOld');
            if (data.versions) {
              state.versions = data.versions;
              state.selectedVersion = data.selectedVersion || state.selectedVersion;
            }
            closeModal();
            renderVersionLists();
            renderLaunch();
            toast('Versions cleaned', data.message || 'Old versions removed.');
            const issues = Array.isArray(data.issues) ? data.issues : [];
            if (issues.length) toast('Clean notes', issues.join(' · '), 9000);
          } catch (error) {
            toast('Clean failed', error.message, 9000);
          }
        })();
        return;
      }
      const folderButton = event.target.closest('[data-open-folder]');
      if (folderButton) openFolder(folderButton.dataset.openFolder);
    });

    modalRoot.addEventListener('input', (event) => {
      if (!event.target.matches('[data-preset-search]')) return;
      state.presetQuery = event.target.value;
      renderPresetRows();
    });

    // Per-mod settings views: back button, FastFlags editor and asset picker.
    const settingsPane = $('modSettingsPane');

    settingsPane.addEventListener('click', (event) => {
      if (event.target.closest('[data-settings-back]')) {
        closeModSettings();
        return;
      }
      if (event.target.closest('[data-flag-add]')) {
        state.draftFlags.push({ key: '', value: 'true' });
        renderFlagRows();
        const inputs = settingsPane.querySelectorAll('[data-flag-key]');
        if (inputs.length) inputs[inputs.length - 1].focus();
        return;
      }
      const removeFlag = event.target.closest('[data-flag-delete]');
      if (removeFlag) {
        state.draftFlags.splice(Number(removeFlag.dataset.flagDelete), 1);
        renderFlagRows();
        return;
      }
      if (event.target.closest('[data-flag-save]')) {
        saveFlags();
        return;
      }
      if (event.target.closest('[data-flag-presets]')) {
        openFlagPresets();
        return;
      }
      if (event.target.closest('[data-flag-import]')) {
        openFlagImport();
        return;
      }
      if (event.target.closest('[data-asset-pick]')) {
        pickAsset();
        return;
      }
      if (event.target.closest('[data-asset-clear]')) {
        clearAsset();
        return;
      }
      if (event.target.closest('[data-asset-save]')) {
        saveAssetSettings();
        return;
      }

      const emojiSet = event.target.closest('[data-emoji-set]');
      if (emojiSet) {
        selectEmojiSet(emojiSet.dataset.emojiSet);
        return;
      }
      if (event.target.closest('[data-emoji-custom]')) {
        pickEmojiCustom();
        return;
      }
      if (event.target.closest('[data-emoji-save]')) {
        saveEmoji();
        return;
      }

      const soundPick = event.target.closest('[data-sound-pick]');
      if (soundPick) {
        pickSound(soundPick.dataset.soundPick);
        return;
      }
      const soundClear = event.target.closest('[data-sound-clear]');
      if (soundClear) {
        clearSound(soundClear.dataset.soundClear);
        return;
      }
      const soundPlay = event.target.closest('[data-sound-play]');
      if (soundPlay) {
        playSound(soundPlay.dataset.soundPlay, soundPlay.dataset.original === '1');
        return;
      }
      if (event.target.closest('[data-sound-save]')) {
        closeModSettings();
        toast('Saved', 'Your sound replacements are ready for the next launch.');
        return;
      }

      const cursorStyle = event.target.closest('[data-cursor-style]');
      if (cursorStyle) {
        selectCursorStyle(cursorStyle.dataset.cursorStyle);
        return;
      }
      if (event.target.closest('[data-cursor-lock]')) {
        toggleCursorFlag('lock');
        return;
      }
      if (event.target.closest('[data-cursor-center]')) {
        toggleCursorFlag('center');
        return;
      }
      if (event.target.closest('[data-cursor-custom]')) {
        pickCursorCustom();
        return;
      }
      if (event.target.closest('[data-cursor-pull]')) {
        cursorPresetAction('cursor/pullDesktop', {});
        return;
      }
      if (event.target.closest('[data-cursor-preset-save]')) {
        const name = ($('cursorPresetName') || {}).value || '';
        cursorPresetAction('cursor/presetSave', { name: name.trim() });
        return;
      }
      const presetApply = event.target.closest('[data-cursor-preset-apply]');
      if (presetApply) {
        cursorPresetAction('cursor/presetApply', { name: presetApply.dataset.cursorPresetApply });
        return;
      }
      const presetDelete = event.target.closest('[data-cursor-preset-delete]');
      if (presetDelete) {
        cursorPresetAction('cursor/presetDelete', { name: presetDelete.dataset.cursorPresetDelete });
        return;
      }
      if (event.target.closest('[data-cursor-save]')) {
        saveCursor();
        return;
      }

    });

    settingsPane.addEventListener('input', (event) => {
      const target = event.target;
      if (target.matches('[data-flag-search]')) {
        state.flagQuery = target.value;
        renderFlagRows();
        return;
      }
      if (target.matches('[data-flag-key]')) {
        state.draftFlags[Number(target.dataset.index)].key = target.value;
        return;
      }
      if (target.matches('[data-flag-value]')) {
        state.draftFlags[Number(target.dataset.index)].value = target.value;
        return;
      }
    });

    document.addEventListener('keydown', (event) => {
      if (event.key === 'Escape') {
        if (settingsOpen()) {
          closeModSettings();
          return;
        }
        const root = $('modalRoot');
        if (!root.hidden) {
          closeModal();
          return;
        }
        $('filterMenu').hidden = true;
        closeBrandPop();
      }
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'f') {
        if (state.tab === 'mods') {
          event.preventDefault();
          if (settingsOpen()) {
            const flagSearch = $('modSettingsBody').querySelector('[data-flag-search]');
            if (flagSearch) flagSearch.focus();
          } else {
            $('modSearch').focus();
          }
        }
      }
    });
  }

  /* ------------------------------------------------------- preview mode */

  // Only used when ui/index.html is opened in a plain browser (no WebView2),
  // so the layout can be reviewed without the native host.
  const mockPremium = { active: false };
  const mockStore = {
    selected: 'version-4ea8e85481e34f46',
    mods: [
      ['fastFlags', 'FastFlag Editor', 'Edit ClientAppSettings.json without touching the client files.', 'sliders', true, 'flags'],
      ['emojiChanger', 'Emoji Changer', 'Replace the chat emoji font with Twemoji, Windows or Catmoji.', 'emoji', true, 'emoji'],
      ['soundChanger', 'Sound Changer', 'Replace the sounds shipped with Roblox by your own audio.', 'sound', true, 'sounds'],
      ['cursorChanger', 'Cursor Changer', 'Swap the pointer and keep it inside the Roblox window.', 'cursor', true, 'cursor'],
    ].map(([id, title, description, modIcon, hasSettings, settingsKind]) => ({
      id, title, description, icon: modIcon, hasSettings, settingsKind,
      enabled: id === 'fastFlags',
      asset: { file: '', rel: '', preview: '', size: 0 },
      assetFolder: 'content', filterLabel: 'Images',
    })),
  };

  // Stand-in data for the Profile page when index.html is opened on its own.
  const mockAccounts = {
    active: 1,
    accounts: [
      { userId: 1, username: 'fallen', displayName: 'fallen', savedAt: '2026-11-20 18:04', headshot: '' },
      { userId: 2, username: 'altsoldier', displayName: 'Alt Soldier', savedAt: '2026-11-09 21:37', headshot: '' },
    ],
    local() {
      return {
        accounts: this.accounts.map((account) => ({ ...account, active: account.userId === this.active })),
        activeUserId: this.active,
        signedInId: this.active,
        profileUserId: this.active,
        cookieFile: true,
        robloxRunning: false,
        store: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap\\Accounts.json',
      };
    },
    full() {
      const base = this.local();
      const account = this.accounts.find((entry) => entry.userId === this.active) || this.accounts[0];
      base.profile = {
        id: account.userId,
        username: account.username,
        displayName: account.displayName,
        description: 'Preview profile. The launcher fills this in from Roblox when it runs.',
        created: '2019-08-12T17:20:11.273Z',
        verified: false,
        banned: false,
        followers: 1284,
        following: 96,
        headshot: '',
        bust: '',
      };
      return base;
    },
  };

  function mockInit() {
    return {
      app: { name: 'DragonStrap', version: '1.13' },
      paths: {
        appData: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap',
        mods: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap\\Mods',
        config: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap\\config.json',
        flags: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap\\ClientSettings\\ClientAppSettings.json',
        roblox: 'C:\\Users\\you\\AppData\\Local\\Roblox\\Versions',
      },
      versions: [
        {
          folder: 'version-4ea8e85481e34f46', label: 'v-4ea8e85481e34f46',
          path: 'C:\\Users\\you\\AppData\\Local\\Roblox\\Versions\\version-4ea8e85481e34f46',
          modified: '2026-11-24 18:12', selected: mockStore.selected === 'version-4ea8e85481e34f46',
        },
        {
          folder: 'version-f0ea5da9412f4e35', label: 'v-f0ea5da9412f4e35',
          path: 'C:\\Users\\you\\AppData\\Local\\Roblox\\Versions\\version-f0ea5da9412f4e35',
          modified: '2026-11-02 09:41', selected: mockStore.selected === 'version-f0ea5da9412f4e35',
        },
      ],
      selectedVersion: mockStore.selected,
      mods: mockStore.mods,
      flags: { flags: [], path: 'C:\\Users\\you\\AppData\\Roaming\\DragonStrap\\ClientSettings\\ClientAppSettings.json', targetPath: '', enabled: true },
      sounds: {
        enabled: true,
        sounds: [
          { id: 'oof', file: 'oof.ogg', label: 'Death sound (oof)', ext: '.ogg', originalExists: true, originalPath: '', replaced: false, replacement: '', replacementSize: 0 },
          { id: 'jump', file: 'action_jump.mp3', label: 'Jump', ext: '.mp3', originalExists: true, originalPath: '', replaced: true, replacement: 'jump.mp3', replacementSize: 23000 },
          { id: 'volumeSlider', file: 'volume_slider.ogg', label: 'Volume slider', ext: '.ogg', originalExists: true, originalPath: '', replaced: false, replacement: '', replacementSize: 0 },
        ],
      },
      emoji: {
        active: 'win11',
        customName: '',
        sets: [
          { id: 'default', label: 'Roblox default (Twemoji)', description: 'The emoji font that ships with Roblox.', previewUrl: 'fonts/TwemojiMozilla.ttf', active: false },
          { id: 'win11', label: 'Windows 11', description: 'Segoe UI Emoji from Windows 11 22H2.', previewUrl: 'fonts/Win1122H2SegoeUIEmoji.ttf', active: true },
          { id: 'win10', label: 'Windows 10', description: 'Segoe UI Emoji from Windows 10 (April 2018).', previewUrl: 'fonts/Win10April2018SegoeUIEmoji.ttf', active: false },
          { id: 'catmoji', label: 'Catmoji', description: 'A cat-themed colour emoji font.', previewUrl: 'fonts/Catmoji.ttf', active: false },
        ],
      },
      cursor: {
        active: 'default',
        lock: true,
        center: false,
        customName: '',
        styles: [
          { id: 'default', label: 'Roblox default', description: 'The pointer that ships with the current client.', preview: '', active: true },
          { id: '2006', label: 'Classic 2006', description: "Roblox's original pointer (Bloxstrap preset).", preview: '', active: false },
          { id: '2013', label: 'Classic 2013', description: "Roblox's 2013 pointer (Bloxstrap preset).", preview: '', active: false },
          { id: 'custom', label: 'Custom image', description: 'A PNG of your own, copied as both cursor states.', preview: '', active: false },
        ],
      },
      optimize: mockOptimize(),
      robloxRunning: false,
      settingsUi: {
        antiAfk: false, closeToTray: false, launchMinimized: false, claimProtocol: true,
        promptMultiLaunch: true, tasx: false, disableCrashHandler: false, joinNotify: true, friendNotify: false, discordRpc: true,
        modsTarget: 'both', cpuLimit: 0, bgImage: '', fontFamily: '', pageZoom: 100,
        accent: '#a855f7', preLaunchCmd: '', postLaunchCmd: '', hasLastJoin: false,
        serverLinks: [], cursorPresets: [],
      },
      tab: 'mods',
    };
  }

  const mockOptimize = () => ({
    tweaks: [
      {
        id: 'grass', title: 'Terrain grass',
        description: 'Stops the client from drawing grass blades.', group: 'Performance',
        kind: 'choice', value: 'off',
        options: [{ value: '', label: 'Roblox default' }, { value: 'off', label: 'Hidden' }],
      },
    ],
    display: { width: 1920, height: 1080, framecap: 60, available: true, path: 'GlobalBasicSettings_13.xml' },
    report: { found: true, total: 12, accepted: 8, denied: 4 },
    flagsPath: '',
  });

  const mockSetups = () => ([
    { id: 'pvp', name: 'Dragon PvP', tagline: 'Competitive edge', description: 'Maximum frames, stripped visuals, sharp input. Built for ranked fights and tight movement.', accent: '#a855f7', icon: 'sword', builtin: true, active: false, mods: { fastFlags: true }, width: 0, height: 0, framecap: 0,
      tweaks: [{ id: 'msaa', value: '1' }, { id: 'qualityLevel', value: '1' }, { id: 'textureQuality', value: '0' }, { id: 'grass', value: 'off' }, { id: 'fpsCap', value: '240' }, { id: 'manualFullscreen', value: 'on' }, { id: 'fpsCounter', value: 'on' }, { id: 'dpiScale', value: 'off' }, { id: 'renderer', value: '' }, { id: 'lod', value: '' }, { id: 'sky', value: '' }] },
    { id: 'smooth', name: 'Smooth FPS', tagline: 'Low-end and laptop friendly', description: 'Trades visuals for stable frame times. Drops the window to 720p with a calm 120 FPS target.', accent: '#c79af2', icon: 'bolt', builtin: true, active: false, mods: { fastFlags: true }, width: 1280, height: 720, framecap: 120,
      tweaks: [{ id: 'msaa', value: '1' }, { id: 'qualityLevel', value: '1' }, { id: 'textureQuality', value: '0' }, { id: 'grass', value: 'off' }, { id: 'fpsCap', value: '120' }, { id: 'sky', value: 'gray' }, { id: 'fpsCounter', value: 'on' }, { id: 'dpiScale', value: 'off' }] },
    { id: 'cinematic', name: 'Cinematic High', tagline: 'Full eye candy', description: 'Top quality, 4x anti-aliasing and a frame cap that keeps the picture calm and sharp.', accent: '#c084fc', icon: 'gem', builtin: true, active: false, mods: { fastFlags: true }, width: 1920, height: 1080, framecap: 144,
      tweaks: [{ id: 'msaa', value: '4' }, { id: 'qualityLevel', value: '10' }, { id: 'textureQuality', value: '3' }, { id: 'lod', value: 'far' }, { id: 'fpsCap', value: '144' }, { id: 'fpsCounter', value: 'on' }] },
    { id: 'clean', name: 'Clean Slate', tagline: 'Stock Roblox', description: 'Wipes every optimization and switches every mod off. Roblox runs exactly as it ships.', accent: '#9ca3af', icon: 'refresh', builtin: true, active: true, mods: {}, width: 0, height: 0, framecap: 0, tweaks: [] },
  ]);

  function mockSend(type, payload = {}) {
    const init = mockInit();
    switch (type) {
      case 'setups/list':
        return Promise.resolve({ setups: mockSetups() });
      case 'setups/apply': {
        const list = mockSetups().map((setup) => ({ ...setup, active: setup.id === payload.id }));
        return Promise.resolve({ ...init, setups: list, message: 'Setup applied in preview.', issues: [] });
      }
      case 'setups/save':
        return Promise.resolve({ setups: mockSetups(), message: 'Setup saved in preview.' });
      case 'setups/delete':
        return Promise.resolve({ setups: mockSetups(), message: 'Setup removed in preview.' });
      case 'accounts/get':
        return Promise.resolve(mockAccounts.local());
      case 'accounts/profile':
        return Promise.resolve(mockAccounts.full());
      case 'accounts/save':
        return Promise.resolve({ ...mockAccounts.local(), message: 'Saved the demo account.' });
      case 'accounts/switch':
        mockAccounts.active = Number(payload.userId) || mockAccounts.active;
        return Promise.resolve({ ...mockAccounts.local(), message: 'Now signed in as the selected account.' });
      case 'accounts/remove':
        mockAccounts.accounts = mockAccounts.accounts.filter(
          (account) => account.userId !== Number(payload.userId));
        return Promise.resolve(mockAccounts.local());
      case 'app/init':
        return Promise.resolve(init);
      case 'opt/get':
        return Promise.resolve(mockOptimize());
      case 'opt/set':
        return Promise.resolve({ ...mockOptimize(), saved: true, mods: mockStore.mods });
      case 'opt/display':
        return Promise.resolve(mockOptimize());
      case 'mods/toggle': {
        const mod = mockStore.mods.find((entry) => entry.id === payload.id);
        if (mod) mod.enabled = Boolean(payload.enabled);
        return Promise.resolve({ mods: mockStore.mods, id: payload.id, enabled: Boolean(payload.enabled) });
      }
      case 'versions/select':
        mockStore.selected = payload.folder;
        return Promise.resolve({ ...init, label: init.versions.find((v) => v.folder === payload.folder)?.label });
      case 'versions/list':
        return Promise.resolve({ versions: init.versions, selectedVersion: mockStore.selected });
      case 'social/friends':
        return Promise.resolve({
          count: 3, online: 1, userId: 1, error: '',
          items: [
            { id: 1, name: 'fallen', displayName: 'fallen', headshot: '', online: true },
            { id: 2, name: 'altsoldier', displayName: 'Alt Soldier', headshot: '', online: false },
            { id: 3, name: 'builderman', displayName: 'builderman', headshot: '', online: false },
          ],
        });
      case 'social/groupsSearch':
        return Promise.resolve({
          count: 2,
          items: [
            { id: 111, name: 'Roblox Wiki Fans', member: false, role: '', members: 5000, emblem: '' },
            { id: 222, name: 'Dragon Strap testers', member: true, role: 'Owner', members: 42, emblem: '' },
          ],
        });
      case 'social/groupJoin':
        return Promise.resolve({
          count: 3, error: '', message: 'Joined the group. If it is approval-only, your request was sent instead.',
          items: [
            { id: 111, name: 'Roblox Wiki Fans', member: true, role: 'Member', members: 5000, emblem: '' },
            { id: 222, name: 'Dragon Strap testers', member: true, role: 'Owner', members: 42, emblem: '' },
          ],
        });
      case 'social/groupLeave':
        return Promise.resolve({
          count: 1, error: '', message: 'Left the group.',
          items: [{ id: 222, name: 'Dragon Strap testers', member: true, role: 'Owner', members: 42, emblem: '' }],
        });
      case 'update/check':
        return Promise.resolve({ current: '1.0.0', latest: '1.5', available: true, notes: 'Preview: faster startup and bug fixes.', url: 'https://example.invalid/DragonStrap-Setup-1.1.exe' });
      case 'update/install':
        return Promise.resolve({ started: true, message: 'Downloading…' });
      case 'license/status':
        return Promise.resolve({ licensed: true, plan: 'owner', expires: 'lifetime (owner)', machine: '5536b7c7cfe617c86a3b173bd232065c' });
      case 'premium/status':
        return Promise.resolve({ active: mockPremium.active, plan: mockPremium.active ? 'licensed' : 'none', keySuffix: mockPremium.active ? 'ABCD' : '', brand: 'selcouth' });
      case 'premium/activate': {
        const key = String(payload.key || '').trim();
        if (!key.startsWith('DS-') || key.indexOf('.') < 0 || key.split('.').length !== 2) {
          return Promise.reject(new Error('That premium key format is not right. Paste the full signed key exactly as given.'));
        }
        mockPremium.active = true;
        return Promise.resolve({ active: true, plan: 'licensed', keySuffix: key.split('.')[0].replace(/[^A-Za-z0-9]/g, '').slice(-4).toUpperCase(), brand: 'selcouth', message: 'Premium is active on this PC. Thank you for supporting selcouth.' });
      }
      case 'premium/deactivate':
        mockPremium.active = false;
        return Promise.resolve({ active: false, plan: 'none', keySuffix: '', brand: 'selcouth' });
      case 'servers/list':
        return Promise.resolve({
          placeId: payload.placeId, universeId: 383310974, count: 3,
          items: [
            { jobId: '9fc7d293-e939-43ac-a2ec-af35fe72e59f', playing: 7, maxPlayers: 12, fps: 58, ping: 12 },
            { jobId: '70e8bcd7-bca4-4a58-459a9affc4a22', playing: 11, maxPlayers: 12, fps: 60, ping: 18 },
            { jobId: '13988d42-ce76-4866-976a-3e361146cf07', playing: 3, maxPlayers: 12, fps: 59, ping: 24 },
          ],
        });
      case 'accounts/extras':
        return Promise.resolve({
          userId: payload.userId || 1,
          wearing: [
            { id: 86499666, name: 'Woman Torso', itemType: 'Torso', thumbnail: '' },
            { id: 12248137, name: 'Woman Right Arm', itemType: 'RightArm', thumbnail: '' },
          ],
          favorites: [{ placeId: 16868859430, name: 'Blox Fruits', creator: 'Gamer Robot Inc', visits: 66000000000, icon: '' }],
          created: [],
          groups: [{ id: 222, name: 'Dragon Strap testers', members: 42, emblem: '' }],
          preview: {
            friends: [{ id: 1, headshot: '' }], followers: [{ id: 2, headshot: '' }], following: [],
            friendsCount: 205, followersCount: 1, followingCount: 5,
          },
        });
      case 'accounts/signOut':
        return Promise.resolve({ ...mockAccounts.local(), activeUserId: 0, message: 'Signed out (preview).' });
      case 'launch/rejoin':
        return Promise.resolve({ launched: true, joined: true, placeId: '1234567890', uri: 'roblox-player://join+1234567890', version: 'v-4ea8e85481e34f46' });
      case 'versions/cleanOld':
        return Promise.resolve({ removed: 1, freedBytes: 123456789, issues: [], versions: init.versions, selectedVersion: mockStore.selected, message: 'Removed 1 old version(s), freed 117 MB.' });
      case 'globalSettings/list':
        return Promise.resolve({ entries: [{ name: 'FramerateCap', kind: 'int', value: '60' }, { name: 'GraphicsQuality', kind: 'int', value: '10' }], path: 'GlobalBasicSettings_13.xml', available: true });
      case 'globalSettings/set':
        return Promise.resolve({ entries: [{ name: 'FramerateCap', kind: 'int', value: payload.value }], path: 'GlobalBasicSettings_13.xml', available: true });
      case 'settings/set':
        return Promise.resolve({
          antiAfk: false, closeToTray: false, launchMinimized: false, claimProtocol: true,
          promptMultiLaunch: true, autoInstallVersions: true, tasx: false, disableCrashHandler: false, joinNotify: true, friendNotify: false, discordRpc: true,
          modsTarget: 'both', cpuLimit: 0, bgImage: '', fontFamily: '', pageZoom: 100,
          accent: '#a855f7', preLaunchCmd: '', postLaunchCmd: '', hasLastJoin: false,
          serverLinks: (init && init.settingsUi && init.settingsUi.serverLinks) || [], cursorPresets: [],
        });
      case 'instances/list':
        return Promise.resolve({
          instances: [
            { name: 'Main', folder: 'version-4ea8e85481e34f46', versionPath: 'C:/Users/you/AppData/Local/Roblox/Versions/version-4ea8e85481e34f46', root: '', main: true },
            { name: 'alt-one', folder: 'version-4ea8e85481e34f46', versionPath: 'C:/Users/you/AppData/Local/DragonStrap/Instances/alt-one/Roblox/Versions/version-4ea8e85481e34f46', root: 'C:/Users/you/AppData/Local/DragonStrap/Instances/alt-one', main: false, accountUserId: 0, accountName: '' },
          ],
        });
      case 'instances/create':
        if (!mockPremium.active) {
          return Promise.reject(new Error('Multi-instance is a Premium feature. Activate a premium key in the Premium tab.'));
        }
        return Promise.resolve({
          created: { name: 'alt-two', folder: 'version-4ea8e85481e34f46', versionPath: '…', root: 'alt-two', main: false },
          instances: [
            { name: 'Main', folder: 'version-4ea8e85481e34f46', versionPath: '…', root: '', main: true },
            { name: 'alt-two', folder: 'version-4ea8e85481e34f46', versionPath: '…', root: 'alt-two', main: false },
          ],
          message: `Instance '${payload.name}' created (preview).`,
        });
      case 'instances/setAccount':
        if (!mockPremium.active) {
          return Promise.reject(new Error('Multi-instance is a Premium feature. Activate a premium key in the Premium tab.'));
        }
        return Promise.resolve({ message: Number(payload.userId) ? 'Account assigned to this instance (preview).' : 'Account cleared (preview).', instances: (state.instances || []).map((i) => i.name === payload.name ? { ...i, accountUserId: Number(payload.userId) || 0 } : i) });
      case 'instances/launch':
        if (!mockPremium.active) {
          return Promise.reject(new Error('Multi-instance is a Premium feature. Activate a premium key in the Premium tab.'));
        }
        return Promise.resolve({ launched: true, instance: payload.name, pid: 4242, version: 'v-4ea8e85481e34f46', flagCount: 3, flagsApplied: true, issues: [] });
      case 'instances/delete':
        return Promise.resolve({ deleted: payload.name, message: `Instance '${payload.name}' deleted (preview).` });
      case 'catalog/search':
        return Promise.resolve({
          count: 3,
          items: [
            { id: 111, name: 'gothic messy vampire hair', creator: 'Rotcula', price: 65, priceStatus: 'Catalog', itemType: 'HairAccessory', thumbnail: '' },
            { id: 222, name: 'Wealthy Pure Ruby Crown', creator: 'Tazzers UGC Investors', price: 0, priceStatus: 'Free', itemType: 'Hat', thumbnail: '' },
            { id: 333, name: 'Cute Pink Kawaii Valentine Background', creator: 'Divine Backgrounds', price: 200, priceStatus: 'Catalog', itemType: 'Asset', thumbnail: '' },
          ],
        });
      case 'versions/latest':
        return Promise.resolve({ guid: 'version-4ea8e85481e34f46', version: '0.750.0.7502041', installed: true, installedFolders: ['version-4ea8e85481e34f46'] });
      case 'versions/installLatest':
        return Promise.resolve({ already: true, guid: 'version-4ea8e85481e34f46', message: 'Latest version is already installed (preview).' });
      case 'versions/installGuid':
        return Promise.resolve({ started: true, guid: payload.guid, message: `Installing ${payload.guid} in the background (preview).` });
      case 'manager/reinstallPlayer':
        return Promise.resolve({ started: true, path: 'C:/Temp/RobloxPlayerInstaller.exe', message: 'Installer started (preview).' });
      case 'flags/history':
        return Promise.resolve({ items: [{ index: 0, ts: '2026-12-15 11:00', count: 3 }], count: 1 });
      case 'flags/historyRestore':
        return Promise.resolve({ ...init.flags, flags: [{ key: 'FFlagDebugDisplayFPS', value: 'true' }], count: 1 });
      case 'servers/saveLink':
        return Promise.resolve({
          antiAfk: false, closeToTray: false, launchMinimized: false, claimProtocol: true,
          accent: '#a855f7', preLaunchCmd: '', postLaunchCmd: '', hasLastJoin: false,
          serverLinks: [{ name: payload.name || 'Server link', url: payload.url }], cursorPresets: [],
        });
      case 'servers/removeLink':
        return Promise.resolve({
          antiAfk: false, closeToTray: false, launchMinimized: false, claimProtocol: true,
          accent: '#a855f7', preLaunchCmd: '', postLaunchCmd: '', hasLastJoin: false,
          serverLinks: [], cursorPresets: [],
        });
      case 'cursor/presetSave':
      case 'cursor/presetApply':
      case 'cursor/presetDelete':
      case 'cursor/pullDesktop':
        return Promise.resolve({ ...init.cursor, presets: ['Mine'], active: 'custom', message: 'Done (preview).' });
      case 'social/login':
        return Promise.resolve({ started: true });
      case 'social/groups':
        return Promise.resolve({
          count: 2, userId: 1, error: '',
          items: [
            { id: 1, name: 'Roblox Wiki', member: true, role: 'Member', members: 3772203, emblem: '' },
            { id: 2, name: 'Dragon Strap testers', member: true, role: 'Owner', members: 42, emblem: '' },
          ],
        });
      case 'social/games':
        return Promise.resolve({
          count: 2, error: '',
          items: [
            { universeId: 1, placeId: 3351674303, name: 'Natural Disaster Survival', creator: 'Stickmasterluke', playing: 4120, icon: '' },
            { universeId: 2, placeId: 920587237, name: 'Adopt Me!', creator: 'Uplift Games', playing: 128340, icon: '' },
          ],
        });
      case 'flags/get':
        return Promise.resolve(init.flags);
      case 'flags/save':
        return Promise.resolve({ flags: payload.flags || [], saved: true, applied: false, count: (payload.flags || []).length });
      case 'flags/pickFile':
        return Promise.resolve({ canceled: false, text: '{"FFlagDebugDisplayFPS": true, "DFIntTaskSchedulerTargetFps": 240}' });
      case 'emoji/get':
        return Promise.resolve(init.emoji);
      case 'emoji/apply':
        init.emoji.active = payload.id;
        return Promise.resolve(init.emoji);
      case 'emoji/pickCustom':
        return Promise.resolve({ canceled: true });
      case 'sounds/list':
        return Promise.resolve(init.sounds);
      case 'sounds/pick':
        return Promise.resolve({ canceled: true });
      case 'sounds/clear':
        return Promise.resolve({ sounds: init.sounds.sounds });
      case 'sounds/audio':
        return Promise.resolve({ audio: '', original: Boolean(payload.original) });
      case 'cursor/get':
        return Promise.resolve(init.cursor);
      case 'cursor/save':
        init.cursor.active = payload.style;
        init.cursor.lock = Boolean(payload.lock);
        init.cursor.center = Boolean(payload.center);
        return Promise.resolve(init.cursor);
      case 'cursor/pickCustom':
        return Promise.resolve({ canceled: true });
      case 'mods/pickAsset':
        return Promise.resolve({ canceled: true, mods: mockStore.mods });
      case 'mods/clearAsset':
        return Promise.resolve({ mods: mockStore.mods });
      case 'launch':
        return Promise.resolve({ launched: true, version: 'v-4ea8e85481e34f46', files: 12, flags: true });
      case 'launch/studio':
        return Promise.resolve({ launched: true, studio: true, version: 'version-0000000000000000', flagCount: 0, flagsApplied: false, issues: [] });
      case 'launch/join': {
        const raw = String(payload.url || '').trim();
        const place = (raw.match(/(?:placeId=|roblox\.com\/(?:games|experiences)\/)(\d+)/i) || [])[1] || (/^\d+$/.test(raw) ? raw : '1234567890');
        const link = (raw.match(/[?&](?:privateServerLinkCode|linkCode)=([^&#\s]+)/i) || [])[1] || '';
        const share = (raw.match(/[?&]code=([0-9a-f-]{8,})/i) || [])[1] || '';
        const uri = share ? `roblox://navigation/share_links?code=${share}&type=Server`
          : link ? `roblox://experiences/start?placeId=${place}&linkCode=${encodeURIComponent(link)}`
            : `roblox://experiences/start?placeId=${place}`;
        return Promise.resolve({ launched: true, joined: true, placeId: place, uri, instance: payload.instance || 'main', version: 'v-4ea8e85481e34f46' });
      }
      case 'flags/catalogInfo':
        return Promise.resolve({ count: 19437, version: 'version-a6be0dc9d0dd480e', updated: '2026-12-15', source: 'MaximumADHD FVariables + theo offset dump' });
      case 'flags/refreshCatalog':
        return Promise.resolve({ count: 19437, version: 'version-a6be0dc9d0dd480e', updated: '2026-12-15', source: 'MaximumADHD FVariables + theo offset dump', message: 'Flag list updated — 19,437 flags.' });
      case 'flags/applyMemory':
        return Promise.resolve({ started: true });
      case 'flags/applyMemoryStatus':
        return Promise.resolve({ state: 'idle', message: '' });
      case 'flags/clear':
        return Promise.resolve({ ...init.flags, flags: [], count: 0, message: 'All flags removed.' });
      case 'flags/importText':
        return Promise.resolve({ ...init.flags, flags: [{ key: 'FFlagDebugDisplayFPS', value: 'true' }], count: 1, imported: 1, skipped: 0, issues: [], message: 'Imported 1 flag (preview).' });
      case 'flags/exportFile':
        return Promise.resolve({ canceled: false, path: 'C:/Users/you/Desktop/DragonStrap-FastFlags.json', count: 1 });
      case 'settings/openFolder':
        return Promise.resolve({ path: init.paths.mods });
      case 'store/products':
        return Promise.resolve({
          products: [
            {
              id: 'player', name: 'Roblox Player',
              description: 'The client that joins experiences. Dragon Strap writes your mods into this install.',
              url: 'https://www.roblox.com/download', installed: true,
              path: 'C:/Users/you/AppData/Local/Roblox/Versions/version-4ea8e85481e34f46',
              version: 'v-4ea8e85481e34f46', modified: '2026-11-24 18:12', size: 512000000,
            },
            {
              id: 'studio', name: 'Roblox Studio',
              description: 'The IDE for building and publishing experiences on Roblox.',
              url: 'https://www.roblox.com/download/studio', installed: false,
              path: '', version: '', modified: '', size: 0,
            },
          ],
        });
      case 'settings/reset':
        return Promise.resolve(init);
      default:
        return Promise.resolve({});
    }
  }

  /* ---------------------------------------------------------------- main */

  bindEvents();
  bootSplash();
  loadState();
})();
