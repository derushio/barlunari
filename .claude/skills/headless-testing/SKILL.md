---
name: headless-testing
description: Barlunari のテストを書く・実行するとき、フェイクやスタブを用意するとき、スナップショットの PNG で見た目を確かめるとき、アプリの起動確認をするときに使います。カーソルやフォーカスを奪わないヘッドレスのテスト方針を定めます。
---

# headless-testing

このプロジェクトのテストと動作確認は、利用者のカーソルとフォーカスを奪わないヘッドレスな方法だけで行います。

## 禁止事項

- 画面に表示するウィンドウを開くテストを書かない。スナップショットのオフスクリーンの `NSWindow` と、操作ツールの完全に透明で背面の `NSWindow` は、利用者の目にも操作にも触れないので例外とする
- AppleScript、`cliclick`、`osascript` などでカーソルやフォーカスを操作しない
- `open` を `-g -j` なしで使って、アプリを前面に出さない。起動確認は `open -g -j <Barlunari.app のパス>` で行う
- 画面を操作する UI テストを書かない

## Swift Testing の書き方

- `import Testing` を使い、`@Test` と `#expect` で書く。XCTest は使わない
- テスト関数名は振る舞いを表す。例は `func 終日予定は重なるすべての日に入る()` です
- 関連するテストは `@Suite` でまとめる
- 入力だけが違う場合は `@Test(arguments:)` でパラメーター化する
- 非同期のテストは `async throws` で書く。時間を待つ `sleep` は使わず、フェイクで制御する
- 現在時刻は `DateProvider` のフェイクで固定し、`Calendar` とタイムゾーンもテスト側で指定する

## レイヤーごとのテスト

| レイヤー | 何でテストするか |
| --- | --- |
| Domain | 依存なしの単体テスト。不正な値で `DomainError` が投げられること、`AgendaBuilder` の並び順、除外条件、辞退した予定を含める引数による絞り込み（重複の除去の後に除くこと）と、辞退した予定を色に数えないことを確かめる |
| Application | `BarlunariPreviewSupport` のフェイクのリポジトリとポートでユースケースをテストする |
| Infrastructure | `EventKitMapper` を `EventKitEventValue` などの値で確かめる。`EKEventStore` に触れるテストは書かない。許可のダイアログが出て、フォーカスを奪うためである。UserDefaults の代わりにテスト専用の suite を使い、実物に触れない形にする |
| Presentation | 位置の計算（`PopoverPlacement`）と閉じ方の判断（`PopoverEscapeAction`、`PopoverToggleGate`）は純粋な値のテストで確かめる。`MenuBarPanel` は画面に出さず（`orderFront`、`makeKey` を呼ばず）、内容の大きさを変えて、フレームの書き直しと上端が動かないことを確かめる。`NSStatusItem` は作らない。PreviewSupport のフェイクで ViewModel を組み立てて `Harness` でテストする。URL を開く処理は `FakeURLOpener` に差し替える。日付の変更などの通知は、専用の `NotificationCenter` で流す。複数のアカウントは `SampleData.accounts` の 2 アカウントで確かめ、許可の状態は `Harness` の `status` と `statusAfterRequest`、カレンダーがない状態は `accounts` と `calendars` に空を渡して再現する。ウインドウは開かず、ViewModel の状態を検証する |
| 見た目 | `barlunari-snapshots` で PNG にして目で確かめる |

## フェイクの置き場所

フェイク実装とサンプルデータは `BarlunariPreviewSupport` に置きます。テストターゲットごとに同じフェイクを重複して書かず、ここを共有します。フェイクは Domain と Application のプロトコルだけに依存します。`FakeCalendarAccessAuthorizer`、`FakeSystemSettingsOpener`、`FakeLaunchAtLoginService`、`FakeURLOpener`、`FixedDateProvider`、`InMemoryCalendarRepository`、`InMemoryCalendarEventRepository`、`SyncableEventRepository`、`FakeCalendarSourceRefresher`、`InMemoryCalendarVisibilityRepository`、`InMemoryDisplayModeStore`、`InMemoryFirstWeekdayStore`、`InMemoryCountdownTargetSettingsRepository`、`AdvancingDateProvider`、`SampleData` があります。テスト固有の挙動が要るフェイクは、各テストターゲットの `Fakes.swift` や `TestSupport.swift` に置いてかまいません。

## EventKit の値によるテスト

