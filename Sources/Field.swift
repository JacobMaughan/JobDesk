import SwiftUI

struct LinesEditor: View {
    @Binding var lines: [Line]
    var body: some View {
        Section("Line items") {
            ForEach($lines) { $l in
                VStack(alignment: .leading) {
                    TextField("Description", text: $l.desc)
                    HStack {
                        TextField("Qty", value: $l.qty, format: .number).keyboardType(.decimalPad).frame(width: 60)
                        Text("×")
                        TextField("Price", value: $l.price, format: .number).keyboardType(.decimalPad)
                        Spacer(); Text(money(l.total)).foregroundColor(.secondary)
                    }
                }
            }.onDelete { lines.remove(atOffsets: $0) }
            Button("Add line") { lines.append(Line()) }
        }
    }
}

@MainActor func makePDF(_ inv: Invoice, biz: Business, client: Client?, title: String, dueLabel: String) -> URL? {
    let page = InvoicePage(inv: inv, biz: biz, client: client, docTitle: title, dueLabel: dueLabel).frame(width: 612).background(Color.white)
    let r = ImageRenderer(content: page)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(inv.number).pdf")
    r.render { size, draw in
        var box = CGRect(origin: .zero, size: size)
        guard let c = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF()
    }
    return url
}

struct ClientPicker: View {
    @EnvironmentObject var s: Store
    @Binding var id: UUID?
    var body: some View {
        Picker("Customer", selection: $id) {
            Text("None").tag(UUID?.none)
            ForEach(s.clients) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }
}

// MARK: Schedule & jobs
struct ScheduleView: View {
    @EnvironmentObject var s: Store
    @State private var day = Date()
    @State private var tech = "All"
    var shown: [Job] { s.jobs.filter { tech == "All" || $0.tech == tech }.sorted { $0.start < $1.start } }

    func row(_ j: Job) -> some View {
        Group {
            if let i = s.jobs.firstIndex(where: { $0.id == j.id }) {
                NavigationLink { JobDetail(j: $s.jobs[i]) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(j.title.isEmpty ? "New job" : j.title).bold()
                            Text("\(j.start.formatted(date: .abbreviated, time: .shortened)) · \(s.client(j.clientID)?.name ?? "No customer")")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(j.tech.isEmpty ? "Unassigned" : j.tech).font(.caption)
                            Text(j.status.rawValue).font(.caption2).foregroundColor(j.status == .done ? .green : .orange)
                        }
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { DatePicker("Day", selection: $day, displayedComponents: .date).datePickerStyle(.graphical) }
                Section {
                    Picker("Crew member", selection: $tech) {
                        Text("All").tag("All")
                        ForEach(s.crew) { Text($0.name).tag($0.name) }
                    }
                }
                Section(day.formatted(date: .complete, time: .omitted)) {
                    ForEach(shown.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }) { row($0) }
                }
                Section("Upcoming") {
                    let cutoff = Calendar.current.startOfDay(for: day).addingTimeInterval(86400)
                    ForEach(Array(shown.filter { $0.start >= cutoff && $0.status != .done }.prefix(20))) { row($0) }
                }
            }
            .navigationTitle("Schedule")
            .toolbar {
                Button { var j = Job(); j.start = day; j.taxRate = s.biz.taxRate; s.jobs.append(j) } label: { Image(systemName: "plus") }
            }
        }
    }
}

struct JobDetail: View {
    @EnvironmentObject var s: Store
    @Binding var j: Job
    @State private var msg: String?
    var body: some View {
        Form {
            Section("Job") {
                TextField("Title", text: $j.title)
                ClientPicker(id: $j.clientID)
                DatePicker("Starts", selection: $j.start)
                Stepper("Duration: \(j.hours.formatted()) h", value: $j.hours, in: 0.5...24, step: 0.5)
                Picker("Assigned to", selection: $j.tech) {
                    Text("Unassigned").tag("")
                    ForEach(s.crew) { Text($0.name).tag($0.name) }
                }
                Picker("Status", selection: $j.status) { ForEach(JStatus.allCases, id: \.self) { Text($0.rawValue) } }
                Picker("Repeat", selection: $j.repeatEvery) { ForEach(Repeat.allCases, id: \.self) { Text($0.rawValue) } }
            }
            LinesEditor(lines: $j.lines)
            Section("Notes") { TextEditor(text: $j.notes).frame(minHeight: 100) }
            Section {
                Button("Mark complete") { s.completeJob(j.id); msg = j.repeatEvery == .none ? "Job complete." : "Job complete. Next visit scheduled." }
                    .disabled(j.status == .done)
                Button("Create invoice") {
                    msg = s.invoiceJob(j.id).map { "Created \($0.number). Find it in Invoices." } ?? "Already invoiced, or the job has no line items."
                }.disabled(j.invoiced)
            }
        }
        .navigationTitle(j.title)
        .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) { Button("OK") {} }
    }
}

