# dotfiles

## セットアップ

```sh
curl https://mise.run | sh     # mise を ~/.local/bin/mise に入れる (Homebrew は先に入れておく)
git clone git@github.com:syunta/dotfiles.git && cd dotfiles
mise trust && mise run setup
```

`mise run setup` (`mise.toml`) は次の 3 つを順に実行する。何度実行してもよい。

1. `brew bundle --no-upgrade` : `Brewfile` のパッケージを入れる
2. `sh create_symlink.sh` : このリポジトリのファイルをホームディレクトリにリンクする
3. `mise install` : `mise/config.toml` (`~/.config/mise/config.toml` のリンク先) の言語とツールを入れる

どちらに置くか :

- mise (`mise/config.toml`) : 言語と、シェルからしか使わないコマンド。
  ここに書くのはこのマシン全体の版で、プロジェクトごとの版は各リポジトリの `mise.toml` が決める。
- Homebrew (`Brewfile`) : mise に無いものと、シェルの外から呼ばれるもの
  (git が呼ぶ `gh` と `betterleaks`、tmux や通知のクリックが呼ぶ `tmux`・`jq`・`terminal-notifier`)。
  mise の置き場所は版ごとに変わり、シェルを通さないと PATH に入らないので、変わらないパスが要るものは移さない。

`.zprofile` は mise の shims を PATH の先頭に入れる (プロンプトを出さないシェルでも効く)。
`.zshrc` は対話シェルを `mise activate` に切り替える。

## tmux / Claude Code session の復元

PC 再起動で消える tmux session・タブと、各タブで動いていた Claude Code session を復元する。

- `bin/tmux-snapshot` : 保存。`.tmux.conf` の `status-right` から status 更新のたび (15秒おき) に呼ばれ、
  変化があったときだけ `~/.local/state/tmux-snapshot/snapshot-*.json` に書き出す。
  残すのは、直近 30 世代、それより前は 1 時間ごとの最後の 1 つ (snapshot のある 48 時間ぶん)、
  前回の tmux サーバーの最後の状態。
  tmux が付けたウィンドウ名 (中のプログラムの名前。`prefix + w` の一覧を開くと `[tmux]` になる) は保存しない。
  復元されないものなので、変わるたびに世代を使わない。
  `prefix + w` の一覧で畳んだセッション・開いたウィンドウも保存し、`tmux-restore` で戻す。
- `bin/tmux-restore` : 復元。再起動後に手で実行する。先に `tmux new` してしまった後でも実行できる。
- `zsh/tmux-pane-command.zsh` : 各ペインで実行中のコマンド (`pnpm dev` など) を tmux のペインオプション
  `@command` に記録する zsh フック。`.zshrc` から読み込む。コマンドが終了すると記録は消えるので、
  復元されるのは保存時点でまだ動いていたコマンドだけ。
- `test/tmux-restore-test.sh` : 上記のテスト。使い捨ての tmux サーバーで動くので実環境には触らない。

```sh
tmux-restore        # 今の tmux サーバーが起動する前の最後の snapshot (= 再起動前の状態) から復元
                    # 同名 session が既にあればその session には触らない
tmux-restore -t     # 実行中だったコマンドを実行せず、プロンプトに入力するだけにする
tmux-restore -n     # 何が復元されるかだけ表示
tmux-restore -l     # snapshot 一覧
tmux-restore FILE   # 指定した snapshot から復元
tmux attach
```

実行中だったコマンドは各タブで自動的に再実行される (`-t` を付けると入力だけで止まる)。
複数行のコマンドは復元しない。

各タブの Claude Code は `claude --resume <session id>` で再開される。
session id は Claude Code が書き出す `~/.claude/sessions/<pid>.json` (非公開の内部形式) から取得している。

## tmux のウィンドウ一覧

ステータスバーのウィンドウ一覧に、各ウィンドウの選択中のペインが何をしているかを表示する
(`.tmux.conf` の `window-status-format`)。

```
0:claude*  1:$  2:pnpm  3:api:claude
```

`prefix + w` の一覧も同じ表示にする。こちらはペインの行も出るので、選択中でないペインの状態も分かる。
プログラムが付けたペインのタイトル (Claude Code の話題など) は後ろに残し、
新しいペインに入っているホスト名は表示しない。