- EventKit の型は `Sendable` ではなく、実物の `EKEventStore` は許可のダイアログを出すため、テストでは使わない。`EventKitCalendarStore` はテストしない
- `EventKitMapper` は、`EventKitValues.swift` の値（`EventKitSourceValue`、`EventKitCalendarValue`、`EventKitEventValue`）を作って確かめる。`@testable import BarlunariInfrastructure` で内部の型を使う。暦は `FixedDateProvider` で固定する
- 分岐ごとにテストを書く。終日予定の終了日、複数日の終日予定、終了が開始より前の予定、出欠の対応表、会議の URL を探す順、会議サービスでない URL を飛ばす場合、メモの URL の末尾の句読点がある
- 許可の状態は `FakeCalendarAccessAuthorizer` で再現する。`status` に `.notDetermined`、`.denied`、`.fullAccess` を渡し、`requestError` で許可を求める操作の失敗を再現する。システム設定を開く操作は `FakeSystemSettingsOpener` が記録する
- 予定の詳細は、ViewModel のテストで、詳細の開閉、一覧に戻る条件、読み直しでの扱い、URL を開く処理を確かめる。読み直しは `ScriptedEventRepository` の `gate()` と `resume(at:events:)` で、返す予定を差し替えて再現する。URL を開く処理は `FakeURLOpener` が記録する。`SampleData` の「デザインレビュー」は、詳細の全項目を持つ。「新機能の企画会議」（10 月 28 日 15 時）は自分が未回答の招待で、出欠の回答欄を持つ。回答の成功、二重送信の防止、失敗、辞退後に詳細が残ることは `FakeEventResponder`（`hold()` で保存中を再現し、`setFailure(_:)` で失敗させる）で確かめる
- 重複の除去は `AgendaBuilder` のテストで、`iCalendarUID` を持つ予定と持たない予定を使って確かめる。`SampleData` の祝日の予定は、2 つのアカウントで UID が同じになる

## スナップショットで見た目を確かめる手順

