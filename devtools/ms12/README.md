# MS-12 描画プロセス終了後の復帰

MS-00の隔離SQLite基準台にMS-11のfixtureを適用し、**使い捨ての生成アプリにだけ**次を実行する。

```sh
bash devtools/ms12/install-fixture.sh /path/to/ms_baseline
bash devtools/ms12/android-fault-fixture.sh /path/to/ms_baseline
```

Phoenixをコンパイルし、assetsを作り直してから、MS-00と同じ手順でReleaseをビルドする。AndroidはAPI 33以上の専用AVDと、検証専用鍵で署名したAPKを使う。終了トリガーを含むAPKを実機や共有端末に配布しない。

MS-11の検証と同じ環境変数を使い、以下を両OS（`ios` / `android`）で実行する。

```sh
bash devtools/ms12/verify-renderer.sh ios recover
bash devtools/ms12/verify-renderer.sh ios unavailable
```

- `recover`: 通常起動したアプリで操作応答を確認し、実際の描画プロセスだけを終了する。同じアプリPIDのまま、自動復旧1回、新しいドキュメント、起動時とは異なるルートへLiveViewのpush_patchで移動した後のパスとクエリ、異なる操作IDへの応答を照合する。
- `unavailable`: 描画プロセス終了後、そのルートだけに503を返す。自動復旧が1回で止まり、正常復帰と記録されないことを確認する。続いてネイティブの再試行表示を目視確認する。
- iOSはSimulatorと対象アプリのデータコンテナが特定できる場合だけ、そのアプリのWebContentプロセスにシグナルを送る。複数候補または帰属不明なら停止する。
- Androidはfixtureの有効なWebViewから公式の `WebViewRenderProcess.terminate()` を呼ぶ。アプリ本体を止めるテストではない。
- 通常の復帰・通信切断はMS-11の検証を再実行する。ここでは物理端末、OSによるメモリ圧迫、書き込み中断は検証しない。
