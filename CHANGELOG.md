# Changelog

このパッケージへの主要な変更点を記録します。

## [1.3.0] - 2026-11-30

### 挙動の変更（対応が必要な場合があります）

★ はアプリ側のコードや運用に影響する可能性がある変更です。

- 端末に同じユーザーの認証情報が残っている状態で、別の端末から引き継いだリフレッシュトークンを `SetRefreshToken` で設定すると、同じころに動いたトークンの更新が古いリフレッシュトークンで上書きし、引き継いだトークンが失われることがありました。確かめが終わるまでは古い認証情報で認証済みにせず、同じユーザーの `Authenticate` は処理中の設定に合流して結果を待つようにしました。トークンの更新も、新しいリフレッシュトークンを古いもので上書きしないようにしました。
- ★ SDK の初期化・認証・トークンの更新・WebPortal の表示・ミッション進捗の送信・報酬の受取確認・端末への保存が失敗したときに、エラー情報（エラーコード・OS のバージョン・直前の SDK の動作の記録など。エラーメッセージや `appUserId` は含みません）を、PoiLink が利用するエラー監視サービス（Sentry）に送信するようにしました。アプリに組み込んでいる Sentry などのエラー監視の SDK には影響しません。通信先を制限している場合は `*.sentry.io` を許可してください。アプリのプライバシーの申告に追加する項目は、ドキュメントの「プライバシー」を参照してください。
- 通信できない状態で WebPortal を開いたとき、`onError` が返らないことがありました（Android では読み込みの再試行が終わらず、iOS / Android とも再試行の途中で表示済みになり、そのあとの失敗が無視されていました）。再試行を使い切ったら `onError`（1004）を返すようにしました。
- iOS: WebPortal のページが HTTP のエラー（400 以上）を返したとき、Android と同じく読み込みの失敗として `onError`（1004）を返すようにしました。これまで iOS ではエラーのページをそのまま表示していました。
- ★ 新しいトークンの発行を、`client_secret` ではなく端末証明（iOS は App Attest、Android は Key Attestation）で行うようにしました。`client_secret` の設定は、SDK の設定の取得などに使うため、これまでどおり必要です。公開の前に、アプリの設定を PoiLink に登録してください。登録がないとログインはエラーコード 1003 (AuthenticationFailed) で失敗します。
  - iOS: アプリの Team ID を登録してください。本番の接続先は開発用に署名したビルド（Xcode から直接インストールしたビルドなど）を受け付けないため、本番での確認は TestFlight のビルドで行ってください。
  - Android: アプリのパッケージ名と署名証明書の SHA-256 を登録してください（Google Play のアプリ署名を使っている場合は、Play Console の「アプリの署名鍵の証明書」の SHA-256 です）。エミュレータやブートローダーのロックを外した端末など、端末証明を作れない端末は、本番の接続先ではログインできません（1015 または 1003）。
