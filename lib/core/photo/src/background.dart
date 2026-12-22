// Web には isolate がないため、Web プレビューでは同じスレッドで動かす実装に切り替える。
export 'background_isolate.dart'
    if (dart.library.js_interop) 'background_web.dart';
