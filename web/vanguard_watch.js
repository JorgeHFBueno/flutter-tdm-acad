/* VANGUARD · notificação do exercício atual, espelhada no relógio.
 *
 * Carregado pela página (index.html) e pelo service worker
 * (vanguard_watch_sw.js, via importScripts). Os botões tocados no relógio
 * viram itens numa fila (IndexedDB) que o app aplica ao voltar a rodar:
 * nada se perde se a página estiver congelada com o celular bloqueado.
 */
(function (root) {
  'use strict';

  var TAG = 'vanguard-treino';
  var DONE_TAG = 'vanguard-treino-fim';
  // Mesmos valores de PerceivedEffort no Dart (sem "menos carga/repetições").
  var EFFORTS = { light: 'Leve', adequate: 'Adequado', high_fatigue: 'Fadiga intensa' };
  var DB_NAME = 'vanguard-watch';
  var STORE = 'pending';
  var CHANNEL = 'vanguard-watch';
  var SW_URL = 'vanguard_watch_sw.js';
  var SW_SCOPE = 'vanguard-watch/';
  var ENABLED_KEY = 'vanguard.watch.enabled';

  // ---- Compartilhado (página e service worker) ----

  function render(state, alert) {
    var done = state.sets || 0;
    var goal = state.goal ? '/' + state.goal : '';
    var next = state.load + ' × ' + state.reps;
    var body = done === 0
      ? 'Série 1' + goal + ' · ' + next
      : '✓ ' + done + goal + ' séries · próxima: ' + next;
    var actions = [{
      action: 'repetir',
      title: done === 0 ? 'Registrar série' : 'Repetir série'
    }];
    if (done > 0) actions.push({ action: 'concluir', title: 'Concluir' });
    return notification(state.exercise, body, actions, state, alert);
  }

  function notification(title, body, actions, data, alert) {
    return {
      title: title,
      options: {
        body: body,
        tag: TAG,
        icon: 'icons/Icon-192.png',
        renotify: !!alert,
        requireInteraction: true,
        data: data,
        actions: actions
      }
    };
  }

  function effortAction(value) {
    return { action: 'esforco:' + value, title: EFFORTS[value] };
  }

  // Pergunta de esforço após "Concluir". O navegador costuma limitar a
  // 2 botões: etapa 1 = Adequado / Outro…, etapa 2 = Leve / Fadiga intensa.
  function renderEffort(state, step, maxActions) {
    var actions;
    if (maxActions >= 3) {
      actions = [effortAction('light'), effortAction('adequate'), effortAction('high_fatigue')];
    } else if (step === 2) {
      actions = [effortAction('light'), effortAction('high_fatigue')];
    } else {
      actions = [effortAction('adequate'), { action: 'esforco-mais', title: 'Outro…' }];
    }
    return notification(state.exercise, 'Concluir: como foi o esforço?', actions, state, true);
  }

  function renderDone(state, effort) {
    var n = notification(
      state.exercise + ' concluído ✓',
      'Esforço: ' + (EFFORTS[effort] || effort) + ' · escolha a próxima no celular',
      [], { done: true }, true);
    n.options.tag = DONE_TAG;
    n.options.requireInteraction = false;
    return n;
  }

  // Estado otimista após "Repetir série", até o app confirmar.
  function afterRepeat(state) {
    var next = {};
    for (var k in state) next[k] = state[k];
    next.sets = (state.sets || 0) + 1;
    return next;
  }

  function sameState(a, b) {
    if (!a || !b) return false;
    return a.key === b.key && a.exercise === b.exercise && a.sets === b.sets &&
      a.goal === b.goal && a.load === b.load && a.reps === b.reps;
  }

  function openDb() {
    return new Promise(function (resolve, reject) {
      var req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = function () {
        req.result.createObjectStore(STORE, { autoIncrement: true });
      };
      req.onsuccess = function () { resolve(req.result); };
      req.onerror = function () { reject(req.error); };
    });
  }

  function enqueue(item) {
    return openDb().then(function (db) {
      return new Promise(function (resolve, reject) {
        var tx = db.transaction(STORE, 'readwrite');
        tx.objectStore(STORE).add(item);
        tx.oncomplete = function () { db.close(); resolve(); };
        tx.onerror = function () { db.close(); reject(tx.error); };
      });
    });
  }

  // Lê e esvazia a fila numa só transação.
  function drain() {
    return openDb().then(function (db) {
      return new Promise(function (resolve, reject) {
        var tx = db.transaction(STORE, 'readwrite');
        var store = tx.objectStore(STORE);
        var req = store.getAll();
        store.clear();
        tx.oncomplete = function () { db.close(); resolve(req.result || []); };
        tx.onerror = function () { db.close(); reject(tx.error); };
      });
    });
  }

  function notifyPending() {
    if (!('BroadcastChannel' in root)) return;
    var channel = new BroadcastChannel(CHANNEL);
    channel.postMessage('pending');
    channel.close();
  }

  root.vanguardWatchCore = {
    TAG: TAG,
    render: render,
    renderEffort: renderEffort,
    renderDone: renderDone,
    afterRepeat: afterRepeat,
    enqueue: enqueue,
    notifyPending: notifyPending
  };

  // ---- Só na página ----

  if (typeof document === 'undefined') return;

  var listeners = [];
  var regPromise = null;
  var lastState = null;
  var alertOnHide = false;

  function supported() {
    return 'serviceWorker' in navigator && 'Notification' in root &&
      'indexedDB' in root && root.isSecureContext;
  }

  function enabled() {
    try { return root.localStorage.getItem(ENABLED_KEY) === '1'; } catch (e) { return false; }
  }

  function active() {
    return supported() && enabled() && Notification.permission === 'granted';
  }

  function registration() {
    if (!regPromise) {
      // register() sozinho não troca um service worker já instalado: sem o
      // update(), o celular continuaria com a versão antiga após um deploy.
      regPromise = navigator.serviceWorker
        .register(SW_URL, { scope: SW_SCOPE, updateViaCache: 'none' })
        .then(function (reg) {
          reg.update().catch(function () {});
          return whenActive(reg);
        });
    }
    return regPromise;
  }

  // Na primeira instalação o worker ainda não está ativo, e showNotification
  // falharia ("No active registration").
  function whenActive(reg) {
    if (reg.active) return Promise.resolve(reg);
    var worker = reg.installing || reg.waiting;
    if (!worker) return Promise.resolve(reg);
    return new Promise(function (resolve) {
      worker.addEventListener('statechange', function () {
        if (worker.state === 'activated' || worker.state === 'redundant') resolve(reg);
      });
    });
  }

  function current(reg) {
    return reg.getNotifications({ tag: TAG }).then(function (list) {
      return list.length ? list[list.length - 1] : null;
    });
  }

  function display(state, alert) {
    var n = render(state, alert);
    return registration().then(function (reg) {
      return reg.showNotification(n.title, n.options);
    });
  }

  function show(json) {
    if (!active()) return;
    var state = JSON.parse(json);
    lastState = state;
    registration().then(current).then(function (existing) {
      // Já mostra isso (ex.: o próprio relógio acabou de atualizar).
      if (existing && sameState(existing.data, state)) return;
      alertOnHide = true;
      return display(state, false);
    }).catch(function (e) { console.warn('vanguardWatch.show', e); });
  }

  // all = também a confirmação de exercício concluído (fim do treino).
  function clear(all) {
    lastState = null;
    alertOnHide = false;
    if (!supported()) return;
    navigator.serviceWorker.getRegistration(SW_SCOPE).then(function (reg) {
      if (!reg) return;
      return reg.getNotifications().then(function (list) {
        list.forEach(function (n) {
          if (n.tag === TAG || (all && n.tag === DONE_TAG)) n.close();
        });
      });
    }).catch(function () {});
  }

  function fire() {
    listeners.forEach(function (cb) { try { cb(); } catch (e) { console.warn(e); } });
  }

  if ('BroadcastChannel' in root) {
    new BroadcastChannel(CHANNEL).onmessage = fire;
  }

  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible') {
      fire();
      return;
    }
    // Celular bloqueado/app em segundo plano: avisa uma vez, para o relógio
    // receber a versão mais recente (ele ignora o que chega com o celular em uso).
    if (alertOnHide && lastState && active()) {
      alertOnHide = false;
      display(lastState, true).catch(function () {});
    }
  });

  // Já ligado neste aparelho: atualiza o service worker ao abrir o app.
  if (active()) registration().catch(function () {});

  root.vanguardWatch = {
    supported: supported,
    enabled: enabled,
    active: active,
    setEnabled: function (value) {
      try {
        if (value) root.localStorage.setItem(ENABLED_KEY, '1');
        else root.localStorage.removeItem(ENABLED_KEY);
      } catch (e) {}
      if (!value) clear(true);
    },
    permission: function () {
      return supported() ? Notification.permission : 'unsupported';
    },
    requestPermission: function () {
      if (!supported()) return Promise.resolve('unsupported');
      return Promise.resolve(Notification.requestPermission());
    },
    show: show,
    clear: clear,
    drain: function () {
      if (!supported()) return Promise.resolve('[]');
      return drain().then(function (items) { return JSON.stringify(items); },
                          function () { return '[]'; });
    },
    onPending: function (cb) { listeners.push(cb); }
  };
})(typeof self !== 'undefined' ? self : this);
