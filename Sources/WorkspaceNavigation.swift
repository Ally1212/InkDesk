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
    var zoom: Double = 1

    private var scale: WorkspaceScale { WorkspaceScale(zoom: zoom) }
    private var customGroups: [NoteGroup] { groups.filter { $0.id != InspirationTimeline.groupID } }
    private var selectionColor: Color { colorScheme == .dark ? .mint : .inkAccent }

    var body: some View {
        VStack(alignment: .leading, spacing: scale.points(20)) {
            VStack(spacing: scale.points(2)) {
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
            VStack(alignment: .leading, spacing: scale.points(4)) {
                HStack(spacing: scale.points(4)) {
                    Button { groupsExpanded.toggle() } label: {
                        HStack(spacing: scale.points(6)) {
                            Image(systemName: groupsExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: max(9, scale.points(9)), weight: .semibold))
                                .frame(width: scale.points(10))
                            Text("分组").font(.system(size: scale.points(11)))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.secondary)
                        .frame(minHeight: scale.controlSize)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(groupsExpanded ? "收起分组" : "展开分组")
                    .accessibilityIdentifier("toggle-groups")
                    Button { onEdit(nil) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: scale.points(12)))
                            .frame(width: scale.controlSize, height: scale.controlSize)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("新建分组")
                    .accessibilityIdentifier("new-group")
                    .help("新建分组")
                    .disabled(!canEditGroups)
                }
                .padding(.leading, scale.points(8))
                .padding(.trailing, scale.points(2))
                .buttonStyle(.plain)
                if groupsExpanded {
                    if customGroups.isEmpty {
                        Text(canEditGroups ? "用 + 创建分组" : "暂无分组")
                            .font(.system(size: scale.points(11)))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, scale.points(10))
                            .padding(.vertical, scale.points(6))
                    } else {
                        VStack(spacing: scale.points(2)) {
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
            HStack(spacing: scale.points(8)) {
                Image(systemName: icon)
                    .font(.system(size: scale.points(13)))
                    .frame(width: scale.points(16))
                    .foregroundStyle(selected ? selectionColor : Color.secondary)
                Text(title)
                    .font(.system(size: scale.points(13), weight: selected ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: scale.rowHeight, alignment: .leading)
            .padding(.horizontal, scale.points(10))
            .foregroundStyle(selected ? selectionColor : Color.primary)
            .background(selected ? selectionColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: scale.points(6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }
}
