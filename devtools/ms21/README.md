# MS-21: Releaseサイズとメモリの基準台

[MS-00の測定手順](../../docs/ms00-release-measurement.md)を使う。以下の数値はDBなしとSQLiteのMS-00隔離基準台で採取。容量はバイト、–は未計測。以前のDebug APKと、内容が異なる新旧の差を削減効果として扱わない。

| 種類 | DBなし | SQLite |
| --- | ---: | ---: |
| Android Release AAB（配布元。端末へ直接入らない） | 56,303,059 | 59,136,964 |
| Android API 35 arm64端末向けの署名済みsplit APK 4件合計 | 31,331,451 | 34,166,140 |
| 上記splitのbundletool圧縮転送推定 | 30,491,563 | 33,324,896 |
| iOS arm64、署名なし・未thinningの実機向け.appをZIP化した値 | 13,233,160 | 14,523,790 |
| iOS iPhone 17 Pro向けにthinningした開発署名つきRelease IPA（実ファイル） | 13,027,640 | 14,292,022 |
| iOSのApp Thinning Size Report（圧縮 / 非圧縮、表示丸め値） | 13.0 MB / 18.1 MB | 14.3 MB / 19.9 MB |
| iOS実行ファイル（非圧縮、未署名・未thinningの実機arm64） | 9,194,792 | 10,243,160 |
| iOS実行ファイル（非圧縮、上記の署名済み端末別IPA内） | 8,157,920 | 9,115,472 |
| iOS署名済み端末別IPA内の `app.zip`（ZIP自体のファイル長） | 9,941,019 | 10,723,285 |
| Android対象split内の `app.zip`（ZIP自体のファイル長） | 9,941,289 | 10,723,560 |
| iOS実行ファイル内の `liberlang_core.a` 由来の名前付き生存シンボル | 7,518,461 | 7,518,982 |
| iOS実行ファイル内の `libexqlite.a` 由来の名前付き生存シンボル | 0 | 926,688 |
| Android arm64 ABI splitのみ（同一バイト数） | 5,141,167 | 5,141,167 |

Android splitはAPI 35、160 dpi、en-US、arm64のみの隔離AVDのspecを使用。基準台のビルドはXcode 27.3、Gradle 9.1.0、Phoenix 1.8.19、Elixir 1.19.5 ランタイム。iOSは実機向けSDKでビルドし、計測用の開発署名で端末別IPAをローカルに出力。App Storeの実ダウンロードサイズではなく、公開・実機へのインストール・実機上の採取はいずれも行っていない。

arm64端末向けの `base-master.apk` に、対象外のarmeabi-v7a・x86_64ランタイムZIPが**両構成で計9,488,555圧縮バイト**残った。SQLiteではさらに対象外の同2ABIのExqlite ZIPが計1,385,096圧縮バイト残る。ネイティブの `lib/<ABI>` はsplitで分かれるが、共有assetsのZIPは分かれない。削減作業や削減後の起動確認は本計測の対象外。

## 測定の来歴