- ★ 端末証明の発行が再試行の上限（一時的な失敗は 3 回まで。オフラインも含みます）に達したときは、裏で繰り返さずに `authenticate` の `onError` へ返すようにしました。エラーを受けたら、画面の操作やアプリの復帰（`AppLifecycleState.resumed` など）を契機に `authenticate` を呼び直してください。
- ★ `authenticate` / `setRefreshToken` の `appUserId` に 255 文字を超える値を渡したときは、エラーコード 1011 (ValidationError) を返すようにしました。
- ★ 保存した認証情報を読めないとき（iOS の Keychain の障害、Android の暗号化の鍵の一時的な障害など）は、新しい発行をせずにエラーコード 1006 (StorageError) を返すようにしました。iOS で、再起動の直後で端末のロックがまだ一度も解除されていないときは、解除後に SDK が自動で再試行します。
- ★ `initialize` / `authenticate` / `getRefreshToken` / `setRefreshToken` / `progressMissionImmediate` で、`onSuccess` の中で投げた例外を `onError(0, ...)` として通知しないようにしました。例外はそのまま Dart のゾーン（未処理エラー）に伝わります。これまでは処理が成功していても `onError` が呼ばれていました。
- ★ Android: Activity を取得できない状態で `initialize` を呼んだときのエラーコードを 1002 (ConfigurationError) から 1001 (NotInitialized)、message を `Activity is null` に変えました（ネイティブの `initialize` に null の Activity を渡したときと同じ）。
- ★ `authenticate` / `setRefreshToken` に NUL 文字を含む `appUserId` / `refreshToken` を渡したとき、エラーコード 1011 (ValidationError) を返すようにしました（`progressMission` の `missionCode` などと同じ扱い）。これまでは検査されずに受け付けていました。
- ミッション進捗を送信待ちに保存できなかったとき（ストレージの空き不足など）は、その進捗を受け付けずにエラーコード 1006 (StorageError) を返すようにしました。これまで iOS ではエラーを返したのにその進捗が送られることがあり、Android では保存できていなくても成功として扱っていました。
- アクセストークンの有効期限を、端末の時計ではなくサーバーの時刻で判定するようにしました。端末の時計が大きく進んでいると、API を呼ぶたびにトークンを更新していました。WebPortal の認証 Cookie を更新するタイミングもサーバーの時刻で決めます。
- Android: `syncItemGrants` の `onGrants` の完了を待つ間、ほかの SDK の処理が止まらないようにしました。
- ★ 認証済みのまま別の `appUserId` で `authenticate` を呼んだとき、エラーコード 1013 (AlreadyAuthenticated) を返すようにしました。これまではエラーにならず、別のユーザーに切り替わっていました（ドキュメントに記載の動作に合わせました）。ユーザーを切り替えるときは、先に `unauthenticate` を呼んでください。
- 事業者の管理画面で復旧を許可したユーザーについて、SDK がトークンを再発行したあとにサーバーへ確認を送るようにしました。確認の送信に失敗したときは再発行したトークンを保存せず、次のトークン更新で再発行と確認をやり直します。
- ★ WebPortal の報酬の受取通知で、`onRewardReceive` のハンドラが終わってから受取確認を送るようにしました。ハンドラが `Future` を返す場合は、その完了を待ちます。ハンドラが例外を投げた場合は受取確認を送らず、同じ報酬が次回の `syncItemGrants` で届きます。`onRewardReceive` を設定していない場合も受取確認を送らず、報酬は `syncItemGrants` で届きます。これまではハンドラが Dart に届く前に受取確認を送っていたため、ハンドラの処理中にアプリが終了したときや、`onRewardReceive` を設定していないときに、報酬を受け取れないことがありました。同じ報酬が複数回届く場合があるため、`grantId` での二重付与の防止を必ず実装してください。
- ★ iOS: WebPortal 内に埋め込まれた第三者のフレーム（広告などの iframe）や WebPortal 以外のページからの SDK の呼び出しを無視するようにしました。報酬の受取通知・認証 Cookie の更新要求・表示完了の通知・画面を閉じる操作・ミッション画面への遷移通知は、WebPortal 本体のページからの呼び出しだけを処理します。
- ★ Android: WebPortal 内に埋め込まれた第三者のフレーム（広告などの iframe）や WebPortal 以外のページからの SDK の呼び出しを無視するようにしました。報酬の受取通知・認証 Cookie の更新要求・表示完了の通知・画面を閉じる操作・ミッション画面への遷移通知は、WebPortal 本体のページからの呼び出しだけを処理します。この判定には `androidx.webkit` を使います（現在のほぼすべての端末の WebView が対応しています）。対応していない古い WebView では、報酬の受取通知と認証 Cookie の更新要求だけを WebPortal 本体のページからの呼び出しに限り、表示完了の通知・画面を閉じる操作・ミッション画面への遷移通知は、WebPortal 以外のページを表示しているときの呼び出しだけを無視します。
- ★ SDK の通信でサーバーがリダイレクト（HTTP 3xx）を返したとき、リダイレクト先には接続せず、エラーコード 1009 (HttpServerError) を返すようにしました。この場合 SDK は再送せず、送信待ちのミッション進捗はキューから破棄されます。
- ★ `progressMission` / `progressMissionImmediate` で、`missionCode` が空文字・空白のみのとき、`missionCode` や `idempotencyKey` に NUL 文字を含むときは、エラーコード 1011 (ValidationError) を返すようにしました。これまで空の `missionCode` は送信待ちに積まれ、サーバーで拒否されて破棄されていました。
- ★ iOS: SDK の iOS バイナリからデバッグ用のシンボルを取り除き、dSYM を同梱しないようにしました。アプリのアーカイブや App Store Connect へのアップロードの際に、SDK の dSYM が見つからない旨の警告が表示されることがありますが、アプリの動作には影響しません。
- 破棄した後や作り直した後の、SDK が保持していない古い WebView から届く表示完了の通知・読み込み失敗・報酬の受取通知・画面を閉じる操作・ミッション画面への遷移通知を無視するようにしました。
- WebPortal から届いた報酬の受取通知のうち、`quantity` が負のものと、1 回の通知の中で `grantId` が重複したもの（2 件目以降）は、`onRewardReceive` に渡さずに無視するようにしました。
- 認証やトークン更新の処理中に `unauthenticate` やユーザーの切り替えが行われたとき、処理中だった `setRefreshToken` / `getMissionList` / `syncItemGrants` / `progressMissionImmediate` などは、エラーコード 1003 (AuthenticationFailed)、message `Session changed` のエラーを返すことがあります。
- iOS: WebPortal 内の埋め込みフレームからの効果音の再生要求を処理しないようにしました（Android と同じ）。WebPortal 本体の効果音は https で 5 MB 以下のものだけを読み込みます。
- 送信待ちのミッション進捗を保存したファイルが一時的に読めないとき（iOS では端末のロック中のデータ保護、Android では読み込みの失敗）、ファイルを上書きせずに保持し、`progressMission` はエラーコード 1006 (StorageError) を返すようにしました。次の `progressMission` / `authenticate` の呼び出し時（iOS では端末のロック解除時も）に、SDK が自動で読み込みを再試行します。これまでは iOS では空のキューとして扱われて未送信の進捗が上書きされることがあり、Android ではファイルを退避して空のキューで続行していました。`progressMissionImmediate` はファイルが読めなくても動作します。
- `unauthenticate` の直後に別のユーザーで `authenticate` を呼び、その認証が終わる前に `progressMission` を呼んだとき、前のユーザーではなく、認証中のユーザーの送信待ちに積むようにしました。これまでは前のユーザーの進捗として送信されることがありました。
- 送信待ちのミッション進捗の一部に不正な項目があっても、その項目だけを取り除き、残りは引き続き送信するようにしました。
- Android: 未受取アイテムの一覧で `quantity` が 32 ビット整数として不正な値のとき、そのページ全体をエラーコード 1010 (ParseError) とし、受取済みとして記録しないようにしました（iOS と同じ）。
- ミッション進捗の再送の打ち切り判定が、端末の時計の変更に影響されないようにしました。
- 端末の時計が進んでいると、WebPortal を表示している間に認証 Cookie の更新を間を空けずに繰り返すことがあったため、更新の間隔を 5 秒以上空けるようにしました。
- サーバーから配信される SDK の設定のうち、接続先 URL が https 以外または PoiLink のドメイン外のものは無視し、数値の設定は安全な範囲に丸めて使うようにしました。
- サーバー内部のエラー（HTTP 5xx など）のとき、`onError` の message をサーバーの詳細を含まない `HTTP <ステータス>: Server error` に固定しました。エラーコードは変わりません。
- API の応答が 16 MiB を超えるときはエラーコード 1010 (ParseError)、応答の受信が長時間終わらないときは 1007 (Timeout)、接続先 URL が不正なときは 1002 (ConfigurationError) を返すようにしました。送信待ちのミッション進捗の送信で 1002 / 1010 になった場合は再送しません。
- ミッション進捗の送信リクエストに、ユーザーを識別する値を含めないようにしました（サーバーは認証情報からユーザーを識別します）。アプリ側の対応は不要です。
- Android: 依存ライブラリに `androidx.webkit:webkit:1.7.0` を追加しました。プラグインの依存として自動で追加されるため、アプリ側の対応は不要です。
- ★ 処理中の `authenticate` を `unauthenticate` で打ち切ったとき、その `authenticate` のエラーのコールバックに、エラーコード 1003 (AuthenticationFailed)、message `Session changed` を 1 回だけ返すようにしました。`setRefreshToken` の処理中に打ち切った場合も 1 回だけ返します。これまでは `authenticate` の成功・失敗のどちらのコールバックも呼ばれず、`authenticateAsync` の Future も完了しませんでした。エラーのコールバックでエラーを表示している場合は、ログアウトの操作のときに表示しないようにしてください。
- ★ `syncItemGrants` の `onGrants` が例外を投げたとき、または Flutter エンジンの終了などで `onGrants` を最後まで処理できなかったときは、そのページの受取確認を送らず、`onError` をエラーコード 1006 (StorageError)、message `onGrants failed; the grants were not marked as consumed` で呼んで同期を止めるようにしました。受取確認していない grant は、次の `syncItemGrants` で同じ内容がもう一度届くため、`grantId` での二重付与の防止を入れてください。これまでは、処理できなかったページも受取済みとして扱われ、報酬を受け取れないことがありました。
- ★ `progressMission` / `progressMissionImmediate` の `amount` に 2147483647 を超える値を渡したときは、エラーコード 1011 (ValidationError)、message `amount must be less than or equal to 2147483647` を返すようにしました。負の大きな値は `amount must be greater than 0` になります。これまでは iOS ではアプリが異常終了し、Android では上位の桁を切り捨てた値を送っていました。`embeddedFrame` の値が同じ範囲を超えるときは、エラーコード 1011、message `EMBEDDED mode specified but embeddedFrame size is invalid` を返します。
- ★ iOS: `authenticate` の完了前に `preloadWebPortal` を呼んだときは、WebView を作らずに `onError` へエラーコード 1003 (AuthenticationFailed) を返すようにしました（Android と同じ）。これまでは認証情報のないまま読み込み、開き直しても直らないエラー画面が残りました。`initialize` の完了前に `showWebPortal` / `preloadWebPortal` を呼んだときは、エラーコード 1001 (NotInitialized) を返します（Android と同じ）。
- WebPortal の読み込み中にユーザーが WebPortal 内の操作で閉じたときは、`onClose` を 1 回だけ呼び、後から `onShown` を呼ばないようにしました。このとき WebView は破棄され、次の `showWebPortal` は読み込みからやり直します。これまでは iOS で `onClose` の後に `onShown` が呼ばれ、Android で次に表示したときに `onShown` が呼ばれないことがありました。
- `unauthenticate` の直後（同じフレーム）に呼んだ `showWebPortal` も通常どおり表示し、`onShown` / `onClose` などを呼ぶようにしました。これまでは Android で何も表示されずコールバックも呼ばれない、または閉じられない空の全画面が開くことがあり、iOS で表示されるものの `onShown` / `onClose` などが呼ばれませんでした。
- iOS: 端末証明の通信にも、ほかの通信と同じく、リダイレクトに従わない・応答のサイズ（16 MiB）と受信時間に上限を設ける扱いを適用しました。接続先 URL が不正なときも異常終了せず、一時的なエラーとして扱います。

