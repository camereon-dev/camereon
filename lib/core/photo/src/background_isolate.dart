import 'dart:isolate';

/// 重い画素の処理を別の isolate で動かし、UI を止めない。
Future<R> runInBackground<R>(R Function() work, {String? debugName}) =>
    Isolate.run(work, debugName: debugName);
