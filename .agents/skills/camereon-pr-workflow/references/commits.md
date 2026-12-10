# PR を出す前にコミットを整える

エージェントは対話式のコマンド（`git rebase -i`、`git add -p`）を使えない。ここでは対話なしで整える手順をまとめる。**どれも push 前のコミットだけに使う。** push 済みなら書き換えず、新しいコミットを足す。

始める前に、作業中の変更がないこと（`git status` が clean）と、戻れる場所を確かめる。

```sh
git status --short                      # 何も出ないこと
git branch backup/<ブランチ> HEAD        # 失敗したらここへ戻れる。終わったら消す
```

## 小さな直しを前のコミットへまとめる

レビュー指摘や typo の直しを、元のコミットに入れる。

```sh
git commit --fixup=<元のコミット> -- <ファイル>
GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/main
```

`GIT_SEQUENCE_EDITOR=:` で編集画面を開かずに、`--autosquash` の並べ替えをそのまま実行する。

## 全部まとめてから分け直す

「wip」が並んでいる・分け方を最初から考え直したいとき。

```sh
git reset --soft origin/main            # 変更は残したまま、コミットだけ外す
git reset                               # いったんすべて未ステージに戻す
git add lib/core/detection/ test/core/detection/
git commit -m "refactor(address): ..."
git add lib/features/editor/ test/features/editor/
git commit -m "feat(editor): ..."
```

- ファイルの単位で分けられないとき（1ファイルに2つの目的）は、片方の変更を一時的に戻してコミットし、戻した分をあとで足す。無理に分けず、1コミットにまとめて本文に両方書いてもよい。
- 分けるたびに `mise run check`（少なくとも関係するテスト）が通るかを確かめる。途中のコミットでテストが落ちると `git bisect` で役に立たない。

## メッセージだけ直す

直前のコミットなら `git commit --amend -m "fix(face): ..."`。

それより前のコミットは、1行目が `amend! <元の要約>` の空コミットを作って autosquash する（`--fixup=amend:` は `-m`・`-F` と一緒に使えないため、メッセージを手で書く）。

```sh
printf '%s\n' 'amend! <元の要約そのまま>' '' 'fix(face): 新しい要約' '' '- 本文' > /tmp/msg.txt
git commit --allow-empty -F /tmp/msg.txt
GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/main
```

元のコミットのメッセージが、空行より後ろの内容に置き換わる。`git log` で確かめる。

## 終わったら

```sh
git log --format='%h %s' origin/main..HEAD   # 書式と分け方を最後に見る
git diff backup/<ブランチ> HEAD               # 中身が変わっていないこと（何も出ない）
git branch -D backup/<ブランチ>
```