### Added
- `PoilinkErrorCode.deviceAttestationUnsupported` (1015) と `PoilinkErrorCode.reissueNotPermitted` (1016) を追加しました。1015 は端末証明を使えない環境（iOS Simulator、Mac で動かす iPhone / iPad 用アプリ、鍵の証明に対応していない Android 端末など）、1016 は確認済みのユーザーで再発行の許可がないときに返ります。
- `WebPortalOptions.onPointReceive`（`PointReceiveCallback`）— WebPortal でポイ活ポイントのミッション報酬を受け取ったときに呼ばれるコールバックを追加しました。受け取った報酬 1 件ごとに、達成記録の ID（`achievementId`）・獲得ポイント（`points`）・ミッションの `code`（`missionCode`）が渡ります。一括受取では、受け取ったポイント報酬の件数だけ呼ばれます。ポイントは受け取った時点でポイリンクの残高に加算済みのため、アイテム報酬と違いアプリ側での付与や受取確認は不要です。通知が届かなかった分を後から受け取る仕組み（`syncItemGrants` に相当するもの）はないため、演出の表示や分析など、取りこぼしても問題にならない用途で使ってください。アイテム報酬の `onRewardReceive` の動作は変わりません。
- `PoilinkSDK.refreshWebPortal()` — 表示状態を変えずに WebPortal へ再取得を促す API を追加しました。表示中、または閉じた後も WebView を保持している間に呼ぶと、認証 Cookie を最新化したうえで WebPortal 側のユーザー状態 (ポイント残高・ミッション進捗など) を取り直します。未送信のミッション進捗を送り終えた直後など、ホストアプリ側で「今 WebPortal が最新状態を取り直すべき」と分かるタイミングで呼ぶ用途を想定しています。
- `PendingItemGrant.missionCode` — `syncItemGrants` で受け取る未受取アイテムに、付与元ミッションの `code` を追加しました。`onRewardReceive` の `missionCode` と同じ値で、取りこぼした報酬もアプリ側のミッションマスタから報酬量を取得できるようになります。`PendingItemGrant` のコンストラクタに必須引数 `missionCode` が増えています。

