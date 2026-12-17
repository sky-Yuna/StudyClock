import SwiftUI

enum StudyTab: String, CaseIterable { case today = "今日", plans = "计划", stats = "时长统计" }

private final class PanelState: ObservableObject {
    @Published var tab: StudyTab = .today
    @Published var appearance = false
    @Published var statsPeriod: Period = .week
    @Published var offset = 0
    @Published var weekOffset = 0
    @Published var monthOffset = 0
}

struct PanelView: View {
    @ObservedObject var store: StudyStore
    @StateObject private var ui = PanelState()
    @FocusState private var editing: String?
    var now: () -> Date = Date.init
    var initialTab: StudyTab = .today
    var initialPeriod: Period = .week
    private var ink: Color { store.data.lightText ? .white : Color(red:0.055,green:0.12,blue:0.105) }
    private var accent: Color { store.data.lightText ? .white : Color(red:0.10,green:0.29,blue:0.24) }
    private let sections = [
        ("上午", ["08:30–09:30","09:30–10:30","10:30–11:30"]),
        ("下午", ["13:00–14:00","14:00–15:00","15:00–16:00","16:00–17:00","17:00–17:30"]),
        ("晚上", ["19:00–20:00","20:00–21:00","21:00–22:00"])
    ]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let date = now()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("学习计时").font(.headline)
                    Spacer()
                    Button("外观") { ui.appearance.toggle() }.popover(isPresented:$ui.appearance) { settings }
                }
                timer(date)
                if let problem = store.problem { Text(problem).font(.system(size:13,weight:.medium)).foregroundStyle(.red) }
                Divider().overlay(ink.opacity(0.26))
                switch ui.tab {
                case .today: schedule(date)
                case .plans: plans(date)
                case .stats: statistics(date)
                }
                HStack(spacing:0) {
                    ForEach(StudyTab.allCases,id:\.self) { item in
                        Button {
                            editing = nil
                            ui.tab = item
                            ui.offset = 0
                            ui.weekOffset = 0
                            ui.monthOffset = 0
                        } label: {
                            Text(item.rawValue).font(.system(size:14,weight:ui.tab == item ? .semibold : .regular))
                                .frame(maxWidth:.infinity).padding(.vertical,8)
                                .overlay(alignment:.bottom) {
                                    if ui.tab == item { Capsule().fill(accent).frame(width:29,height:2) }
                                }.contentShape(Rectangle())
                        }
                    }
                }
            }
            .padding(.horizontal,21).padding(.vertical,16)
            .font(.system(size: 15, weight: .regular))
            .buttonStyle(.plain).foregroundStyle(ink)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                shape.fill(store.data.tint.value.opacity(store.data.opacity))
                    .overlay {
                        shape.fill(LinearGradient(colors: [.white.opacity(0.13), .clear, .black.opacity(0.17)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                            .opacity(min(1, store.data.opacity * 2))
                    }
                    .overlay { shape.strokeBorder(.white.opacity(store.data.opacity * 0.32), lineWidth: 1) }
            }
        }
        .onAppear { ui.tab = initialTab; ui.statsPeriod = initialPeriod }
    }
    private func timer(_ d: Date) -> some View {
        let live = store.data.runningFrom.map { max(0,d.timeIntervalSince($0)) } ?? 0
        let label = store.data.runningFrom != nil ? "暂停" : (store.data.sessionSeconds > 0 ? "继续" : "开始")
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(timeText(store.data.sessionSeconds + live,clock:true))
                    .font(.system(size:32,weight:.medium)).monospacedDigit().accessibilityLabel("本次计时")
                Spacer()
                if store.data.sessionSeconds > 0 || store.data.runningFrom != nil {
                    Button("结束本次") { store.finish(at:now()) }.font(.system(size:13,weight:.medium)).help("保存本次用时，准备下一次计时")
                }
                Button(label) { store.toggle(at:now()) }
                    .padding(.horizontal,12).padding(.vertical,5)
                    .overlay(RoundedRectangle(cornerRadius:7).stroke(accent.opacity(0.7)))
            }
            Text("今日累计  " + timeText(store.data.duration(in:Dates.day(d),now:d))).font(.system(size:15,weight:.regular)).monospacedDigit()
        }
    }
    private func schedule(_ date: Date) -> some View {
        let day = Dates.key(date)
        return VStack(alignment:.leading,spacing:5) {
            HStack { Text("今日时间表").font(.system(size:20,weight:.semibold)); Spacer();Text(Dates.short(date)) }
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(sections.indices,id:\.self) { i in
                        Text(sections[i].0).font(.system(size:15,weight:.semibold)).foregroundStyle(accent).padding(.top,5)
                        ForEach(sections[i].1,id:\.self) { slot in
                            HStack(alignment:.firstTextBaseline,spacing:10) {
                                Text(slot).font(.system(size:16,weight:.regular)).monospacedDigit().frame(width:111,alignment:.leading)
                                TextField("",text:Binding(get:{store.data.schedule[day]?[slot] ?? ""},set:{store.setSlot(day:day,slot:slot,text:$0)}),axis:.vertical)
                                    .textFieldStyle(.plain).font(.system(size:15,weight:.regular)).lineLimit(1...4)
                                    .focused($editing,equals:slot).accessibilityLabel(slot + " 计划")
                                    .padding(.vertical,3).overlay(alignment:.bottom) { Rectangle().fill(ink.opacity(0.29)).frame(height:1) }
                            }
                        }
                    }
                }.padding(.vertical,3)
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    private func browsingDate(_ period: Period,_ d: Date, offset: Int) -> Date {
        Dates.cal.date(byAdding:period == .week ? .weekOfYear : .month,value:offset,to:d)!
    }
    private func navigation(_ p: Period,_ date: Date, offset: Binding<Int>) -> some View {
        let interval = Dates.period(p,date)
        let month = Dates.key(date).prefix(7)
        let last = interval.end.addingTimeInterval(-1)
        return HStack(spacing:12) {
            Button { editing=nil; offset.wrappedValue -= 1 } label:{ Image(systemName:"chevron.left") }.accessibilityLabel("上一期")
            Text(p == .month ? String(month) : Dates.short(interval.start) + "–" + Dates.short(last)).font(.system(size:13,weight:.semibold).monospacedDigit())
            Button { editing=nil; offset.wrappedValue += 1 } label:{ Image(systemName:"chevron.right") }.accessibilityLabel("下一期")
        }
    }
    private func plans(_ today: Date) -> some View {
        let week = browsingDate(.week, today, offset: ui.weekOffset)
        let month = browsingDate(.month, today, offset: ui.monthOffset)
        return GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("本周计划").font(.system(size: 20, weight: .semibold))
                    Spacer()
                    navigation(.week, week, offset: $ui.weekOffset)
                }
                planList(.week, week)
                    .frame(height: max(65, proxy.size.height * 0.42))
                Divider().overlay(ink.opacity(0.25))
                HStack {
                    Text("本月计划").font(.system(size: 19, weight: .semibold))
                    Spacer()
                    navigation(.month, month, offset: $ui.monthOffset)
                }
                planList(.month, month)
            }
        }
    }
    private func planList(_ period: Period,_ date: Date) -> some View {
        let key = Dates.planKey(period,date)
        let list = store.data.plans[key] ?? []
        return ScrollViewReader { reader in
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    ForEach(list) { item in
                        HStack(alignment:.firstTextBaseline,spacing:7) {
                            Button {
                                store.edit { data in
                                    if let i = data.plans[key]?.firstIndex(where:{ $0.id == item.id }) { data.plans[key]![i].done.toggle() }
                                }
                            } label:{Image(systemName:item.done ? "checkmark.square.fill":"square")}.accessibilityLabel(item.done ? "恢复计划":"标为已完成")
                            TextField("填写计划",text:Binding(get:{store.data.plans[key]?.first(where:{$0.id == item.id})?.text ?? ""},set:{ text in
                                store.edit { data in
                                    if let i=data.plans[key]?.firstIndex(where:{$0.id == item.id}) { data.plans[key]![i].text=text }
                                }
                            }),axis:.vertical).font(.system(size:15,weight:.regular)).textFieldStyle(.plain).lineLimit(1...)
                                .focused($editing,equals:item.id.uuidString).opacity(item.done ? 0.84 : 1)
                        }.id(item.id)
                        .contextMenu { Button("删除这条计划") { store.edit { $0.plans[key]?.removeAll(where:{$0.id == item.id}) } } }
                    }
                    Button(period == .week ? "＋ 添加周计划" : "＋ 添加月计划") {
                        let newItem = PlanItem()
                        store.edit { $0.plans[key,default:[]].append(newItem) }
                        DispatchQueue.main.async { reader.scrollTo(newItem.id,anchor:.center); editing=newItem.id.uuidString }
                    }.foregroundStyle(accent).padding(.vertical,5)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func statistics(_ date: Date) -> some View {
        let d = browsingDate(ui.statsPeriod,date, offset: ui.offset)
        let range = Dates.period(ui.statsPeriod,d)
        let buckets = ui.statsPeriod == .month ? Dates.monthWeeks(d) : (0..<7).map {
            Dates.day(Dates.cal.date(byAdding:.day,value:$0,to:range.start)!)
        }
        let totals = buckets.map { store.data.duration(in:$0,now:date) }
        let ceiling = max(1,ceil((totals.max() ?? 0)/3600))
        return VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("时长统计").font(.title3.bold());Spacer()
                Picker("",selection:$ui.statsPeriod) {
                    Text("周").tag(Period.week);Text("月").tag(Period.month)
                }.labelsHidden().pickerStyle(.segmented).frame(width:104).onChange(of:ui.statsPeriod) { ui.offset=0 }
            }
            navigation(ui.statsPeriod,d, offset: $ui.offset)
            Text(ui.statsPeriod == .month ? "当月累计" : "当周累计").font(.callout)
            Text(timeText(store.data.duration(in:range,now:date))).font(.system(size:28,weight:.semibold))
            Text(ui.statsPeriod == .month ? "每周学习时长" : "每天学习时长").font(.headline)
            Text("时：分").font(.system(size:13,weight:.medium))
            GeometryReader { proxy in
                let graphHeight = min(170,max(40,proxy.size.height-56))
                HStack(alignment:.bottom,spacing:2) {
                    ForEach(buckets.indices,id:\.self) { i in
                        let v = totals[i], b = buckets[i]
                        let from = Dates.cal.component(.day,from:b.start)
                        let to = Dates.cal.component(.day,from:b.end.addingTimeInterval(-1))
                        VStack(spacing:4) {
                            Spacer(minLength:0)
                            Text(b.start > date ? "" : String(format:"%d:%02d",Int(v)/3600,(Int(v)/60)%60)).font(.system(size:13,weight:.semibold).monospacedDigit())
                            Rectangle().fill(accent).frame(width:17,height:CGFloat(v/3600/ceiling)*graphHeight)
                            Rectangle().fill(ink.opacity(0.4)).frame(height:1)
                            Text(ui.statsPeriod == .week ? ["一","二","三","四","五","六","日"][i] : "\(from)–\(to)").font(.system(size:13,weight:.medium))
                        }.frame(maxWidth:.infinity)
                        .accessibilityLabel("\(Dates.short(b.start))，\(timeText(v))")
                        .help(Dates.short(b.start) + "  " + timeText(v))
                    }
                }.frame(height:graphHeight+48)
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    private var settings: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("外观").font(.headline)
            Picker("背景颜色",selection:Binding(get:{store.data.tint},set:{v in store.edit{$0.tint=v}})) {
                ForEach(PanelColor.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }
            Text("背景透明度  \(Int(((1-store.data.opacity)*100).rounded()))%")
            Slider(value:Binding(get:{1-store.data.opacity},set:{v in store.edit{$0.opacity=1-v}}),in:0...1,step:0.01)
            Toggle("浅色文字",isOn:Binding(get:{store.data.lightText},set:{v in store.edit{$0.lightText=v}}))
            Divider()
            Button("退出桌面学习计时") { NSApp.terminate(nil) }
        }.padding(18).frame(width:245).foregroundStyle(.primary).buttonStyle(.automatic)
    }
}
