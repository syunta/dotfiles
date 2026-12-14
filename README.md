# dotfiles

## tmux のウィンドウ一覧

ステータスバーのウィンドウ一覧に、各ウィンドウの選択中のペインが何をしているかを表示する
(`.tmux.conf` の `window-status-format`)。

```
0:claude*  1:$  2:pnpm  3:api:claude
```

- コマンドを実行中 : コマンドラインの先頭の語 (`claude --resume ...` なら `claude`)。
  `zsh/tmux-pane-command.zsh` が記録する `@command` から取る。
  `@command` に記録されないコマンド (複数行のコマンドなど) は、前面のプロセス名を表示する。
- プロンプトで待機中 : `$`
- 手で名前を付けたウィンドウ : 名前を先頭に残す (`3:api:...`)
- `test/tmux-window-status-test.sh` : 上記のテスト。使い捨ての tmux サーバーで動くので実環境には触らない。
