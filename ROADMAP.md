# MobileSetup ロードマップ：壊れにくく、小さく、拡張できるモバイル基盤

## ゴール

MobileSetupから生成したPhoenixアプリが、iOS・Androidの実機で、普段の利用・中断・障害からの復帰まで安定して動く。DBやネイティブ機能を使わないアプリはその依存を同梱せず、NIFやOS機能が必要なアプリだけ追加できる。完了はソース変更やビルド成功だけでなく、実機の結果とRelease成果物から判定する。

このファイルは実行順・受入基準の正本。チケット選定、Project状態、独立レビュー、途中経過の記録は 作業時の運用指示 に従う。下の ID は計画内の固定キーで、GitHub Issue番号ではない。Issue化する前に既存課題・親子・依存先を照合し、同じ作業を登録しない。本書作成時点ではProject #3の閲覧権限不足（read:project）のため、ボードの項目・状態・チケット対応は未確認。実機検証の待ちがあっても、契約設計・再現ハーネス・配布物監査など独立した作業は進める。

## 現状と変更の境界

- 計画時の基準は `44f0b2d`。着手時にクリーンな作業先で対象コミット・タグを確定する。ローカルにない実装を「未実装」と断定せず、対象版のテンプレートで確認する。
- 既存資産：Swift/Kotlinのネイティブシェル、WebView＋ローカルPhoenix、既存Bridge、iOS/Androidのruntime選択・preflight、任意のphoto_picker。対象入口は `lib/mix/tasks/`、`priv/xcodegen/TemplateApp/`、`priv/android_sample/app/src/main/`、`lib/mobile_setup/{plugin_installer,runtime_catalog,ios_split_runtime,android_nif_assets}.ex`。既存の [runtime分析](docs/runtime-profile-analysis.md)、[プラグイン仕様](docs/mobile-plugins.md) を再利用する。過去のDebug計測は現行Releaseの基準にしない。
- MobileSetupは生成・配布・シェルと診断を担当。MobileNewは生成側の統合確認、runtimeのビルド元は対応バイナリの供給側。既存生成アプリは再生成で上書きせず、明示更新手順と移行fixtureを用意する。
- 当面はWebView／OTP構成を維持。別エンジン移行、全面的な別プロセス化、任意バイナリの実行時ダウンロード・ロードは対象外。Android Turso対応は既存サポートと見なさず、要求・上流提供・実行確認がそろった場合の別課題にする。

## 破綻させないための約束

1. 健全なら再読み込みしない。LiveView切断、描画プロセス消失、Endpoint不応答、アプリプロセス終了を同じ復帰処理にしない。
2. 復帰後に、同じアカウントの安全な画面・復元対象にした下書き・確定済みデータを維持する。保存成功が不明なら自動再送しない。失敗したのに成功と見せない。復旧中に長く待たせる場合は、状態と再試行・安全な戻り先を表示する。
3. 追加機能なしでも起動する。含まれないNIFや未対応OSは、生成・ステージ・リンクの早い段階で分かるか、任意機能として利用不可を返す。暗黙に重い構成へ切り替えない。
4. アプリ本体が落ちた場合、同一プロセス内からの復帰やOSによる自動再起動は約束しない。次回起動で再開する設計とする。OTP監視が扱うのは主にBEAMプロセスの失敗であり、同居するNIFの致命的クラッシュを捕捉できるわけではない。

## 実装順・受入基準

