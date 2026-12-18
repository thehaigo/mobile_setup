# MS-11: LiveView復帰の隔離試験

テスト専用。外部公開しない。生成したSQLiteのMS-00アプリにのみ `bash devtools/ms11/install-fixture.sh <app>` を適用する。MS-00のnpm設定とReleaseのビルド手順を使う。LiveViewのテスト用ページが起動時に開き、別のルートへ遷移すること自体も復帰テストの一部とする。

`devtools/ms00/README.md` の自動スモークと同じ環境変数（SimulatorのUUIDとビルド成果物、または隔離AVDの名前・シリアル・署名済みAPK、証跡出力先）を設定し、`bash devtools/ms11/verify-recovery.sh ios` または `android` を実行する。各OSで設定アプリを一時起動し、応答を待ちながら前景復帰を6回試し、続いてLiveViewの応答を待たずに3回切り替える。既存データがある端末・実機・共有エミュレータを使わない。

- 端末内PhoenixにCSRF付きで指示し、実WebViewがLiveViewから固有ID付きの返信を受け、同じIDを送り返したときだけ成功とする。サーバーが指示を受け付けただけでは合格しない。
- 復帰前後でアプリのPIDとJavaScriptのドキュメント識別子を揃える。ページが読み直されれば識別子が変わり不合格。
- 最後にLiveViewのWebSocketを強制終了する。新しいマウントID、元のドキュメント識別子、切断後に発行した操作IDが同時に一致することを確認。
- 試験ページにjoinしたLiveViewのWebSocketを、マウント時と操作確認時にサーバーで数え、観測された最大同時数が1であることを確認する。join前の接続試行数とWebContentプロセス終了後の復旧は対象外。古い試行の無効化は `node --test devtools/test_mobile_recovery.mjs` と `test/ios_bridge_recovery_gate.swift` でも別に検証する。
