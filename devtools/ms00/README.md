# MS-00: 検証用Phoenixサンプル

本番アプリには適用しない。SQLiteへの故障注入入口と権限不要の native probe を、隔離した生成アプリにだけ追加する。

## 生成・ビルド

1. MobileNew を `d417faf53e069e8b34307f61ef9a249809f5e991`、MobileSetup の比較元を `d6da16f651fbbc6d009f4e95e8945512d1782854` に固定する。fixture追加後の版で再実行したときはその参照も記録する。
2. 空の作業フォルダを2つ使い、それぞれ `mix mobile.new <dir>/ms_baseline --os both --database none|sqlite --mobile-setup-path <checkout> --no-setup`。オプションの `none|sqlite` はどちらか一方。SDKを揃えた上で生成先から `mix deps.get`、`mix mobile.setup.ios`、`mix mobile.setup.android`。テスト版に対応する runtime の digest を記録する。
3. 両方にここの `use-npm-tailwind.sh <app>` を実行。SQLiteだけ `apply-fixture.sh <app>` を実行する。既存ソースやnpm設定のあるアプリを上書きしない。ホストの `mix test` と `MIX_ENV=prod mix compile`、`MIX_ENV=prod mix assets.setup`、`MIX_ENV=prod mix assets.deploy` を確認する。
4. iOS Simulator: `xcodebuild -project native/ios/MsBaseline.xcodeproj -scheme MsBaseline -configuration Release -sdk iphonesimulator -derivedDataPath <dir> ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO`。Android: `native/android` から `ANDROID_HOME=<SDK> ./gradlew :app:clean :app:assembleRelease`。エミュレータ用APKは検証専用鍵で別名ファイルに署名する。実機の採取は[計測手順](../../docs/ms00-release-measurement.md)を参照。

## スモークの判定

- 4構成でPhoenixの初期画面がスタイル適用済みで表示される。
- SQLite版のアプリ内Phoenixで `GET /baseline` → セッションとCSRFトークン付きで `POST /baseline` → 一覧で一意の件名を確認。アプリ終了・再起動後に同じ値が存在する。実アプリ内のサーバーを確認すること。Mac上の別Phoenixは代用しない。
- `GET /baseline/native-probe?nonce=<一意の値>` の JSON で `platform` と `nonce` が一致する。これはネイティブプラグインの往復確認で、OSのカメラやファイル選択UIの検証ではない。
- 書き込み中断: `POST /baseline` へ `mode=interrupt` と `interrupted-` で始まる一意の件名を送る。`GET /baseline/interrupt-status` で件名を読めたら、30秒の自動ロールバックを待たずにアプリを強制終了する。別PIDの再起動で先の保存済みの値が残り、未コミット行はないことを確認する。
- 更新中断は書き込み中断と別。V2の画面印を変えた更新用と停止点を入れた専用ビルドで、旧展開削除後・新展開前を観測して強制終了する。再起動では旧版の保存済み値とV2画面の両方を確認する。標準ビルドに停止点を入れない。

### 更新中断の停止点

1. 停止点なしの V1 を隔離端末にインストールし、正常起動とSQLiteに残した一意の値を確認する。V2では `baseline_html/index.html.heex` の見出しを変更して、新旧を画面から区別できるようにする。
2. V2 の隔離した生成先だけで、対象OSの `ios-upgrade-fault.patch` または `android-upgrade-fault.patch` を `git apply --check` してから適用し、同じアプリID・試験署名で更新する。OSにインストールされた段階ではまだ合格としない。
3. iOS Simulatorではアプリを止めてから `SIMCTL_CHILD_MS_BASELINE_PAUSE_EXTRACT=1 xcrun simctl launch <device> <app-id>`。更新後に取り直したデータコンテナの `Library/<app-id>/baseline-extract-paused` が `upgrade` で、同じ領域の `app/releases/start_erl.data` がないことを確認する。観測できたら45秒の待機中に検証プロセスを強制終了し、環境変数なしで再起動する。
4. Androidでは `adb -s <serial> install -r <V2.apk>` 後の初回起動で対象PIDの logcat に `MS_BASELINE_AFTER_OLD_RELEASE_REMOVED` が出たことを確認。45秒の待機中に `adb -s <serial> shell am force-stop <package>` 後、再起動する。
5. 別PIDでV2が起動し、V1に保存した同一の値が一覧に残ることを確認する。停止点に到達しなければこの試行は失敗または未実施とする。これはランタイム展開の中断で、OS側のアプリインストールを中断する試験ではない。物理端末で計測するときはこれらのパッチを除いたビルドを使う。

## 基準runのruntime SHA-256

| profile | iOS runtime manifest | Android arm64-v8a runtime ZIP |
| --- | --- | --- |
| none | `ebcf1419df3d4f94d673675496d88276306fac4fd0650e9611e9b40fe8d7b53a` | `4e955b2952039011d17bbbbcabe4230395cd97ddfcee875107a7b6c9550ae7a7` |
| sqlite | `fd4f1932c5fa1f5304871280270202a057d7906bcf5480e59f14ba517212e06e` | `4e955b2952039011d17bbbbcabe4230395cd97ddfcee875107a7b6c9550ae7a7` |

基準環境: OTP 28.5.0.9、Elixir 1.19.5 runtime、Phoenix 1.8.19、iOS arm64 Simulator、Android arm64 API 35 emulator。実機結果は未実施。

### 自動スモーク

生成直後に対象の `none.mix.lock` または `sqlite.mix.lock` を生成先の `mix.lock` にコピーしてから依存を取得する。基準台のシミュレータは iPhone 17 Pro / iOS 26.1、XcodeのSDKは iPhoneSimulator 27.3、Android emulator は API 35 arm64 / Gradle 9.1.0。ホストMixは1.20.4。再実行では `xcodebuild -version` と `./gradlew --version` の出力も残す。

検証専用かつ起動済みのSimulator／emulatorを使用し、既存の利用者データを使わない。シェル変数は事前にエクスポートする。 `MS_EVIDENCE_DIR` は既存のログ出力用ディレクトリ。iOSは `MS_IOS_SIMULATOR` と `MS_IOS_APP`、Androidは `MS_ANDROID_SERIAL`（エミュレータのみ）、`MS_ANDROID_AVD`、`MS_ANDROID_APK`（検証鍵で署名済み）を指定する。 `bash verify-native-probe.sh ios`／`android`、`bash verify-interrupt.sh ios`／`android` で検証する。共有端末に対して実行しない。ネイティブprobeと書き込み中断はSQLiteサンプルのみ。署名鍵・実アプリの成果物はコミットしない。

4構成の表示確認は Simulator の `xcrun simctl io <UUID> screenshot <OUTPUT.png>` と emulator の `adb -s <SERIAL> exec-out screencap -p > <OUTPUT.png>` で撮る。Phoenixの色付きロゴとCSSが適用された初期画面が表示され、スプラッシュだけで止まらないことを目視確認する。HTTP応答だけを画面表示の証拠にしない。