| ID・親 | 依存 | 実装すること | 受入基準・証跡 |
| --- | --- | --- | --- |
| MS-00 基準台 | なし | MobileNewから同じPhoenixサンプルをDBなし／SQLiteで生成。保存フォーム、一覧、ネイティブ呼び出しと故障注入用のテスト専用入口を用意。コミット・生成オプション・runtime digest・OS/API・ABI・Build設定固定。 | 両OSビルド、シミュレータ/エミュレータsmoke、両実機Releaseの採取手順が再実行できる。実機待ちは未検証として切り分け、基準台の他部分を進める。 |
| MS-11 復帰 / 接続 | MS-00のハーネス | iOS Swift／Android Kotlinの状態判定を、Bridge・画面操作・OS lifecycleから分離。単一復帰試行、世代ID、上限付き待機。Socket再join後の操作応答を成功条件にする。 | 健全な前景復帰とLiveView切断でWebViewの作り直し・ページリロード0。背景⇄前景の連続操作で多重接続・古い試行からの表示上書き0。 |
| MS-12 復帰 / 描画 | MS-11の状態契約 | iOSのWebContent終了通知で再ロードを制御。Android API 26+では終了したWebViewを破棄・再生成しBridgeを再接続。復元先は現在のローカルEndpointの許可ルートのみ。 | 描画プロセス消失後に同じ対象画面で操作可能。単なるEndpoint遅延でWebViewを入れ替えない。再構築は1障害につき原則1回、その後は再試行UIに着地。 |
| MS-13 復帰 / 本体と書き込み | MS-11の状態契約、確定版はMS-12後 | OSのプロセス終了やBEAM/Endpoint起動失敗を別扱い。アカウント・スキーマ版付きの最小再開情報を保存。下書きは許可フィールドだけを物理保存し、機密・認証情報は含めない。セッションが違う場合は復元しない。書き込みは結果確認、冪等キー対応がある場合のみ明示して再実行。 | OS終了後の手動再起動で安全に再開。「サーバー側で確定したが応答前に中断」と「未確定」の両方で重複0・誤成功0。再開情報の破損・アカウント切替・旧スキーマは安全な画面に戻る。 |
| MS-21 軽量化 / 計測と分解 | MS-00のRelease基準 | `app.zip`、BEAMアプリ、静的リンク差分、OS別出荷パッケージ、同梱ABI、展開後データを分解。既存runtime分析をReleaseで再計測。 | iOSの配布サイズとAndroidの対象機器split、インストール＋初回展開後の占有量、アプリとWebViewのメモリを別々に記録。Debug APK・SDKライブラリ容量・Hexパッケージ容量を製品容量と混同しない。 |
| MS-22 軽量化 / Release構成 | MS-21 | DBなし／SQLiteをまず比較。二重同梱、不要なABI配布、診断専用Dev依存を優先。TLSや再接続に必要なOTPモジュールを推測で外さない。起動時解凍の同時保持・画像/Bridgeバッファ・画面再生成時の参照を計測し、効果のあるものだけ修正。 | DBなしにSQLiteのNIFアーカイブ・リンク登録がない。起動・復帰・HTTPS・DB切替・生成アプリ更新の回帰なし。サイズ・メモリの前後差と、副作用を同じ条件で提示する。 |
| MS-31 NIF / 宣言と解決 | MS-00のfixture。MS-11と並行可 | UIプラグインの `mobile-plugin.json` と、NIFバイナリ/ABIの契約を分ける。runtime catalogへ必要最小限の拡張を設計。機能ID、version、OTP/対象OS・SDK/ABI、device/simulator、リンク方式、artifactの固定URL・SHA-256、登録シンボル、衝突/依存を宣言。既存のstage/preflightを入口にする。 | 欠損・不整合・競合・未対応slice・破損をビルド前に診断。ステージの再実行は冪等、不正な入力で既存成果物を壊さない。未指定なら追加バイナリの取得・同梱なし。 |
| MS-32 NIF / 両OSの最小実装 | MS-31 | 小さなテストNIFで「選ぶ→取得→登録→Releaseリンク→端末上のElixir呼び出し」を通す。iOSは既存静的登録・署名前のリンク境界、Androidは現在のABI別パスに統合。動的ロードと静的登録を同一扱いしない。時間のかかる処理はdirty scheduler等へ分離し、並行数・入力サイズ・ネイティブ資源を制限する。OSのUI機能は既存Bridgeを優先。 | 追加あり／なし、互換性不一致、反復呼び出し、例外、メモリ増加、UI応答性を確認。iOS arm64実機とSimulator、Android arm64実機と対応ABIのエミュレータを区別して記録。署名済みReleaseに本番故障注入入口を含めない。 |
| MS-33 NIF / 実用モジュール | MS-32・MS-22 | 既存SQLiteを最初の移行先とし、既存構成との互換を先に確認。次の候補はiOS TursoEx。上流profileとOTP/versionが一致した場合にだけ統合テストへ進む。 | SQLiteなしでは含まれず、ありでは生成→初回起動→保存→再開→アップグレードを通す。TursoExはリンク・単体SQL・同期を別々に報告。同期が未検証なら完了に含めない。 |
| MS-90 リリース判定 | MS-11〜13、MS-21〜22、MS-31〜33のリリース対象分 | 移行手順、互換表、サイズ・メモリ予算、known limitsをREADME等に反映。クリーン生成と既存サンプルの更新の両方をレビュー。 | 両実機Releaseの結果、成果物・ログ・計測値・独立レビューを紐付ける。未検証の対象があれば対応済みと書かない。実装・公開はこの計画作成とは別。 |

### 復帰の判断表

