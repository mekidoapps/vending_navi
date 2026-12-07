# OSM差分1,473文書の事前確認・適用・復元

対象は12月の固定計画に含まれる地点957文書と集計セル516文書。正式な9月の投入契約を変更前の基準とし、審査済みのstageから変更後のデータを構成する。SHA-256は **7ea83c62655f2ef0ce6001d4c7974a5e0390d1e6cbc5ac36f3ec1ec3e8b9f877**。旧エミュレーター試験の部分投影を本番書込に使うことはできない。9月の全件投入・パイロット用の実行IDやrollbackも今回の差分に使わない。

**本番データ変更には別途承認が必要。** この手順の新規書込・復元試験には隔離Firestoreエミュレーターを使用した。対象はFirestoreのOSM地点・集計に限定される。利用者データ、アプリ、公開スナップショット、Hostingには書き込まない。バックアップと実行記録にはプロジェクト内の非公開管理領域を使う。

## 1. 認証不要の計画確認

Node.js 22以降を使用し、リポジトリのルートから実行する。入力ディレクトリには審査済みの osm-candidates.ndjson、stage-points.ndjson.gz と stage-aggregates/ が必要。元の地点・セル、審査入力、集計のハッシュを検査する。出力する計画のbefore/afterは契約上の標準フィールドを表す。実際の全フィールドを取得するのはprepareの段階になる。

~~~sh
node tool/osm_seed/delta_import.mjs plan --inputs /path/to/data-plan/inputs
~~~

全対象の正規パス、変更前後、更新対象フィールドをローカルファイルへ出力する場合は、planに --emit-plan /path/to/new-plan.json を加える。既存ファイルは上書きできない。

## 2. 同一時点の読み取り

preflightは対象1件からFirestoreのreadTimeを取得し、同じreadTimeを指定して全1,473件を照合する。最大1,474個の対象文書の読取を要求し、件数・競合パス・readTimeを出力する。既存の正規データが欠落している、同一IDが異なる内容で占有されている、補完先で独立した異なる値が入っている等は競合とする。競合があれば終了コード2、接続失敗・権限不足・計画不一致は1。常に書込0件。

本人の既存権限で本番の読取を承認した場合だけ、次のコマンドを使用する。本番の接続先は vendingnavi のデフォルトDBに固定されている。ログイン、IAM変更、資格情報の配布はこのCLIでは行わない。既存Functions依存の google-auth-library が本人環境のADCと設定済みのquota projectを使う。

~~~sh
node tool/osm_seed/delta_import.mjs preflight --project vendingnavi --inputs /path/to/data-plan/inputs
~~~

差分とは別に、投稿機との重複候補、同値IDの出典、公開スナップショット・帰属の用意、実際の利用料金・権限を確認する。Firestoreに書けることだけではこれらの確認は完了しない。

## 3. prepare・apply・status・rollback

以下は**既に起動済みの隔離エミュレーター**の例。executeはprepareでも必要で、prepareは公開OSM文書を変更せず管理領域に書き込む。運用者が新しいrun IDを一つ選び、同じ計画・同じrun IDを各段階で使う。中断後に新しいrun IDへ付け替えると、元runの所有記録を引き継げない。

~~~bash
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
plan_dir=/path/to/data-plan/inputs
plan_sha=7ea83c62655f2ef0ce6001d4c7974a5e0390d1e6cbc5ac36f3ec1ec3e8b9f877
run_args=(--inputs "$plan_dir" --emulator --project demo-vending-delta --run-id osm-delta-review-01)
write_args=(--execute --approved-plan-sha "$plan_sha")
node tool/osm_seed/delta_import.mjs prepare "${run_args[@]}" "${write_args[@]}"
node tool/osm_seed/delta_import.mjs status "${run_args[@]}"
node tool/osm_seed/delta_import.mjs apply "${run_args[@]}" "${write_args[@]}"
node tool/osm_seed/delta_import.mjs status "${run_args[@]}"
# 同じdemoで復元を検証するとき
node tool/osm_seed/delta_import.mjs rollback "${run_args[@]}" "${write_args[@]}"
~~~