1. `swift run barlunari-snapshots .playwright/snapshots` を実行する。画面に出さないオフスクリーンの `NSWindow` に `NSHostingView` を入れ、`cacheDisplay` で PNG にする。`NSApplication.shared.setActivationPolicy(.prohibited)` を呼ぶので、前面にもキーにもならず、利用者のフォーカスを奪わない。`makeKeyAndOrderFront` と `activate` は呼ばない。状態ごとに `<名前>-light` と `<名前>-dark` を出し、「コントラストを上げる」がオンの表示は `<名前>-contrast-light` と `<名前>-contrast-dark` に出す
2. 複数のアカウントの見た目は、アカウントごとのセクションのカレンダータブの PNG で確かめる。許可が未決定、拒否、カレンダーなしの案内は、ポップオーバーと設定のカレンダータブの PNG で確かめる。設定の一般タブは `settings-general`（「辞退した予定を一覧と日の欄に表示」がオン、「週の始まり」が「システムの設定に従う」）、`settings-general-declined-off`（オフを保存したあとに開き直した状態）、`settings-general-first-weekday-monday`（「週の始まり」に月曜日を保存したあと）で確かめる。月曜始まりの月表示は `month-first-weekday-monday-light`、コンパクト表示は `popover-first-weekday-monday-light` で確かめる。ツールバーのタブ、タイトル、タブごとの高さは、アプリと同じウインドウで描いた `settings-window-general-*`、`settings-window-calendars-*`、`settings-window-countdown-*` で確かめる。設定の、非表示のカレンダー、読み込み中、許可がない状態、保存の失敗は `settings-calendars-hidden-*`、`settings-calendars-loading-*`、`settings-countdown-loading-*`、`settings-countdown-denied-*`、`settings-general-error-*` で確かめる。進行中の予定は `popover-ongoing-*`、`month-ongoing-*`、終日の欄に出る進行中の予定は `month-ongoing-entire-day-*`、未回答の次の予定は `popover-next-needs-response-*`、`popover-detail-next-needs-response-*` で確かめる。詳細のタイトルが長い予定は `popover-detail-long-title-*`、`month-detail-long-title-*` で確かめる。最初の読み込み中は `popover-loading-*`、出欠の保存中は `popover-detail-rsvp-responding-*`、カレンダーの一覧の読み込み中と許可がない状態は `popover-calendars-loading-*`、`popover-calendars-denied-*` で確かめる。行と操作のボタンのホバーは `popover-hover-*`、`popover-detail-hover-*`、`month-hover-*`、`month-detail-hover-*` で確かめる（環境の値 `showsHoverState` を渡し、共通の部品をすべてホバー中の見た目で描く）。予定の詳細は `popover-detail-light`、`popover-detail-dark`、`popover-detail-minimal` で確かめる。残り時間の対象のチェックボックスは `popover-detail-countdown-on-light`、`popover-detail-countdown-on-dark`（オン）、`popover-detail-countdown-off-light`、`popover-detail-countdown-off-dark`（対象外にした後）、`popover-detail-countdown-allday-light`、`popover-detail-countdown-allday-dark`（終日の予定。チェックボックスがなく「終日の予定は残り時間に含めません」の説明だけが出る）、`popover-detail-countdown-declined-light`、`popover-detail-countdown-declined-dark`（辞退した予定。オンで「辞退した予定は残り時間に含めません」の説明つき）、`popover-detail-countdown-calendar-excluded-off-light`、`popover-detail-countdown-calendar-excluded-off-dark`（カレンダーの設定で含めない予定。チェックがオフで「このカレンダーは残り時間に含めない設定です」の説明つき）、`popover-detail-countdown-calendar-excluded-on-light`、`popover-detail-countdown-calendar-excluded-on-dark`（同じ予定にチェックを入れた後。「このカレンダーは含めない設定ですが、このタイトルは含めます」の説明つき）で、設定の「残り時間」タブは `settings-countdown`（すべて含める）、`settings-countdown-excluded`（Google の「日本の祝日」を非表示にし、「仕事」アカウントの「仕事」を含めない。非表示のカレンダーはチェックボックスが無効で「非表示」が出る）で確かめる。メニューバーの残り時間の文字は `menubar-countdown-light`、`menubar-countdown-dark` で確かめる。残り時間の記号は、日の欄（時間軸と終日の行）と月のマス目を `month-day-countdown-marks-light`、`month-day-countdown-marks-dark`、2 列の月表示を `month-two-column-countdown-marks-light`、コンパクト表示の予定一覧を `popover-countdown-marks-light`、`popover-countdown-marks-dark` で確かめる（「仕事」カレンダーを含めない設定にして、対象から外した時刻付きの「確認」と、含めないカレンダーの予定を個別に対象にした「設計会議」「週次定例」「1on1」に付く。終日の「創立記念日」「引っ越し」には付かない）。日の欄のブロックの時刻が枠で切れないことは `month-day-overlap-light` の 10 月 23 日の「確認」、`month-day-dense` で確かめる。表示するカレンダーの一覧は `month-calendars-light`、`month-calendars-dark`、`popover-calendars-light`、`popover-calendars-dark` で確かめる。出欠の回答欄は `popover-detail-rsvp-light`、`popover-detail-rsvp-dark`（未回答）、`popover-detail-rsvp-accepted-light`、`popover-detail-rsvp-accepted-dark`（承諾後）、`popover-detail-rsvp-declined-light`（辞退後）、`popover-detail-rsvp-error-light`、`popover-detail-rsvp-error-dark`（保存に失敗）、`popover-detail-rsvp-alarms-light`（出欠は保存したが通知を付け直せなかった）、`month-detail-rsvp-light`（月表示の詳細の列）で確かめる。狭い画面の 2 列は `month-two-column-light`、`month-two-column-detail-light`、`month-two-column-calendars-light` で確かめる。3 列の月表示は、詳細の列の空の状態を `month-light`、詳細を `month-detail-*`、一覧を `month-calendars-*` で確かめ、ほかに `month-light`、`month-dark`、`month-detail-light`、`month-detail-dark`、`month-day-today`（今日の線）、`month-day-events`、`month-day-events-detail`（日の欄の詳細）、`month-day-overlap-light`、`month-day-overlap-dark`（重なる予定と終日の予定）、`month-day-declined-light`、`month-day-declined-dark`（10 月 24 日。月のマス目に辞退した予定がなく、日の欄に取り消し線と薄い破線の枠の辞退した予定がある）、`month-day-declined-hidden-light`（「辞退した予定を一覧と日の欄に表示」をオフにした同じ日。日の欄からも辞退した予定が消える）、`month-day-needs-response-light`、`month-day-needs-response-dark`（10 月 28 日の未回答の予定）、`popover-selected-needs-response-light`、`popover-selected-needs-response-dark`（コンパクト表示の一覧の未回答）、`month-attendance-allday-light`、`month-attendance-allday-dark`（月のマス目は未回答の終日の予定だけが帯になり、辞退した終日の予定は出ない。日の欄の終日の行は、未回答が破線の枠、辞退が取り消し線と薄い破線の枠）、`month-day-events-empty`、`month-day-dense`、`month-next-month`、`month-not-determined`、`month-denied`、`month-error`、`month-loading` で確かめる。詳細の内容がスクロールで切れる長さのときは、`barlunari-ui-driver` で詳細をスクロールして、続きを確かめる
   カラーパレットは `palette-light`、`palette-dark`（全色を役割ごとに並べた一覧）、多色のカレンダーの月表示は `month-colorful-light`、`month-colorful-dark` で確かめる