// MARK: Estimates
struct EstimatesView: View {
    @EnvironmentObject var s: Store
    var body: some View {
        NavigationStack {
            List {
                ForEach($s.estimates) { $e in
                    NavigationLink { EstimateDetail(e: $e) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(e.number) \(e.title)").bold()
                                Text(s.client(e.clientID)?.name ?? "No customer").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) { Text(money(e.total)); Text(e.status.rawValue).font(.caption2).foregroundColor(.orange) }
                        }
                    }
                }.onDelete { s.estimates.remove(atOffsets: $0) }
            }
            .navigationTitle("Estimates")
            .toolbar { Button { _ = s.newEstimate() } label: { Image(systemName: "plus") } }
        }
    }
}

struct EstimateDetail: View {
    @EnvironmentObject var s: Store
    @Binding var e: Estimate
    @State private var pdf: URL?
    @State private var msg: String?
    var body: some View {
        Form {
            Section {
                TextField("Title (e.g. Spring cleanup)", text: $e.title)
                ClientPicker(id: $e.clientID)
                Picker("Status", selection: $e.status) { ForEach(EStatus.allCases, id: \.self) { Text($0.rawValue) } }
                DatePicker("Valid until", selection: $e.validUntil, displayedComponents: .date)
            }
            LinesEditor(lines: $e.lines)
            Section {
                NumField(label: "Tax %", value: $e.taxRate)
                LabeledContent("Total", value: money(e.total)).bold()
            }
            Section("Notes") { TextField("Terms, scope…", text: $e.notes, axis: .vertical) }
            Section {
                Button(e.converted ? "Converted to job" : "Approve and schedule job") {
                    s.convert(e.id); msg = "Job added to the schedule for tomorrow. Set the exact time and crew there."
                }.disabled(e.converted)
                Button("Generate PDF") {
                    let inv = Invoice(number: e.number, clientID: e.clientID, date: e.date, due: e.validUntil, lines: e.lines, taxRate: e.taxRate, notes: e.notes)
                    pdf = makePDF(inv, biz: s.biz, client: s.client(e.clientID), title: "ESTIMATE", dueLabel: "Valid until")
                }
                if let pdf { ShareLink(item: pdf) { Label("Share \(e.number).pdf", systemImage: "square.and.arrow.up") } }
            }
        }
        .navigationTitle(e.number)
        .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) { Button("OK") {} }
    }
}

// MARK: More
enum MoreSheet: String, Identifiable { case projects, receipts, clients, crew, business; var id: String { rawValue } }

struct MoreView: View {
    @State private var sheet: MoreSheet?
    var body: some View {
        NavigationStack {
            List {
                Button { sheet = .clients } label: { Label("Customers", systemImage: "person.2") }
                Button { sheet = .projects } label: { Label("Projects", systemImage: "folder") }
                Button { sheet = .receipts } label: { Label("Receipts", systemImage: "receipt") }
                Button { sheet = .crew } label: { Label("Crew", systemImage: "person.badge.key") }
                Button { sheet = .business } label: { Label("Business settings", systemImage: "gearshape") }
            }
            .navigationTitle("More")
            .sheet(item: $sheet) { sh in
                switch sh {
                case .clients: ClientsView()
                case .projects: ProjectsView()
                case .receipts: ReceiptsView()
                case .crew: CrewView()
                case .business: BizView()
                }
            }
        }
    }
}

struct CrewView: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach($s.crew) { $t in TextField("Name", text: $t.name) }.onDelete { s.crew.remove(atOffsets: $0) }
                Button("Add crew member") { s.crew.append(Tech()) }
            }
            .navigationTitle("Crew").toolbar { Button("Done") { dismiss() } }
        }
    }
}