本番のprepare・apply・rollbackは対象、実行ID、計画SHA、取得バックアップ、費用と復元条件を承認してから実施する。エミュレーター用環境変数をすべて外し、正規の --project vendingnavi と --confirm-project vendingnavi、正確な --approved-plan-sha と --execute が必要。フェイク障害を入れる --interrupt-before-receipt と、試験用の未処理件数上限 --limit は隔離demo専用。

| 処理 | 公開OSM文書 | 管理領域に残す情報 |
| --- | --- | --- |
| prepare | 読取のみ。既存の全フィールドに加え作成・更新時刻、不在なら不在の事実を取得 | osm_import_runs/{runId}/entries/{6桁番号} にパス、計画SHA、分類、書込対象マスク、元の時刻と全値のハッシュを保存。存在した文書は同じ番号の backups に全フィールドをFirestoreの型付きのままコピーする。 |
| apply | 全1,473件のprepare完了後のみ開始。新規は不在を条件にcreate、補完は準備時のupdateTimeを条件にfield maskで変更する。同値はスキップ | 対象への書込・所有マーカー・runの状態を同一commitで記録。両方に返った厳密なupdateTimeが一致することを確認し、別commitで適用後の時刻を確定する。既に同じ値で存在したものは所有しない。 |
| status | 読まない | runの管理文書1件から状態を返す。prepared／applied／rolledBackは確認した計画行数で、同値スキップも含む。各行のdispositionで実際の作成・更新を区別する。 |
| rollback | 適用済みの先頭範囲のみ復元する。作成した文書を削除し、更新したフィールドを型を保って復元する。スキップしたIDは現在値にかかわらず読み書きしない | 保存した適用後updateTimeを条件として使用し、復元時にもその証跡は残す。全体完了後は同runの再applyを拒否し、rollbackの再実行は無操作。 |

## 4. 中断・競合時

- 1回の公開変更は最大40計画行。全1,473件が単一のトランザクションになるわけではない。プロセスや通信が中断したら、同じrun IDのstatusから継続する。prepareの途中でapplyはできない。
- pendingEndが0以外のとき、対象と所有マーカーのcommitは済んでいる。応答喪失後は、元のcommitに含まれるマーカー文書のFirestore updateTimeと対象の現在のupdateTimeが厳密に一致する行だけ受領時刻を確定する。サーバーのミリ秒時刻を文書の版とみなさない。保留中に別の書込が入った場合は停止する。
- 同一runに並行操作があれば、管理文書の版が古いcommitは全体が失敗する。rollbackはまずrunを復元段階に固定する。別runで同じ対象を同時に準備した場合も、変更前の版が変わった既存文書の上書きや、他runの新規ID占有を許可しない。
- 既存文書の未知フィールドは保持する。地図座標などのmapは変更対象の末端キーだけを書き込む。バックアップ対象はbytes、参照、タイムスタンプ、GeoPoint、整数、double、任意のネストを含めFirestoreの生の型付きfields。ユーザーコレクションを検索・複製する処理はない。
- 同じ値に戻す独立した編集や、削除後の同値再作成も版が異なれば拒否する。競合時は現在の内容・版、保存したbefore/after、対象の所有記録を確認し、復元可能性を個別に判断する。記録の時刻を書き換えたり、別runで自動上書きして通過させたりしない。バックアップがなくなった、内容の指紋が異なる、サーバー受領時刻を証明できない場合も停止する。

### 読取・書込規模

対象行数N=1,473、prepare時に存在する件数E、実際に作成・更新する件数Wとする。prepareは対象N件を読み、管理領域へ行N件と全文書E件、進捗を書き込む。applyは各行について対象・行・バックアップを照合し、受領確定でさらに対象・行を読み、公開文書W件と行の状態を更新する。rollbackは行N件と所有した対象・バックアップを照合し、公開文書W件と行の状態を更新する。各段階にrunの状態読取・進捗更新が加わる。これは正常時の論理的な操作数で、再開、競合、管理ログの保存、インデックス、料金体系により実際の使用量は変わる。費用の承認や本番の権限確認は別途必要。