### Changed
- `RewardReceiveCallback` の戻り値を `FutureOr<void>` にしました。`async` のハンドラを渡すと、SDK はその完了を待ってから受取確認を送ります。これまでの `void` を返すハンドラはそのまま使えます。
- 埋め込み表示の再表示時に、WebView の貼り付けを認証トークンの確認より先に行うようにしました。トークンの更新に時間がかかる場合でも、その間 WebPortal が空白になりません。

### 修正
- `preloadWebPortal` と `showWebPortal` を同じ処理の中で続けて呼ぶと（iOS の埋め込み表示はどちらの順でも、それ以外は `showWebPortal` を先に呼んだとき）、WebPortal が表示されず、`onShown` / `onError` / `onClose` のどれも呼ばれない問題を修正しました。あわせて、`showWebPortal` の処理中に呼んだ `preloadWebPortal` が、`showWebPortal` に渡したコールバックを置き換えてしまう問題も修正しました。`showWebPortal` の処理中と WebPortal の表示中に呼んだ `preloadWebPortal` は、何もしません。
- `preloadWebPortal` が失敗したとき、その後に呼んだ `showWebPortal` の `onError` にエラーが届くことがある問題を修正しました。
- iOS: プリロード済みの WebPortal を表示するとき、表示先の画面を取得できないと `onShown` も `onError` も呼ばれない問題を修正しました。エラーコード 1001 (NotInitialized) を `onError` に返します。
- iOS: Flutter エンジンを作り直すたびに、プラグインが古いエンジン向けのオブジェクトを保持し続けていたのを修正しました。
- `progressMission` を呼ぶたびに、渡した `onError` が送信待ちへの登録が終わった後も保持され続けていたのを修正しました。
- ユーザーを切り替えた直後に、前のユーザーの送信待ちのミッション進捗が、新しいユーザーの認証情報で送られることがあったのを修正しました。前のユーザーの進捗は、そのユーザーが次に認証したときに送ります。
- 送信待ちのミッション進捗を送り終える瞬間に `progressMission` を呼ぶと、その進捗が次の呼び出しやアプリの再起動まで送られないことがあったのを修正しました。
- iOS: WebPortal で受け取った報酬の受取確認がサーバーに届く前に `syncItemGrants` が未受取の一覧を取ると、同じ報酬が `onGrants` にもう一度届くことがあったのを修正しました。受取確認と一覧の取得を順番に処理します。
- アプリの再起動後に `authenticate` で前回のセッションを復元すると、その後の `progressMission` がエラーコード 1003 (AuthenticationFailed) を返し、ミッション進捗が送られない問題を修正しました。
- iOS: Keychain への保存が失敗し続けるとき、`authenticate` が結果を返さずに再試行を続ける問題を修正しました。エラーコード 1006 (StorageError) を返します（`setRefreshToken` も同様で、これまでは 1003 を返していました）。端末の初回ロック解除前は、従来どおり解除後に自動で再試行します。
- iOS: SDK の内部状態のファイルが壊れていたり一時的に読めなかったりしたとき、保存してある認証情報を消してしまう問題を修正しました。認証情報を消すのは、アプリを入れ直した場合（ファイルがない場合）だけです。
- 認証の処理中にトークンの更新やユーザーの切り替えが重なったとき、別のユーザーの認証結果やトークンが使われることがある問題を修正しました。
- 認証中に別のユーザーで `authenticate` を呼んでエラーコード 1013 (AlreadyAuthenticated) になったとき、進行中の認証に影響しないよう修正しました。
- iOS: 全画面の WebPortal を閉じた後も WebView が解放されずに残ることがある問題を修正しました。
- iOS: 全画面の WebPortal の読み込みを再試行するとき、古い認証情報で Cookie を上書きすることがある問題を修正しました。
- iOS: 接続先 URL が不正なときにアプリが異常終了する問題を修正しました（エラーコード 1002 を返します）。
- Android: WebPortal から値が欠けた報酬の受取通知が届いたときに、アプリが異常終了することがある問題を修正しました（該当する要素は除外します）。
- Android: WebPortal から認証 Cookie の更新要求が続けて届いたときに、ミッション進捗の送信など SDK の他の処理が止まることがある問題を修正しました。
- Android: ミッション進捗の再送が長時間続いたときに、アプリが異常終了することがある問題を修正しました。
- Android: 深く入れ子になった JSON や本文が空のエラー応答を受け取ったときに、アプリが異常終了することがある問題を修正しました。
- WebPortal の `onRewardReceive` の中で `syncItemGrants` を呼ぶと、その報酬の受取確認より先に未受取の一覧を取り、同じ報酬が `onGrants` にもう一度届くことがあったのを修正しました。
- `syncItemGrants` の途中でユーザーが替わったとき、次のページの取得と受取確認に新しいユーザーの認証情報を使っていたのを修正しました。途中でユーザーが替わると、エラーコード 1003 (AuthenticationFailed) で止まります。WebPortal で受け取った報酬の受取確認も、受け取ったときのユーザーの認証情報で送ります。
- `syncItemGrants` の `onGrants` / `onComplete` / `onError`、WebPortal の `onShown` / `onClose` / `onError` / `onMissionChallenge`、`progressMission` の `onError` が投げた例外が、ログにも出ずに消えていたのを修正しました。アプリの未処理例外として `Zone` のエラーハンドラに届きます。
- `showWebPortal` / `preloadWebPortal` に渡したオプションが、閉じる以外の終わり方（表示の失敗や別の `preloadWebPortal` での置き換えなど）では解放されずに残っていたのを修正しました。Android では、不要になった後に SDK の機能をいずれか呼んだ時点で解放されます。
- 認証の確認が済む前に通信が切れるなどして、認証が完了しないまま 1 時間ほどたつと、`authenticate` が結果を返さずに再試行を続ける問題を修正しました。保存済みの認証情報を使って自動で認証を完了します。保存済みの認証情報もサーバーに受け付けられなかったときは、エラーコード 1003 (AuthenticationFailed)、message `Failed to complete previous authentication` を返します。
- Android: 認証情報が保存されていない状態（初回のログインやユーザーの切り替えの後）で `authenticate` を呼び、完了を待たずに `progressMission` を呼ぶと、エラーコード 1006 (StorageError)、message `Mission progress queue not initialized` になることがあったのを修正しました。認証の準備が済んだ後に送信待ちへ積みます（iOS と同じ）。
- ログインの直後に `unauthenticate` し、すぐに別のユーザーでログインして `progressMission` を呼ぶと、その進捗が前のユーザーに加算されることがあったのを修正しました。
- `progressMissionImmediate` の送信中に `unauthenticate` やユーザーの切り替えがあると、別のユーザーの認証情報で送り直したり、結果を別のユーザーのミッション一覧に反映したりすることがあったのを修正しました。この場合はエラーコード 1003 (AuthenticationFailed)、message `Session changed` を返します。
- 時刻の同期ができないまま（オフラインでの起動など）積んだミッション進捗が、端末の時計が進んでいると、通信が戻った後に送られずに捨てられることがあったのを修正しました。
- 日次・週次などのミッションで周期が替わった後に `progressMissionImmediate` を呼ぶと、結果とミッション一覧に前の周期の「達成済み・受取済み」が残ることがあったのを修正しました。
- `unauthenticate` の前に呼んだ `showWebPortal` / `preloadWebPortal` が、表示の準備（トークンの取得など）に時間がかかったとき、`unauthenticate` の後に開くことがあったのを修正しました。
- iOS: `closeWebPortal` の直後（閉じるアニメーションの間）に `showWebPortal` を呼ぶと、何も表示されなかったのを修正しました。アプリの画面遷移のアニメーション中に呼んだときに、WebPortal が表示されないまま `onShown` が呼ばれることがあったのも修正しました。
- iOS: 全画面の WebPortal の再表示の準備中に `closeWebPortal` や `unauthenticate` を呼ぶと、閉じられない全画面が残ることがあったのを修正しました。
- iOS: WebPortal 内の操作で全画面の WebPortal を閉じた後に、認証 Cookie の更新の失敗などによる `onError` が呼ばれることがあったのを修正しました。また、再表示したときに認証 Cookie の更新が止まったままになり、長く表示していると WebPortal がエラー画面になることがあったのを修正しました。
- Android: WebPortal のページの読み込みが終わる前に届いたポイント・報酬の受取通知を、取りこぼすことがあったのを修正しました。
- Android: targetSdk 36 以上のアプリを Android 16 以上で動かしたとき（予測型の「戻る」を有効にしたアプリを Android 13 以上で動かしたときも）、全画面の WebPortal で「戻る」の操作が効かなかったのを修正しました。
- アプリをバックグラウンドから戻したときに、WebPortal の認証 Cookie が古いまま残り、WebPortal がエラー画面になることがあったのを修正しました。
- SDK の設定をサーバーから取得する途中で失敗すると、その後サーバー側で設定を変えても反映されなくなることがあったのを修正しました（すでにこの状態の端末も、次の起動で直ります）。
- Android: 通信状態が悪いときに、SDK の内部の送信が `authenticate` の完了や WebPortal の表示の準備などを遅らせることがあったのを修正しました。

