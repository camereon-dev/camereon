{{flutter_js}}
{{flutter_build_config}}

// 読み込みに数秒かかるので、描画の準備ができるまで案内を出しておく
_flutter.loader.load({
  onEntrypointLoaded: async (engineInitializer) => {
    const appRunner = await engineInitializer.initializeEngine();
    document.getElementById('loading')?.remove();
    await appRunner.runApp();
  },
});