```
(0)  - work: 4 windows (attached)  ?1  !1  ...1
(1)  ├─> + 0: claude...*: "✳ タイトル"
(2)  ├─> + 1: claude?: "✳ タイトル"
(3)  ├─> + 2: claude!: "✳ タイトル"
(4)  └─> + 3: api:pnpm
(5)  + other: 5 windows  !2
```

- 色はステータスバーのウィンドウ一覧と同じ。基本の文字色は淡い藤色 (`colour146`) で、
  プログラムの出力の白とも、状態の色とも重ならない。ステータスバーでは、表示中のウィンドウだけ明るい太字になる。
- Claude Code は状態で色を付ける : 回答待ち (`?`) は赤、作業中 (`...`) は黄、
  終わってまだ見ていない (`!`) は緑、バックグラウンド待ち (`&`) は水色。入力待ちは基本の色のまま。
  一覧で選択中の行は tmux の選択色になる。
  一覧を開いているあいだは、ステータスバーの右端が時計の代わりに印と色の説明になる
  (`? 回答待ち  ! 未読  ... 作業中  & バックグラウンド待ち`、`.tmux.conf` の `@tree_legend`)。
- セッションの行は、そのセッションの全ウィンドウにある Claude Code を数える :
  `?` 回答待ち、`!` 終わってまだ見ていない、`...` 作業中。数えるものが無ければ何も出さない。
  セッションを畳んでいても、用事のある場所が分かる。
- 畳む・開く : 行の上で `-` (または `h`、`←`) で畳み、`+` (または `l`、`→`) で開く。
  `Alt + -` でセッションを全部畳み、`Alt + +` で全部開く。
- 畳んだ・開いた状態は、一覧を閉じても残る。次に `prefix + w` で開いたとき同じ形で出る。
  `prefix + Ctrl-w` の一覧は別で、いつもセッションを全部開いた形で出る。そこで畳んでも残らない。
  tmux 自身は閉じると忘れるので、`.tmux.conf` と `bin/tmux-tree` で補っている :
  - 一覧を開いているあいだだけキーテーブルを `tree` に替え、畳む・開くキーを押した行を記録する
  - 閉じたときに、記録をセッション (`@tree_shut`) とウィンドウ (`@tree_open`) のオプションに移す。
    名前を変えても状態は付いてくる。tmux サーバーを再起動すると消えるが、
    `bin/tmux-snapshot` が保存していて `tmux-restore` で戻る
  - 開くときに `bin/tmux-tree` が、同じ形になるキー操作を一覧に送る。カーソルは今いるウィンドウの行
    (そのセッションを畳んであればセッションの行) に置く
  - `bin/tmux-tree` が無ければ、tmux の初期状態 (セッションは開き、ウィンドウは畳む) で開く
  - 記録のために tmux のコマンドプロンプト (`prefix + :`) の履歴に `spy "%%%"` が 1 行残る
  - 一覧でタグ (`t`) を付けた行があるあいだは、記録が正しく取れない
- `prefix + Ctrl-w` (Ctrl を押したまま `b`、`w`) : 同じ一覧を、Claude Code のペインだけに絞って開く。Claude Code の無いセッションは出ない。

- コマンドを実行中 : コマンドラインの先頭の語 (`claude --resume ...` なら `claude`)。
  `zsh/tmux-pane-command.zsh` が記録する `@command` から取る。
  `@command` に記録されないコマンド (複数行のコマンドなど) は、前面のプロセス名を表示する。
- プロンプトで待機中 : `$`
- 手で名前を付けたウィンドウ : 名前を先頭に残す (`3:api:...`)
- Claude Code : 状態を印で示す。`claude...` は作業中、`claude?` は許可や質問への回答待ち、
  `claude&` はバックグラウンドの作業 (サブエージェント、コマンド、予約など) を残して止まっている、
  印のない `claude` は次の入力待ち。
  作業が終わってからまだそのペインを見ていなければ、後ろに `!` が付く (`claude!`、`claude&!`)。
  通知を出したときに付き、通知が消えるのと同じとき (そのペインを見たとき) に消える。
  状態は Claude Code の hooks が `claude/hooks/tmux-claude-state.sh` を呼び、ペインオプション `@claude` に書く。
