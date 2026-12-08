/* VANGUARD · service worker da notificação do exercício (relógio).
 * Escopo próprio (vanguard-watch/): não interfere no service worker do Flutter.
 */
importScripts('vanguard_watch.js');

var core = self.vanguardWatchCore;

// Versão nova assume na hora (não espera fechar abas).
self.addEventListener('install', function () { self.skipWaiting(); });

function show(n) {
  return self.registration.showNotification(n.title, n.options);
}

// Fila para o app aplicar + aviso para a página, se estiver aberta.
function queue(item) {
  item.at = Date.now();
  return core.enqueue(item).then(core.notifyPending);
}

self.addEventListener('notificationclick', function (event) {
  var state = event.notification.data;
  var action = event.action;
  var hasState = state && state.key;
  var maxActions = (self.Notification && Notification.maxActions) || 2;

  if (action === 'repetir' && hasState) {
    event.waitUntil(Promise.all([
      queue({ action: 'repetir', key: state.key, sets: state.sets }),
      show(core.render(core.afterRepeat(state), true))
    ]));
    return;
  }

  if (action === 'concluir' && hasState) {
    event.waitUntil(show(core.renderEffort(state, 1, maxActions)));
    return;
  }

  if (action === 'esforco-mais' && hasState) {
    event.waitUntil(show(core.renderEffort(state, 2, maxActions)));
    return;
  }

  if (action.indexOf('esforco:') === 0 && hasState) {
    var effort = action.slice('esforco:'.length);
    event.notification.close();
    event.waitUntil(Promise.all([
      queue({ action: 'concluir', key: state.key, sets: state.sets, effort: effort }),
      show(core.renderDone(state, effort))
    ]));
    return;
  }

  // Toque no corpo da notificação: abre o app.
  event.notification.close();
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    .then(function (list) {
      for (var i = 0; i < list.length; i++) {
        if ('focus' in list[i]) return list[i].focus();
      }
      return self.clients.openWindow('./');
    }));
});
