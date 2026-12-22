/// Web プレビュー用。isolate がないので同じスレッドで動かす。
Future<R> runInBackground<R>(R Function() work, {String? debugName}) async {
  // 処理中の表示を先に描けるよう、1回イベントループに戻してから始める
  await Future<void>.delayed(Duration.zero);
  return work();
}