- `test/tmux-window-status-test.sh` : 上記のテスト。使い捨ての tmux サーバーで動くので実環境には触らない。
- `test/tmux-tree-test.sh` : 一覧の畳んだ状態が残ることのテスト。使い捨ての tmux を 2 つ使い
  (一覧にはクライアントが要るので、片方がもう片方の画面になる)、実際にキーを送って画面を読む。

### Claude Code の hooks

`claude/hooks/tmux-claude-state.sh` は `~/.claude/hooks/` にリンクする。
hooks の登録は `~/.claude/settings.json` (dotfiles の管理外) に手で書く。
イベントごとに `sh ~/.claude/hooks/tmux-claude-state.sh <状態>` を呼ぶ。

| 状態 | イベント (かっこ内は matcher) |
|---|---|
| `busy` | `UserPromptSubmit`、`PostToolBatch`、`PermissionDenied` |
| `ask` | `PermissionRequest`、`Notification` (`permission_prompt\|elicitation_dialog\|elicitation_url_dialog`)、`PreToolUse` (`AskUserQuestion\|ExitPlanMode`) |
| `idle` | `Stop`、`StopFailure`、`Interrupt`、`SessionStart` (`startup\|resume\|clear`) |
| `clear` | `SessionEnd` |

`idle` で呼ばれても、hook の入力にバックグラウンドのタスクか予約が残っていれば
(`Stop` の `background_tasks` と `session_crons`)、状態は `wait` (`claude&`) になる。
公開したアーティファクト (ページ) ごとに Claude Code が残す見張り (`live updates for artifact ...` という monitor) は数えない。
ユーザーがページにコメントを送ったときにセッションを起こすだけで、作業は残っていない。

同じスクリプトが macOS の通知も出す。
`terminal-notifier` (`Brewfile` にある) があればそれで出し、通知をクリックするとそのペインに移る。
無ければ `osascript` で出し、クリックしても移らない。

- `claude?` になったとき (回答待ち) と、`claude...` が終わったとき (完了) に出す
- 止まっても、セッションを自分で再開させるもの (サブエージェント、ワークフロー、モニター、予約など) が
  残っていれば出さない。まだ終わっておらず、することもない。
  残りがバックグラウンドのコマンドだけなら出す。開発サーバーのように終わらないものかもしれない
- タイトル : 「Claude Code: 完了 · work:4」のように、起きたこととセッション名・ウィンドウ番号。
  起きたことは「完了」「質問」「許可待ち」のどれか。
  macOS 上の差出人は通知を出したプログラム (terminal-notifier か、`osascript` なら「スクリプトエディタ」) になるので、ここに Claude Code と書く
- サブタイトル : ペインのタイトル (Claude Code が付けるセッションの話題)
- 本文 : hook の入力から取る (`jq`)。完了なら Claude の最後のメッセージの冒頭、回答待ちなら質問文か、許可を求めているツールとコマンド。
  取れなければディレクトリ名
- そのペインを見ているあいだは出さない。「見ている」は、ウィンドウの選択中のペインで、かつターミナルにフォーカスがあること。
  フォーカスは `.tmux.conf` の `focus-events on` で tmux に伝わる。
- クリックすると、ターミナルが前面に出て、そこの tmux クライアントが通知のペイン (セッション・ウィンドウ・ペイン) に切り替わる。
  切り替えるのは、フォーカスのあるクライアント。前面に出たタブが tmux でなければ、最後に使ったクライアント。
  ターミナルは、tmux サーバーを起動したアプリ (環境変数 `__CFBundleIdentifier`)。
- `prefix + Ctrl-t` で、クリックで移る前に見ていたペインに戻る。もう一度押すと、通知のペインに行く (2 つのあいだを行き来する)。
  移る前のペインは tmux のオプション `@jump_back` が覚えている。一覧 (`prefix + w`) などで移ったときは覚えない
- 同じペインの新しい通知は、前の通知を置き換える。
  通知は、そのペインを見たとき (ペイン・ウィンドウ・セッションを切り替えて表示した、ターミナルに戻った) と、
  セッションを終えたときに消す。見たかどうかは `.tmux.conf` の `set-hook` が調べさせる。
  見ていないあいだは、セッションが先へ進んでも消さない。
  通知センターに残るのは、まだ見ていないペインの通知だけになる。
  通知が残っていることはペインオプション `@claude_notified` が覚えていて、ウィンドウ一覧の `!` もこれを見る
