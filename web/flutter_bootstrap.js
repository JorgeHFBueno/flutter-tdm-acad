{{flutter_js}}
{{flutter_build_config}}

// Build id of the code being loaded; the app compares it with the deployed
// flutter_bootstrap.js to offer "Nova versão disponível".
window.vanguardBuild = {{flutter_service_worker_version}};

_flutter.loader.load({
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