3. 出力された PNG を Read ツールで開き、意図した見た目かを自分の目で確かめる。寸法の数値だけで完了にしない
4. 崩れや欠けがあれば View を直し、1 から繰り返す
5. 新しい画面や状態を足したときは、`barlunari-snapshots` にも追加する。ViewModel は `Fixture` が PreviewSupport のフェイクで組み立てる

## AIUI テスト（barlunari-ui-driver）

ポップオーバーを AI が 1 操作ずつ動かし、操作のたびに PNG を見て判断する。`barlunari-ui-driver` が、本物の `CalendarPopoverView` と `CalendarPopoverViewModel` を `BarlunariPreviewSupport` のフェイクと固定の現在日時で組み立て、アプリと同じ `MenuBarPanel`（同じ `NSHostingView` の設定と同じフレームの決め方）に載せ、ディスプレイの範囲内に完全に透明にして置く。合成した `NSEvent` をアプリのイベントキューへ直接渡すので、利用者のカーソルとフォーカスは奪わない。`CGEvent.post`、AppleScript、`cliclick` は使わない。

### 手順

1. `swift build --product barlunari-ui-driver` でビルドする
2. Bash ツールの `run_in_background: true` で、`serve` を 1 回だけ起動する。コマンドは `<worktree の絶対パス>/.build/debug/barlunari-ui-driver serve <worktree の絶対パス>/.playwright/ui` のように、絶対パスで書く。起動時に、そのディレクトリの古い PNG、ログ、パイプを削除する。`rm` は使わない
   色の見やすさを確かめるときは、末尾に `colorful` を付ける（`serve <ディレクトリ> colorful`）。明るい色、暗い色、低彩度の色を含む 28 のカレンダーと、それぞれの予定を持つ `ColorfulSampleData` を使う。外観は `appearance light|dark` で切り替える
   予定の多いデータで測るときは、末尾に `--dense` を付ける（`serve <ディレクトリ> --dense`）。選べる全日に時刻付きの予定が 3〜8 件、週ごとに終日や複数日の予定が 2〜3 件、長いタイトルもある。`SampleData.denseMonthViewEvents` を使う。付けなければ `SampleData.monthViewEvents` である
   タイトルの完全一致を確かめるときは `--titles` を付ける（`serve <ディレクトリ> --titles`）。`SampleData.titleRuleEvents` を使い、`monthViewEvents` に、10 月 25 日 8:00 の「朝会」（予定の ID `title-same`）、8:30 の「朝会の準備」（`title-partial`）、9:00 の「朝会 」（末尾に半角の空白。`title-trailing-space`）、10 月 26 日 9:00 のプライベートの「朝会」（`title-other-calendar`）を足す。10 月 22 日の「朝会」は `busy-1` である。`--legacy <予定の ID>[=on][,<予定の ID>[=on]...]` を付けると、以前の形式の予定ごとの選択を入れて起動し（`<予定の ID>` は対象外、`<予定の ID>=on` は対象。例 `--legacy title-same,title-partial=on`）、移行の規則は、終日の予定の選択と、既定で対象の予定の対象は移さず消し、時刻付きの予定の対象外と、含めないカレンダーの予定の対象は移す。起動時の読み込みで移行が走る（例 `serve <ディレクトリ> --titles --legacy title-same`）。状態の行の `残り時間に含めないタイトル=N件[「朝会」,...]` は保存されているタイトルの選択、`以前の形式=N件` は移行されずに残っている以前の形式の選択である。設定の「残り時間」タブのタイトルの一覧は、`settings open`、`settings tab 残り時間`、`scroll 240 300 -300 wheel` のあと、行ごとの「含める」ボタンが x=428 にあり、1 行目が y=350、2 行目が y=387 である（`--titles --legacy title-same,busy-2` のとき。座標は `screenshot` の PNG で確かめてから押す）。押すとそのタイトルの選択が消え、行が消える
3. 1 回の Bash 呼び出しで 1 操作だけ、前面で `send` を実行する。`send` は `serve` の準備ができるまで待ち、操作の結果が出たら 1 行を返す

   ```sh
   .build/debug/barlunari-ui-driver send .playwright/ui "click 100 345"
   ```

