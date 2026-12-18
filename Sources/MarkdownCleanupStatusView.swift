import SwiftUI

enum MarkdownCleanupStatus {
    case checking(checked: Int, total: Int, seconds: Int?)
    case saving(total: Int)
    case finished(checked: Int, changed: Int)
    case failed(String)
}

struct MarkdownCleanupStatusView: View {
    let status: MarkdownCleanupStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch status {
        case .checking(let checked, let total, let seconds):
            progress(value: checked, total: total, label: "整理中 \(checked)/\(total)", detail: estimate(seconds))
        case .saving(let total):
            progress(value: total, total: total, label: "正在保存", detail: "即将完成")
        case .finished(let checked, let changed):
            Label(changed > 0 ? "已整理 \(changed) 篇，共检查 \(checked) 篇" : "已检查 \(checked) 篇，无需整理",
                  systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(Color.inkAccent)
                .accessibilityIdentifier("cleanup-result")
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .accessibilityIdentifier("cleanup-error")
        }
    }

    private func progress(value: Int, total: Int, label: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(label).monospacedDigit()
                Spacer(minLength: 0)
                Text(detail).monospacedDigit()
            }
            .foregroundStyle(.secondary)
            ProgressView(value: Double(value), total: Double(total))
                .tint(Color.inkAccent)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: value)
                .accessibilityLabel(label)
                .accessibilityValue(detail)
                .accessibilityIdentifier("cleanup-progress")
        }
        .font(.caption)
    }

    private func estimate(_ seconds: Int?) -> String {
        guard let seconds else { return "估算时间中…" }
        if seconds < 60 { return "预计 \(seconds) 秒" }
        return "预计 \((seconds + 59) / 60) 分钟"
    }
}
