import SwiftUI

struct WorkspaceNavigation: View {
    @Environment(\.colorScheme) private var colorScheme
    let groups: [NoteGroup]
    let selectedGroupID: UUID?
    @Binding var groupsExpanded: Bool
    let canEditGroups: Bool
    let onSelect: (UUID?) -> Void
    let onEdit: (NoteGroup?) -> Void
    let onExport: (NoteGroup) -> Void
    let canExport: (NoteGroup) -> Bool

    private var customGroups: [NoteGroup] { groups.filter { $0.id != InspirationTimeline.groupID } }
    private var selectionColor: Color { colorScheme == .dark ? .mint : .inkAccent }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 2) {
                navigationButton("全部文档", icon: "doc.text", selected: selectedGroupID == nil) {
                    onSelect(nil)
                }
                .accessibilityIdentifier("all-documents")
                navigationButton("灵感", icon: "sparkle", selected: selectedGroupID == InspirationTimeline.groupID) {
                    onSelect(InspirationTimeline.groupID)
                }
                .accessibilityIdentifier("inspiration-group")
                .contextMenu {
                    if let group = groups.first(where: { $0.id == InspirationTimeline.groupID }) {
                        Button("导出灵感 Markdown（ZIP）") { onExport(group) }
                            .disabled(!canExport(group))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Button { groupsExpanded.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: groupsExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .frame(width: 10)
                            Text("分组").font(.caption)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(groupsExpanded ? "收起分组" : "展开分组")
                    .accessibilityIdentifier("toggle-groups")
                    Button { onEdit(nil) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("新建分组")
                    .accessibilityIdentifier("new-group")
                    .help("新建分组")
                    .disabled(!canEditGroups)
                }
                .padding(.leading, 8)
                .padding(.trailing, 2)
                .buttonStyle(.plain)
                if groupsExpanded {
                    if customGroups.isEmpty {
                        Text(canEditGroups ? "用 + 创建分组" : "暂无分组")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(customGroups) { item in
                                navigationButton(item.name, icon: "folder", selected: selectedGroupID == item.id) {
                                    onSelect(item.id)
                                }
                                .accessibilityIdentifier("group-\(item.id)")
                                .contextMenu {
                                    Button("编辑分组") { onEdit(item) }
                                        .disabled(!canEditGroups)
                                    Button("导出分组 Markdown（ZIP）") { onExport(item) }
                                        .disabled(!canExport(item))
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func navigationButton(_ title: String, icon: String, selected: Bool,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 16)
                    .foregroundStyle(selected ? selectionColor : Color.secondary)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .padding(.horizontal, 10)
            .foregroundStyle(selected ? selectionColor : Color.primary)
            .background(selected ? selectionColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }
}