| 観測したこと | 先にすること | 利用者向け |
| --- | --- | --- |
| 復帰時点で操作できる | 何もしない | 前の画面をそのまま使える |
| WebViewとEndpointは健全、LiveViewだけ切断 | 同じWebViewのまま再join。試行上限と世代分離 | 短ければ表示を変えない。長引けば再接続中 |
| 描画プロセスが終了 | 該当OSの回復処理をし、安全なルートへ戻す | 長引けば復旧中。失敗後は再試行または戻る |
| Endpointが不応答 | 健全性と起動中かを確認し、待ち時間に上限。二重にVMを起動しない | 回復不能なら終了/再起動案内。無限スピナーにしない |
| アプリ本体が終了 | 次回起動時に再開情報・確定済みデータを読み直す | 通常起動に近い形で戻る。失われた操作を成功扱いしない |

### 計測・検証の入口

- 生成器は `mix deps.get`、`mix format --check-formatted`、`mix test`。生成アプリは `mix mobile.setup.ios`／`mix mobile.setup.android`、必要なprofileで `mix mobile.runtime.stage`／`mix mobile.runtime.preflight`。実行オプションは対象版の `mix help` とREADMEで固定する。iOSはXcodeのRelease build＋XCTest/実端末、AndroidはGradleのRelease assemble/bundle＋計装テスト/実端末。CIに端末がない場合は代替実行を実機PASSにしない。
- 起動は初回展開／展開済み／更新直後を分け、最初の表示と最初の操作成功を別計測。復帰時間は前景化または描画終了通知から最初の操作成功まで。候補ゲート：正常復帰・LiveView切断・描画終了を各OSで各20回、後二者も意図した復帰経路で20/20成功、重複書き込み・復帰ループ・健全時再読み込み0。実機Releaseでの目安は再join p95 ≤2秒、描画復帰 p95 ≤5秒。合意前は暫定値であり、都合のよい除外や基準の引き下げで合格扱いしない。
- メモリはアイドル、10分操作、20回背景・復帰後の安定値とピークを記録。iOSはInstruments等、Androidは `adb shell dumpsys meminfo` 等で、アプリと描画側を取得可能な範囲で分ける。見えない値は未計測。候補ゲート：同じ端末・操作で最終安定値が初回安定比＋10%以内、右肩上がりなし。主要変更の前後比較はウォームアップと順序を揃え、時間は中央値/p95、メモリはピークと安定値を記録。
- 容量はiOS Releaseの端末向け成果物とAndroid Releaseの対象端末splitを条件固定で比較。暫定ゲートは既定profileでサイズ・ピークメモリ・起動時間の無説明な悪化を認めないこと。絶対MB・削減目標・許容ノイズはMS-00/MS-21で実測して確定し、未確定のまま「軽量化完了」としない。
- 正常と故障を対にする。テスト用に切断・古いコールバック・描画終了・Endpoint停止・保存応答消失・不整合artifactを再現し、壊した箇所に対応するassertionが失敗することを確認。故障注入はローカルのテストアプリ・隔離データに限定。証跡は操作前／期待／観測した値、OS/端末、source hash、build/profile/ABI、実行コマンド、結果・未検証条件を残す。保存データやログに個人情報・秘密を含めない。

### 画面設計とレビュー

- UIの成果物は「復旧中／再試行可能／安全に戻れる」の状態カードと代表画面のみで始める。Figma等で長い文言・狭幅・状態の区別、戻り先の分かりやすさを比較。SSR/Web UIは既存のStorybook相当があれば使い、Swift/Kotlinのネイティブ表示はPreviewやfixtureで再現する。本件のためだけにStorybookを新規導入しない。
- DDRは重要な判断だけ（例：正常時に再読込しない、書き込みを再送しない、NIFはビルド時選択）。各記録に理由・例外・見直し条件と、対応ケースIDを添える。「画面に出た」と「復旧して操作できた」を分ける。
- 開始時はMS-00。fixtureの契約ができたらMS-11とMS-31に分岐。実機が待ちなら生成器・境界テスト・サイズ分解を先行する。最後は既定の候補ゲートを実機の証拠で判定する。

## 参照

- [Apple：WebContentプロセス終了通知](https://developer.apple.com/documentation/webkit/wknavigationdelegate/webviewwebcontentprocessdidterminate%28_%3A%29)
- [Android：WebViewClient.onRenderProcessGone](https://developer.android.com/reference/android/webkit/WebViewClient#onRenderProcessGone(android.webkit.WebView,%20android.webkit.RenderProcessGoneDetail))
- [Android：UI状態の保存](https://developer.android.com/topic/libraries/architecture/saving-states)
- [Erlang/OTP：NIFとdirty scheduler](https://www.erlang.org/doc/apps/erts/erl_nif.html)
