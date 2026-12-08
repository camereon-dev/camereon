@AGENTS.md

Claude Code では、`.claude/skills/`（`.agents/skills/` へのリンク）の skill が自動で使われる。指示の本体は上の `AGENTS.md` に置き、このファイルには Claude Code 固有のことだけを書く。

skill を作る・直すときは `skill-creator` プラグインを使う。`.claude/settings.json` で有効にしているので、初回にインストールを聞かれたら入れる（入っていなければ `/plugin install skill-creator@claude-plugins-official`）。
