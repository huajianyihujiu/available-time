import SwiftUI
import AvailableTimeCore

enum Style {
    static let accent = Color(red: 0.31, green: 0.57, blue: 0.49)
    static let dim = Color.primary.opacity(0.075)
    static func time(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: date)
    }
}

struct ResourceView: View {
    @ObservedObject var model: AppModel
    let close: () -> Void
    let settings: () -> Void
    let preview: () -> Void
    let hovering: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "battery.75percent").foregroundStyle(Style.accent)
                    Text("余时").fontWeight(.medium)
                }
                Spacer()
                if model.isPreview { Text("预览").font(.caption).foregroundStyle(.secondary) }
                Button(action: settings) { Image(systemName: "slider.horizontal.3").frame(width: 24, height: 24) }
                    .buttonStyle(.plain).help("设置作息与提醒").accessibilityLabel("设置")
                Button(action: close) { Image(systemName: "xmark").frame(width: 22, height: 24) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("收起")
            }.font(.system(size: 14))

            VStack(alignment: .leading, spacing: 10) {
                Text(model.reason?.title ?? (model.day.isAvailable ? "今日剩余可用时间" : "现在是休息时段"))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                if model.day.isAvailable {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if model.day.minutesRemaining >= 60 {
                            Text("\(model.day.minutesRemaining / 60)").font(.system(size: 45, weight: .medium, design: .rounded))
                            Text("小时").font(.system(size: 13)).foregroundStyle(.secondary).padding(.trailing, 5)
                        }
                        Text(String(format: "%02d", model.day.minutesRemaining % 60)).font(.system(size: 45, weight: .medium, design: .rounded))
                        Text("分").font(.system(size: 13)).foregroundStyle(.secondary)
                    }.monospacedDigit().accessibilityElement(children: .ignore).accessibilityLabel(model.day.durationLabel)
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "moon").font(.system(size: 27, weight: .light)).foregroundStyle(Style.accent)
                        Text("休息").font(.system(size: 36, weight: .medium, design: .rounded))
                    }.padding(.vertical, 3)
                }
                Text(model.reason?.detail ?? (model.day.isAvailable ? "距 \(Style.time(model.day.end)) 入睡" : "下一段从 \(Style.time(model.day.nextStart)) 开始"))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 10), spacing: 6) {
                    ForEach(Array(model.day.blocks.enumerated()), id: \.offset) { _, block in
                        GeometryReader { g in
                            ZStack(alignment: .trailing) {
                                RoundedRectangle(cornerRadius: 3).fill(Style.dim)
                                Rectangle().fill(Style.accent)
                                    .frame(width: g.size.width * block.remainingFraction)
                            }.clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        .frame(height: 16)
                        .help("\(Style.time(block.start))—\(Style.time(block.end)) · \(block.remainingFraction > 0 ? "尚有余量" : "已过")")
                        .accessibilityLabel("\(Style.time(block.start)) 至 \(Style.time(block.end))，\(block.remainingFraction > 0 ? "尚有余量" : "已过")")
                    }
                }
                HStack {
                    Text("\(Style.time(model.day.start)) 起床")
                    Spacer()
                    Text("\(Style.time(model.day.end)) 入睡")
                }.font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }

            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(Style.accent).frame(width: 7, height: 7)
                Text("剩余")
                RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.13)).frame(width: 7, height: 7).padding(.leading, 7)
                Text("已过")
                Spacer()
                Text("每格 30 分钟")
            }.font(.system(size: 11)).foregroundStyle(.secondary)

            Divider().opacity(0.5)
            HStack {
                Text(model.reason != nil ? "轻提示 · 自动收起" : (model.day.isPreparing ? "睡前准备时段" : "时间在流逝，安排由你决定"))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("预览轻提示", action: preview)
                    Button(model.preferences.showTopLine ? "隐藏顶部进度线" : "显示顶部进度线") {
                        var p = model.preferences; p.showTopLine.toggle(); model.save(p)
                    }
                    Divider()
                    Button("退出余时") { NSApplication.shared.terminate(nil) }
                } label: { Image(systemName: "ellipsis").frame(width: 20) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("更多")
            }
        }
        .padding(24)
        .frame(width: 348)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .onHover(perform: hovering)
    }
}

struct PreferencesView: View {
    @ObservedObject var model: AppModel
    @State var draft: Preferences
    let done: () -> Void
    let preview: () -> Void

    private func timeBinding(_ key: WritableKeyPath<Preferences, Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: draft[keyPath: key] / 60, minute: draft[keyPath: key] % 60, second: 0, of: Date())!
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            draft[keyPath: key] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("作息与提醒").font(.system(size: 15, weight: .medium))
                Spacer()
                Button("返回", action: done).buttonStyle(.plain).foregroundStyle(.secondary)
            }.padding(20)
            Form {
                Section("每天的可用时间") {
                    DatePicker("起床", selection: timeBinding(\.wakeMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("入睡", selection: timeBinding(\.sleepMinutes), displayedComponents: .hourAndMinute)
                    if draft.wakeMinutes == draft.sleepMinutes {
                        Text("起床与入睡时间不能相同。").foregroundStyle(.red)
                    }
                    Picker("睡前准备", selection: $draft.preparationMinutes) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { Text("提前 \($0) 分钟").tag($0) }
                    }
                }
                Section("常驻显示") {
                    Toggle("屏幕顶部细进度线", isOn: $draft.showTopLine)
                    if draft.showTopLine {
                        Picker("线条粗细", selection: $draft.lineThickness) {
                            Text("纤细").tag(1.0); Text("标准").tag(2.0); Text("醒目").tag(3.0)
                        }
                    }
                    Text("从左向右消耗，右侧保留剩余时间。").font(.caption).foregroundStyle(.secondary)
                }
                Section("回到电脑时") {
                    Toggle("展开轻提示", isOn: $draft.returnReminder)
                    if draft.returnReminder {
                        Picker("离开多久后提醒", selection: $draft.awayMinutes) {
                            ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) 分钟").tag($0) }
                        }
                        Picker("两次返回提示至少间隔", selection: $draft.returnCooldownMinutes) {
                            ForEach([15, 30, 60, 120], id: \.self) { Text("\($0) 分钟").tag($0) }
                        }
                    }
                }
                Section("少量节点提醒") {
                    Toggle("剩余 3 小时", isOn: $draft.threeHourReminder)
                    Toggle("剩余 1 小时", isOn: $draft.oneHourReminder)
                    Toggle("进入睡前准备", isOn: $draft.preparationReminder)
                    Text("每个节点每天一次；休息、锁屏及离开期间不弹出。提示约 8 秒后收起，不抢键盘焦点。").font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Button("预览轻提示", action: preview)
                Spacer()
                Button("保存") { model.save(draft); done() }
                    .buttonStyle(.borderedProminent).tint(Style.accent).disabled(!draft.isValid)
                    .keyboardShortcut(.defaultAction)
            }.padding(18)
        }
        .frame(width: 380, height: 620)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