4. 結果の 1 行にある PNG を Read ツールで開き、意図した状態かを自分の目で判断する。1 行には、手順の番号、コマンド、PNG のパス、画素の寸法（`px`）、ポイントの寸法（`pt`）、倍率（`scale`）、操作の CPU 時間（`cpu`、`cpuSettle`）、ViewModel の状態（表示モード、選択日、表示月、状態、開いている詳細のタイトル、一覧の日数、選択日の件数と内訳）が入る。末尾の `取得=N回 同期要求=M回` は、予定を取得した回数と、サーバーとの同期を求めた回数である。`arrow.clockwise` の更新ボタンは `click` で押せる。1862x1100pt の月表示では、右下の約 (1757, 1074) にある。パネルのフレームは `panel=x,y,幅,高さ top=上端` で、表示モードの切り替えで高さが変わり、`top` が動かないことと、コンパクト表示の詳細とカレンダーの一覧の開閉では高さが変わらないことを確かめる。`カレンダー一覧=開(読み込みの状態 非表示=N件)` は、表示するカレンダーの一覧の開閉と、非表示のカレンダーの数である。`key escape` のあとの `直近のEsc=` は、閉じたもの（`closeDetail`、`closeCalendarFilter`）か、パネルを閉じる動作（`closePanel`）を示す。状態の要約だけで判断せず、必ず PNG を見る
5. 判断してから次の操作を送る。複数の操作を 1 回の Bash 呼び出しにまとめない。`cd`、`sleep`、シェル変数、`&&` と `;` による連結も使わない
6. 終わったら `send .playwright/ui "quit"` で `serve` を止める。止まらなければプロセスを終了する

### コマンド

座標は PNG ではなく View のポイントで、左上が原点である。PNG の画素は `scale` 倍なので、PNG 上の座標を `scale` で割る。操作のたびに表示が落ち着くまで待ってから、`<ディレクトリ>/NNN-<操作名>.png` を書く。