- 雛形・検証手順の基準はMobileSetup [MS-00のコミット `755df7d`](https://github.com/thehaigo/mobile_setup/commit/755df7d75de9a3adc2ed21e6fa6f761e62a1783c)。この測定用の作業コピーのHEADはMobileSetup `158587ca9a900c93ff4081d21478dc73e07bac00`。隔離済みの基準台から再ビルドしたもので、測定開始時にHEADから全OSの雛形を生成し直したわけではない。
- 参照したMobileNewチェックアウトは `d417faf53e069e8b34307f61ef9a249809f5e991`。保存されている初回生成ログには既存アーカイブの再定義警告もあるため、既存の基準台を生成した全モジュールがこのコミットだけに由来するとは断定しない。基準台の実際の依存とランタイムを [入力のSHA-256](evidence/inputs.tsv) で区別する。
- [成果物のサイズとSHA-256](evidence/artifacts.tsv) と [Android split選択条件の抜粋](evidence/android-device-spec.json) を保管。分解した数値は [DBなし](evidence/none-archive-breakdown.tsv)／[SQLite](evidence/sqlite-archive-breakdown.tsv)、iOSリンクマップの集計は [DBなし](evidence/none-ios-live-symbols.tsv)／[SQLite](evidence/sqlite-ios-live-symbols.tsv)。署名プロファイル、IPA・APKの実体やローカルのログは格納しない。

## 再現する

- Android: `./gradlew :app:bundleRelease` → [公式bundletool](https://developer.android.com/tools/bundletool)で `get-device-spec`、`build-apks --device-spec=...`、`extract-apks --device-spec=...`。端末に入るsplitファイルだけを合計し、圧縮転送推定の `get-size total` と別にする。この比較ではbundletool 1.18.3をSHA-256照合後に使用。
- iOS: `xcodebuild -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' ARCHS=arm64 CODE_SIGNING_ALLOWED=NO LD_GENERATE_MAP_FILE=YES`。この方式で得られるのは未署名の実行ファイルと比較用アーカイブまで。配布サイズは開発署名したReleaseをローカルにエクスポートし、[端末別のApp Thinning Size Report](https://developer.apple.com/documentation/xcode/reducing-your-app-s-size)で確認。今回のエクスポート条件は `method=debugging`、`signingStyle=automatic`、`thinning=iPhone18,1`（iPhone 17 Pro）。プロファイルの取得・更新は明示承認を得たうえで測定専用に限った。
- アーカイブの各階層: `elixir devtools/ms21/archive_breakdown.exs <profile>.ipa <profile>.aab <profile split.apk> ...`。外側の圧縮バイトと `inside-app.zip` を足してはいけない。リンクマップは `elixir devtools/ms21/ios_link_map.exs <App-LinkMap-normal-arm64.txt>`。名前付き生存シンボルの合計であり、paddingやメタデータを含むMach-O全体やリンク前の.a全体と同じではない。
- 展開後データとメモリは、空の隔離試験アプリに対して個別に採る。AndroidのAPKファイル合計はOSのアプリデータ・キャッシュを含まない。Android PSSとiOS RSS/physical footprintは異なる指標なのでOSをまたいで合算・直接比較しない。

## 初回展開と30秒アイドルの観測例

iOS 26.1のiPhone 17 Pro Simulatorと、Android API 35 arm64の隔離エミュレータ。起動・描画後の単回観測で、ピークや物理端末での値ではない。

| 項目 | DBなし | SQLite |
| --- | ---: | ---: |
| iOS Simulatorアプリバンドルの割当量（KiB） | 17,908 | 19,684 |
| iOS Simulatorデータの割当量: インストール直後 → 初回起動約30秒後（KiB） | 4 → 27,376 | 4 → 29,420 |
| iOS Simulatorアプリ RSS（KiB） | 269,328 | 280,144 |
| iOS Simulator WebContent RSS（KiB） | 148,480 | 148,864 |
| Androidアプリ PSS（KiB） | 140,875 | 154,441 |
| Android WebViewレンダラー PSS（KiB） | 49,232 | 49,347 |
| Android診断版のOSアプリ占有（appBytes、バイト） | 44,019,712 | 46,854,144 |
| Android診断版の初回展開後データ（dataBytes、キャッシュ込み、バイト） | 54,005,760 | 58,417,152 |
| 上のデータのうちキャッシュ（バイト） | 462,848 | 438,272 |
| Android診断版の展開releaseの論理ファイル長合計（バイト） | 35,834,539 | 38,655,048 |

- iOS Simulatorの再現: `MS_IOS_SIMULATOR=... MS_IOS_APP=... MS_EVIDENCE_DIR=... bash devtools/ms21/simulator_rss.sh`。WebContentは対象のSimulator・アプリ固有のWebKitファイルで帰属を確認できたPIDだけを測定。physical footprintは採れていないため、RSSとして記録。
- AndroidのPSSは診断を足していないRelease splitで `adb shell dumpsys meminfo PID` を採取。アプリ起動前後の専用AVDでWebViewのPIDを特定。占有量は別途 `android-storage-fixture.sh <隔離ms_baseline>` を適用した診断版のRelease splitで、自アプリだけの [StorageStatsManager](https://developer.android.com/reference/android/app/usage/StorageStatsManager.html) を採取。Androidの [dataBytes](https://developer.android.com/reference/android/app/usage/StorageStats#getDataBytes()) にはcacheBytesが既に含まれる。診断版のappBytesを製品の配布サイズに読み替えない。

### 今回の署名済みIPAのSHA-256

- DBなし: `b695d281fec1278b420470780cc910e3d1ee4ef589e9b0a18c99778b75f7f9a7`
- SQLite: `cd940151c4588d7e5b18ba4ff78306e9324616477337e4ce32e304ed344ec8b9`

両方ともZIPの整合性と開発署名を検証済み。成果物本体や署名プロファイルはリポジトリに含めない。