## [1.2.0] - 2026-07-21

### Changed
- WebPortal で複数のミッション報酬をまとめて受け取った際の内部処理を改善しました。報酬の受取通知と受取確認の送信を一括で処理するようになり、通信回数が削減されます。`RewardReceiveCallback` は従来どおり報酬 1 件ごとに発火するため、ホストアプリ側の対応は不要です。

## [1.1.0] - 2026-07-03

### Changed
- `RewardReceiveCallback` に第4引数 `missionCode` を追加 — `(String grantId, String itemCode, int quantity, String missionCode)`。WebPortal のアイテム報酬受取通知で、対象ミッションのミッションコード（アプリ側マスタと対応するコード値）を受け取れるようになりました。旧シグネチャのコールバックはコンパイルエラーになるため、引数を1つ追加してください。

## [1.0.0] - 2026-06-20

初回公開リリース。

### Added
- `PoilinkSDK.setConfig()` — client_id / client_secret の設定
- `PoilinkSDK.initialize()` / `initializeAsync()` — SDK 初期化
- `PoilinkSDK.authenticate()` / `authenticateAsync()` / `unauthenticate()` — ユーザ認証・セッション終了 (ユーザ切替時は `unauthenticate()` → `authenticate()` の 2-step が必須)
- `PoilinkSDK.setRefreshToken()` / `getRefreshToken()` (および `Async` 版) — アカウント引き継ぎ用 RefreshToken の設定・取得
- `PoilinkSDK.showWebPortal()` / `closeWebPortal()` / `preloadWebPortal()` — WebPortal 表示制御 (Fullscreen / Embedded 対応)
- `PoilinkSDK.progressMission()` / `progressMissionImmediate()` (および `Async` 版) — ミッション進捗更新 (キュー版 / 即時版、`ProgressMissionMode.increase` / `atLeast` をモード引数で指定)
- `PoilinkSDK.getMissionList()` — キャッシュからミッション一覧取得 (`MissionListFilter` によるフィルタ対応)
- `PoilinkSDK.syncItemGrants()` — 保留中アイテムグラントの同期 (ページネーション自動処理)
- iOS / Android ネイティブブリッジ (Pigeon)
- `PoilinkErrorCode` 列挙 (1001-1014)
