import SwiftUI

/// The panel while nothing is recorded: what it waits for and what it reads. Tabs full of zeros are not shown.
struct FirstRunView: View {
    let state: FirstRun

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Style.hero)
            Text(detail)
            Text("Everything stays on this Mac. Tokenglass keeps counts, project paths, session titles and tool names, not your conversations.")
                .font(.system(size: 13)).foregroundStyle(Style.soft)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        switch state {
        case .noFolder: "No Claude Code or Codex logs found"
        case .noUsage: "Waiting for your first message"
        }
    }

    private var detail: String {
        switch state {
        case .noFolder(let path): "Tokenglass looks in \(path) and ~/.codex. Use Claude Code or Codex on this Mac and your usage shows up here."
        case .noUsage(let path): "\(path) has no usage yet. Send a message in Claude Code or Codex and your numbers show up here, usually within 30 seconds."
        }
    }
}
