import AppKit
import Foundation

// Barlunari のポップオーバーを、利用者のカーソルとフォーカスを奪わずに 1 操作ずつ動かす。使い方は .claude/skills/headless-testing/SKILL.md を参照。
// 前面化や activate は呼ばない。利用者のカーソルとフォーカスを奪わない。

let usage = """
使い方:
  barlunari-ui-driver serve <セッションのディレクトリ> [--dense|--colorful|--titles] [--legacy <予定の ID>[=on][,<予定の ID>[=on]...]]
  barlunari-ui-driver send <セッションのディレクトリ> "<コマンド>"
コマンド: chain <コマンド> ; <コマンド> / click <x> <y> / hover <x> <y> / press <x> <y> / scroll <x> <y> <dy> [trackpad|wheel|fling|drag] / key escape|cmd+1|cmd+2 / remote-add <タイトル> / rsvp-fail on|off / store-change <回数> / wake / clock +<秒> / appearance light|dark / settings open|close|tab <一般|カレンダー|残り時間>|weekday <システム|曜日の名前> / hide / show / placement <user|single> <x> <y> [compact] / wait <ms> / screenshot <名前> / quit
"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else { fail(usage, code: 2) }
let directory = URL(fileURLWithPath: arguments[2], isDirectory: true)
/// `serve` の `--dense` は予定の多いデータ（`SampleData.denseMonthViewEvents`）、`--colorful` は色の多いデータ（`ColorfulSampleData`）、
/// `--titles` はタイトルの完全一致の確認用のデータ（`SampleData.titleRuleEvents`）で起動する。
/// `--legacy` は、以前の形式の予定ごとの選択を入れて起動する。`<予定の ID>` は対象外、`<予定の ID>=on` は対象である。起動時の読み込みで、タイトルの選択への移行が走る。
var dataSet: Harness.DataSet?
var legacyEventIDs: [String] = []
var isServeArgumentsValid = true
var index = 3
while index < arguments.count {
    switch arguments[index] {
    case "--dense": dataSet = .dense
    case "colorful", "--colorful": dataSet = .colorful
    case "--titles": dataSet = .titles
    case "--legacy":
        index += 1
        guard index < arguments.count else { isServeArgumentsValid = false; break }
        legacyEventIDs = arguments[index].split(separator: ",").map(String.init)
    default: isServeArgumentsValid = false
    }
    index += 1
}

switch arguments[1] {
case "send":
    guard arguments.count == 4 else { fail(usage, code: 2) }
    do {
        let line = try Session.send(directory: directory, command: arguments[3])
        print(line)
        exit(line.hasPrefix("error") ? 1 : 0)
    } catch {
        fail("\(error)")
    }
case "serve":
    guard isServeArgumentsValid else { fail(usage, code: 2) }
    NSApplication.shared.setActivationPolicy(.prohibited)
    // トップレベルの await（swift_task_asyncMainDrainQueue）は、AppKit のボタンの追跡ループが抜けるときに
    // ランループが止まると、プロセスごと終了する。そのため、ランループは自前で回し続け、処理は Task で動かす。
    Task { @MainActor in
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // 前回の出力が残ると、いまは出していない状態の古い PNG やログを見てしまうため、先に消す。
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where ["png", "fifo", "log"].contains(file.pathExtension) {
                try FileManager.default.removeItem(at: file)
            }
            let legacyChoices = try Harness.legacyChoices(dataSet: dataSet ?? .standard, entries: legacyEventIDs)
            let requests = try Session.requests(directory: directory)
            let cpuBeforeInit = processCPUMilliseconds()
            let driver = await Driver(directory: directory, dataSet: dataSet ?? .standard, legacyChoices: legacyChoices)
            // 起動時の初期化（ポップオーバーの組み立て、最初の読み込み、表示が落ち着くまでの待ち）の CPU 時間。
            let cpuInit = processCPUMilliseconds() - cpuBeforeInit
            print("ready \(directory.path) cpuInit=\(String(format: "%.1f", cpuInit)) cpuProcess=\(String(format: "%.1f", processCPUMilliseconds()))")
            fflush(stdout)
            for await request in requests {
                let (line, shouldQuit) = await driver.run(request.command)
                Session.reply(to: request.reply, line)
                if shouldQuit { break }
            }
            unlink(Session.commandPipe(directory))
            exit(0)
        } catch {
            fail("serve に失敗した: \(error)")
        }
    }
    while true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 3600)) }
default:
    fail(usage, code: 2)
}