| コマンド | 内容 |
| --- | --- |
| `click <x> <y>` | mouseMoved、mouseDown、mouseUp を送る |
| `hover <x> <y>` | mouseMoved を送る |
| `press <x> <y>` | ボタンを押したままの表示を PNG に書き、ボタンの外で離す。押したボタンの操作は実行されない |
| `scroll <x> <y> <dy> [trackpad\|wheel\|fling\|drag]` | `dy` の符号は `NSEvent.scrollingDeltaY` と同じで、負で一覧が先へ進む。`trackpad`（既定）は精密な連続スクロールの began、changed、ended と、慣性の momentum を送る。`wheel` は精密でない 1 回のホイールで、`dy` は行数である。`fling` と `drag` は性能の計測に使う。`fling` は 120Hz の 1 フレームごとに、指が触れている間の 8 個のイベントと、0.94 倍ずつ減る慣性のイベントを送る。合成した慣性のイベントは `NSScrollView` に反映されないので、慣性の区間の重さを測るときは `drag` を使う。`drag` は同じ変化量の並びを、すべて指が触れたままのイベントとして送り、合計でおよそ `dy` だけ動く |
| `key escape|cmd+1|cmd+2` | Esc、⌘1、⌘2 の keyDown と keyUp を送る。⌘1 が月表示、⌘2 がコンパクト表示 |
| `wait <ms>` | 待ってから撮る |
| `chain <コマンド> ; <コマンド> ...` | 最後のコマンドの前の操作では、表示が落ち着くまで待たず、PNG も撮らずに次へ進む。操作の直後の操作（日を選んだ直後のスクロール、大きなスクロールの直後の「今日」）を再現するために使う。間を空けるときは `wait <ms>` を挟む。結果の 1 行と PNG は最後のコマンドのもの。通常の AIUI テストの 1 操作ずつの確認には使わず、タイミングに依存する不具合の再現にだけ使う |
| `remote-add <タイトル>` | サーバーにだけある予定を、選択日の 14 時から 1 時間の予定として 1 件用意する。この時点ではローカルに届かず、パネルに出ない。`show` でパネルを出し直す、更新ボタンを押す、`wake` を送るなどで次に同期を求められたとき、ローカルへ入り、`.calendarStoreDidChange` が送られて読み直される |
| `rsvp-fail on\|off` | 出欠の回答を、保存の失敗（`saveFailed`）で失敗させるかを切り替える。`on` で以後の回答が失敗し、詳細にエラーの文と「カレンダーで開く」ボタンが出る。成功した回答は予定のリポジトリに反映され、変更通知で読み直される。結果の 1 行の `出欠=` は、開いている詳細の自分の出欠で、`出欠=needsAction(回答欄あり 状態=idle)` の形である。状態は `idle`、`responding(...)`、`failed("理由")`。回答欄がない予定は `出欠=承諾(回答欄なし)`。詳細を開いていなければ `出欠=` は出ない。続く `回答=N件` は成功した回答の数、`回答失敗=on|off`、`カレンダーで開いた=N件` は「カレンダーで開く」を押した数、`開いた URL=N件[<最後の URL>]` は「参加」とリンクで開いた数と、最後に開いた URL |
| `store-change <回数>` | `.calendarStoreDidChange` を指定した回数、続けて送る。読み直しは進行中の取得を取り消さず 1 回にまとまるので、`取得=` は増えても 1 か 2 である。同期は求めない |
| `clock +<秒>` | 現在時刻を指定の秒数だけ進める。ポップオーバーとメニューバーの残り時間（`MenuBarCountdownViewModel`）は同じ `AdvancingDateProvider` を参照し、進めたあとに両方を再計算させる。基準は `SampleData.now`（2026-10-24 12:00）で、この日は 14:00 に承諾済みの「デザインレビュー」、16:00 に辞退した会議、19:00 に「夕食」がある。結果の 1 行の `メニューバー="02:00"(次の予定まで2時間)` は表示の文字列とラベルで、対象の予定がなければ `メニューバー=アイコン` である。詳細を開いているときは `残り時間に含める=on|off` も出る（終日の予定の詳細はチェックボックスがないので `残り時間に含める=なし(終日)`）。チェックボックスは SwiftUI の `Toggle`（`.toggleStyle(.checkbox)`）で、`click` が効く |
| `wake` | 注入したワークスペースの通知センターに `NSWorkspace.didWakeNotification` を送る。同期を求め、読み直す |
| `appearance light\|dark` | パネルの外観を切り替える。既定はライト。パレットの色の役割（薄い背景、選択中の背景、点と線、文字）がライトとダークで切り替わることを確かめる |
| （状態の行）`設定を開いた=` と `終了=` | パネル下部の「設定」と「終了」が押された回数。操作ツールでは、設定のウインドウを開かず、アプリも終了しない。下部のボタンの押せる範囲と、押し間違いがないかをこの回数で確かめる |
| `settings open` / `settings close` / `settings tab <一般\|カレンダー\|残り時間>` / `settings weekday <システム\|曜日の名前>` | `open` は、ポップオーバーと同じ `DataChangeNotifier` を共有する設定のウインドウ（アプリと同じ `SettingsWindowController.makeWindow` が作るウインドウの内容）を、ポップオーバーと同じく完全に透明で背面のオフスクリーンのウインドウ（key にしない）に作り、以降の click、hover、scroll、key、screenshot の対象にする。開くたびに作り直すので、保存した値の表示も確かめられる。`close` は対象をポップオーバーに戻す。一般タブの「辞退した予定を一覧と日の欄に表示」のトグルは (437, 75) にある。結果の 1 行の `操作対象=` が `ポップオーバー` か `設定` で、`辞退した予定を表示=on|off(保存=[...])` は設定の値と、トグルで保存した値の履歴である。`残り時間に含めないカレンダー=1件[仕事/仕事]` は、設定の「残り時間」タブで含めないカレンダーの数と、`アカウント名/カレンダー名` である（設定を開いたときに読み込むので、開く前は `0件[]`）。タブは `settings tab <一般\|カレンダー\|残り時間>` で切り替える。「残り時間」のタブでは、「Google」の「プライベート」が (37, 92)、「日本の祝日」が (37, 129)、「仕事」アカウントの「仕事」が (37, 221)、「日本の祝日」が (37, 258) で、チェックボックスは座標が変わりうるので、`screenshot` の PNG で位置を確かめてから押す。含めないカレンダーを増やすと、`メニューバー=` が変わる。`週の始まり=月曜日(保存=[月曜日,システム])` は設定の値と保存の履歴（`システム` は保存を消した呼び出し）、`曜日の見出し=月火水木金土日` はポップオーバーの曜日の見出しの並びである。`weekday` は、設定の一般タブの「週の始まり」を、`システム`（システムの設定に従う）か `月曜日` のような名前で選ぶ。ハーネスの日付の提供元は `FirstWeekdayOverridingDateProvider` とメモリの保存先で組み立てるので、選ぶとポップオーバーの曜日の見出し、マス目、位置に反映される。「週の始まり」は SwiftUI の `Picker`（`.pickerStyle(.menu)`）で、`click` で押すと `NSMenu` のトラッキングが始まって操作ツールが戻らない。ビューの階層の `NSPopUpButton` は表示用で、項目も action も持たないので、`weekday` はコントロールを通さず、`Binding` の set と同じ `SettingsViewModel.setFirstWeekday(_:)` を呼ぶ |
| `hide` / `show` | パネルを隠して出し直す。`hide` はアプリの `MenuBarController.close` と同じ `orderOut`、`show` は同じインスタンスを出し直し、`popoverDidAppear()` を呼ぶ。アプリではパネルが key になったときに `popoverDidAppear()` が呼ばれる。アプリは `orderFrontRegardless` と `makeKey` で出すが、操作ツールは完全に透明・背面・key にしない設定を保つため `orderBack` で出す。ウインドウが隠れたときと出たときの処理（先に用意した画像を捨てる、出た直後の先の用意）を再現する。性能の計測では `chain hide ; wait 300 ; show ; wait 3500 ; scroll ... drag` のように使う |
| `replace` | パネルを新しいウインドウに作り直して出す。アプリの `MenuBarController` が、フルスクリーンの操作スペースから外れたパネルを作り直すときと同じく、同じ ViewModel で新しい `CalendarPopoverView` を組み立てる。アプリでは作り直したパネルが key になると `popoverDidAppear()` が呼ばれるので、このコマンドも呼ぶ。詳細と表示するカレンダーの一覧は開いたときと同じく閉じ、表示月、選択日、表示モード、非表示のカレンダーは残る。アプリが作り直すのは開いて 0.9 秒以内で、パネルが利用者に見えていないときだけなので、`show` の直後に送って、そのあとの操作が作り直したパネルに届くかを確かめる |
| `placement <user\|single> <x> <y> [compact]` | 仮想のディスプレイの配置（`user` は利用者の 3 枚、`single` は 1 枚。座標は画面座標で左下原点）とクリックの位置から、パネルのフレームを返す。ウインドウは作らず、何も出さない |
| `screenshot <名前>` | 操作せずに撮る |
| `quit` | `serve` を止める |

