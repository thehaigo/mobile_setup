# MS-00: Release 実機計測手順

この手順は測定方法を固定するためのもの。Simulator／emulator の通過を実機の通過として扱わない。実機の値は採取するまでは「未実施」。

## セットアップ

1. 同じ MobileNew・MobileSetup コミットから、同じ画面を持つ DBなし／SQLite サンプルを生成する。両 OS で Release を使い、OTP・Elixir・Phoenix、runtime SHA-256、使用した asset lockfile、Xcode・iOS、Gradle・SDK・Android、端末型番・ABI を記録する。
2. iOS は Xcode の実機 destination で Release を署名し、端末向けにインストールする。Android は署名済み Release を使用し、複数 ABI の一括 APK と端末向け split のサイズを別列にする。テスト端末・検証用ID・合成データのみ使用する。
3. 正常ベースラインの計測は停止点・故障注入を無効にしたビルドで行う。故障ケースは別ビルドまたは明示的なテスト起動のみ。電源、温度、OS の省電力設定、バックグラウンド状態、空き容量を揃える。

## 採取

| 項目 | iOS | Android | 比較条件 |
| --- | --- | --- | --- |
| 启動・最初の操作 | Instruments の App Launch と起動マーカー | `adb -s SERIAL shell am start -W -n PACKAGE/ACTIVITY` と起動マーカー | OS の Activity 表示時間だけを画面操作可とみなさない。画面の初回表示と操作成功の時間を別々に記録 |
| メモリ | Instruments、可能ならアプリの physical footprint と WebContent を別採取 | `adb -s SERIAL shell dumpsys meminfo PACKAGE`、識別可能なら WebView レンダラーを PID で別採取 | アイドル安定時、10分操作、背景復帰20回後、観測上のピーク。内訳を採れなければ未計測 |
| 出荷・導入容量 | 配布用 IPA または Xcode の端末別レポート、必要に応じてコンテナ | 端末向け split 合計、OS 設定のアプリ・データ・キャッシュ表示 | 配布バイト数と展開後バイト数は別。更新中の一時ピークは更新前・停止点・復帰後で別記録。測れない場合は推定で埋めない |

- 初回展開、展開済みのコールド起動、更新直後を分ける。クリーン導入はテスト専用アプリだけを初期化し、更新時はアンインストールしない。
- 更新前に一意の SQLite テスト値を保存して読み直す。新版の画面に変わったことと、旧版で保存した同じ値が残ることをそれぞれ確認する。
- 起動と復帰は個々の試行時間を残し、中央値／p95 と件数を報告する。観測した異常例も結果に含める。集計には計測方法を添える。
- 証跡は `platform, device, os, profile, build_commit, artifact_sha256, scenario, trial, first_screen_ms, first_action_ms, memory_app_mib, memory_renderer_mib, install_bytes, peak_update_bytes, outcome` を最低限記録する。確認していない項目は空欄にせず「未実施」または「未計測」とする。

### Release 計測の具体的な操作

Release では Debug 専用の iOS 起動マーカーが出ない。外部撮影またはOSの画面収録を60 fpsで行い、ホームのアプリアイコンに触れたフレームを開始、CSS適用済みのPhoenix画面が見えた最初のフレームを初回表示とする。最初の操作は表示直後に初期状態と異なるテーマを1回タップし、背景色が切り替わった最初のフレームまでを起動から測る。タップから切替までの値も別記する。録画でタップ点が取れない場合は外部撮影を使う。OSの起動指標は参考値として別列にする。

各構成のコールド起動は1回ウォームアップ後10回。初回展開と更新直後は別の集計にする。メモリは起動30秒後のアイドル値、同じテーマ切替を30秒間隔で10分行った最後10秒の観測値の中央値、20回の前景復帰後30秒待った値を採取する。iOSはInstrumentsで収録、Androidは可能なら5秒間隔でPSSを記録する。Androidのピークは観測上の最大値で、5秒より短いピークを捕捉したとはみなさない。