- 通知は terminal-notifier (`osascript` なら「スクリプトエディタ」) の名前で出る。出ないときは、システム設定の「通知」でその名前のアプリを許可する。
  履歴には入るのにバナーが出ないときは、集中モードが止めている。そのモードの「通知を許可」のアプリに足す。
  `terminal-notifier -diagnose` で、許可の状態を見られる。
- 調べるとき : `~/.cache/tmux-claude-state.log` を作ると、hook の呼び出しごとに 1 行を足す
  (時刻、ペイン、呼び出した hook、状態の変化、ペインを見ていたか、通知を出したか消したか)。消すと止まる

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "sh ~/.claude/hooks/tmux-claude-state.sh idle", "timeout": 5 }] }
    ],
    "PreToolUse": [
      {
        "matcher": "AskUserQuestion|ExitPlanMode",
        "hooks": [{ "type": "command", "command": "sh ~/.claude/hooks/tmux-claude-state.sh ask", "timeout": 5 }]
      }
    ]
  }
}
```

## Claude Code のセッション名の付け直し

Claude Code はセッションの名前 (ペインのタイトルにも出る) を最初のプロンプトから 1 回だけ付ける。
作業が別の話題に移っても変わらないので、`claude/hooks/session-title.sh` が付け直す。

- プロンプトのたびに呼ばれ、直近 10 件のプロンプト (1 件 300 文字まで) を控える
- 10 プロンプトごとに、控えたプロンプトと最新の recap を Haiku に渡して名前を作らせる。
  裏で動かすので、プロンプトの送信は待たされない
- recap は、席を外して戻ったときに Claude Code が出す 1 行の要約 (`recap: ...`)。
  会話の記録 (transcript) に `away_summary` として残っているものを読む。
  記録の形式は Claude Code の内部のものなので、変わって読めなくなったらプロンプトだけで作る
- できた名前は、次のプロンプトのときに Claude Code に渡す (`/rename` と同じ扱いになる)
- `/rename` や `--name` で手で付けた名前は上書きしない
- 名前を作る呼び出しは、設定・ツール・MCP サーバーを読み込まず、セッションも保存しない。
  1 回あたり入力 900 トークン前後、出力 150〜200 トークン (Haiku)
- 控えは `~/.local/state/claude-session-title/<セッション id>/` に置く。30 日使わなかったものは消す
- `test/claude-session-title-test.sh` : 上記のテスト。偽の `claude` を使うので何も送らない

`claude/hooks/session-title.sh` は `~/.claude/hooks/` にリンクする。
登録は `~/.claude/settings.json` (dotfiles の管理外) の `UserPromptSubmit` に足す。

```json
{ "type": "command", "command": "sh ~/.claude/hooks/session-title.sh", "timeout": 5 }
```

## Claude Code のステータスライン

Claude Code の画面下の 1 行に、セッション id と、Claude Code が渡してくるセッションの情報を出す (`claude/statusline.sh`)。

```
session: 7e60cb73-8199-4303-83a8-47e18a95e048 · ctx 42% · 5h 31% (18:20) · 7d 12% · PR #9420 ✓
```

- `session` : セッション id。`claude --resume <id>` に使う。必ず出す
- `ctx` : コンテキストの使用率。100% で Claude Code が圧縮する
- `5h`、`7d` : プランの利用枠 (5 時間枠、7 日枠) の使用率と、枠が回復する時刻。
  7 日枠の時刻は、半分を使ってから出す
- `PR` : そのブランチの PR と、レビューの状態の印 (`✓` 承認済み、`✗` 修正依頼、`⋯` レビュー待ち、`✎` 下書き)
- Claude Code が渡してこないものは出さない (最初の応答の前の利用枠、PR の無いブランチなど)
- 色 : 基本は tmux のステータスバーと同じ淡い藤色。使用率は 60% から黄、85% から赤。
  PR は承認済みが緑、修正依頼が赤
- 全部で 95 桁ほど。ペインの幅に収まらないときは、セッション id を 1 行目、残りを 2 行目に分ける
- `test/claude-statusline-test.sh` : 上記のテスト

`claude/statusline.sh` は `~/.claude/statusline.sh` にリンクする。
登録は `~/.claude/settings.json` (dotfiles の管理外) に手で書く。

```json
{
  "statusLine": { "type": "command", "command": "sh ~/.claude/statusline.sh" }
}
```