`fling` と `drag` の結果の 1 行には、フレームの数 `frames`、フレームごとの CPU 時間の最大 `frameCpuMax` と 95 パーセンタイル `frameCpuP95`（ミリ秒）、経過時間が 1 フレームの間隔の 1.5 倍を超えたフレームの数 `late`、フレームごとの CPU 時間の列 `list` が入る。負荷や周波数でぶれる ms の代わりに比べられるよう、フレームごとの命令数（100 万単位）の最大 `frameInsMax` と列 `insList` も入る。ただし、操作ツールのウインドウは key にならないので `onContinuousHover` は届かない。カーソルが入ったときの先描きは、このツールでは再現されない。120Hz の 1 フレームは 8.3ms なので、`frameCpuMax` がこれを超えるフレームは描画が間に合っていない。

`cpu` は、その操作の処理にかかったプロセスの CPU 時間（`getrusage(RUSAGE_SELF)` の user と system の合計の差分。ミリ秒）である。範囲は、イベントを送り始めてから、表示が落ち着くまで待つ処理の前までで、PNG を撮る処理と落ち着くまで待つ処理は含まない。`cpuSettle` は、落ち着くまで待つ処理まで含めた値である。スクロールなどの重さを数値で比べるときに使う。

`serve` は、準備ができたときに出す `ready` の行に、起動時の初期化（ポップオーバーの組み立て、最初の読み込み、表示が落ち着くまでの待ち）の CPU 時間 `cpuInit` と、プロセスの起動からの合計 `cpuProcess` をミリ秒で出す。ポップオーバーを開くコストを比べるときに使う。`ready` の行は、`serve` を起動した Bash の出力に出る。

座標が範囲外、コマンドが不正なときは `error: ...` を返し、終了コードは 1 になる。

### 仕組みと制約

- 画面外の座標に置いたパネルでは `NSScrollView` がスクロールを反映しないため、ウィンドウは完全に透明（`alphaValue = 0`）、デスクトップより背面、マウスを通す（`ignoresMouseEvents`）にして、ディスプレイの範囲内に `orderBack` で置く。key にもアプリの前面化もしない
- マウスは `NSApp.sendEvent` から届ける。ローカルモニター（`NSEvent.addLocalMonitorForEvents`）も呼ばれる。AppKit のボタンは mouseDown の中で mouseUp を待つため、アプリ自身のキューに mouseUp を積んでから mouseDown を送る
- スクロールは `CGEvent` の scroll wheel（`scrollWheelEvent2`）に phase、momentum phase、連続かどうかを設定して `NSEvent(cgEvent:)` に変換する。`CGEvent` は post しない。スクロールの `CGEvent` はウィンドウ番号を保持せず `window` が nil になるため、`window` と位置だけを差し替えた `NSEvent` のサブクラスを `NSApp.sendEvent` に渡す。ローカルモニターとウィンドウの両方に届く
- キーは `windowNumber` のパネルへ `NSApp.sendEvent` が渡す（パネルは key にしない）。`window.sendEvent` を重ねて呼ぶと Esc が 2 回届く
- 操作ツールの処理はメインアクターの 1 つのジョブの中で動く。ランループを回すだけでは、アプリのメインアクターの Task（予定の読み込み、`Task.sleep` のあとの処理）が操作の終わりまで動かず、実際のアプリと違う順に処理が進む。待つ間は、ランループを 1ms ずつ回しては `Task.yield()` で順番を譲る
- 設定のウインドウ、メニューバーの項目、パネルの開閉と閉じ方（外のクリック、他のアプリの前面化、アイコンの再押下）は対象外である。実機で確かめる。見た目は `barlunari-snapshots` で確かめる

