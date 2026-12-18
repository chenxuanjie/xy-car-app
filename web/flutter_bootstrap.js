{{flutter_js}}
{{flutter_build_config}}

// Use the same build version for the entry point and worker.
const stationBuild = {{flutter_service_worker_version}};
for (const build of _flutter.buildConfig.builds) {
  if (build.mainJsPath) {
    const entrypoint = new URL(build.mainJsPath, document.baseURI);
    entrypoint.searchParams.set("build", stationBuild);
    build.mainJsPath = entrypoint.href;
  }
}

_flutter.loader.load({
  serviceWorkerSettings: {
    serviceWorkerVersion: stationBuild,
  },
});