保存先は `.playwright/` 配下にします。`.playwright/` は `.gitignore` に入れておきます。

### 表示するカレンダーの一覧の操作

- 座標は、直前の結果の PNG（`scale=1.0` のとき PNG の画素がそのままポイント）から読む。月表示（1862x1100pt の 3 列）では、見出しの一覧のボタンは約 (942, 26)、開くと右の詳細の列（x が約 1502 から右）に、アカウントのチェックボックス、カレンダーのチェックボックスが縦に並ぶ。日の欄（x が約 1121 から 1488）の時間軸のブロックは x が約 1174 から 1476、y は PNG を見て決める（1 時間 48pt）。予定を押すと詳細の列に詳細が出て、日の欄のスケジュールはそのまま残る。詳細の閉じるボタン（xmark）は約 (1825, 71) で、`click` で空の状態に戻れる。`key escape` でも戻れる。座標は PNG を見て決める
- `click 942 26` で開き、チェックの `click` を続け、`key escape` か閉じるボタンで閉じる。1 つ切り替えても閉じない
- チェックボックス（`.toggleStyle(.checkbox)` の `Toggle` を含む）と、`Controls.swift` のボタンのスタイルを使うボタンは、`click` が効く。既定のスタイルの SwiftUI の `Toggle` は、このツールの合成したクリックに反応しない。コンパクト表示では、見出しの一覧のボタンが約 (142, 21) にある

## 実際のアプリのパネルの開閉を確かめる

操作ツールは `NSApp.run()` を通らないので、LaunchServices の起動条件（`open -j` で隠して起動するなど）を再現しない。実際のアプリのパネルの開閉は、自己確認モードで確かめる。

```sh
scripts/bundle.sh
open -g -j --env BARLUNARI_PANEL_SELF_CHECK=1 build/Barlunari.app
# アイコンの押下と同じ処理を 1 回行わせる。開いていれば閉じる
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("io.github.derushio.Barlunari.selfCheckToggle"), object: nil, userInfo: nil, deliverImmediately: true)'
/usr/bin/log show --last 2m --predicate 'subsystem == "io.github.derushio.Barlunari" AND category == "panel"' --style compact
```

- 自己確認モードのパネルは、完全に透明で、マウスを通し、key にならない。利用者の画面とフォーカスは変わらない
- ログの `open+0.3s visible=true occluded=false` で、パネルが画面に出たことを確かめる。`wasHidden` は、開く前にアプリが隠されていたか
- フルスクリーンの操作スペースから外れたパネルの立て直しは、`--env BARLUNARI_PANEL_SELF_CHECK_SPACE=1,0,0` のように、今の操作スペースにあるかの確かめの結果を `1` と `0` の並びで渡して確かめる。開いた直後、0.45 秒後、0.9 秒後、1.35 秒後の確かめに先頭から使い、尽きたら実際の値を使う。ログの `reshow attempt=`、`panel replaced:`、`panel stayed off the active Space` で、どの立て直しを行ったかが分かる。このモードでは、立て直しでアプリを前面にしない
- 自己確認は worktree で組み立てた `.app` で行う。worktree の `.app` は別のバンドル ID を持つので、常駐している `/Applications/Barlunari.app` と設定と許可を共有しない
- 確かめ終えたら、自己確認モードで起動したプロセスを `pkill -f <worktree のパス>/build/Barlunari.app` で終了させる。常駐させるのは `/Applications/Barlunari.app` だけにする
- key になること、Esc、外のクリックで閉じること、フルスクリーンのアプリの上に出ることは、このモードでは確かめられない。利用者が実際に使ったときの panel カテゴリのログで確かめる

## 実行コマンド

```sh
swift test
swift test --filter <テスト名>
swift run barlunari-snapshots .playwright/snapshots
swift build --product barlunari-ui-driver
```
