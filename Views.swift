import SwiftUI
import PhotosUI

struct NumField: View {
    let label: String
    @Binding var value: Double
    var body: some View {
        HStack { Text(label); Spacer(); TextField("0", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120) }
    }
}

// MARK: Dashboard
struct Dashboard: View {
    @EnvironmentObject var s: Store
    @State private var showBiz = false
    var body: some View {
        NavigationStack {
            List {
                Section("Money") {
                    LabeledContent("Outstanding", value: money(s.outstanding))
                    LabeledContent("Paid", value: money(s.paid))
                    LabeledContent("Unbilled work", value: money(s.unbilled))
                }
                Section("Today's jobs") {
                    ForEach(s.jobs.filter { Calendar.current.isDateInToday($0.start) && $0.status != .done }.sorted { $0.start < $1.start }) { j in
                        HStack { Text(j.start.formatted(date: .omitted, time: .shortened)).foregroundColor(.secondary); Text(j.title); Spacer(); Text(j.tech).font(.caption) }
                    }
                }
                Section("Active projects") {
                    ForEach(s.projects.filter { $0.status == .active }) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).bold()
                            ProgressView(value: min(s.spent(p.id) / max(s.budget(p), 1), 1))
                            Text("\(money(s.spent(p.id))) spent of \(money(s.budget(p))) budget").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("JobDesk")
            .toolbar { Button { showBiz = true } label: { Image(systemName: "gearshape") } }
            .sheet(isPresented: $showBiz) { BizView() }
        }
    }
}

struct BizView: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField("Business name", text: $s.biz.name)
                TextField("Address", text: $s.biz.address, axis: .vertical)
                TextField("Email", text: $s.biz.email).keyboardType(.emailAddress)
                NumField(label: "Default tax %", value: $s.biz.taxRate)
                Stepper("Payment terms: \(s.biz.terms) days", value: $s.biz.terms, in: 0...90)
            }
            .navigationTitle("Business").toolbar { Button("Done") { dismiss() } }
        }
    }
}

// MARK: Clients (CMS)
struct ClientsView: View {
    @EnvironmentObject var s: Store
    var body: some View {
        NavigationStack {
            List {
                ForEach($s.clients) { $c in
                    NavigationLink { ClientForm(c: $c) } label: {
                        VStack(alignment: .leading) { Text(c.name.isEmpty ? "New client" : c.name).bold(); Text(c.email).font(.caption).foregroundColor(.secondary) }
                    }
                }.onDelete { s.clients.remove(atOffsets: $0) }
            }
            .navigationTitle("Clients")
            .toolbar { Button { s.clients.append(Client()) } label: { Image(systemName: "plus") } }
        }
    }
}
struct ClientForm: View {
    @EnvironmentObject var s: Store
    @Binding var c: Client
    var body: some View {
        Form {
            TextField("Name", text: $c.name)
            TextField("Email", text: $c.email).keyboardType(.emailAddress)
            TextField("Phone", text: $c.phone).keyboardType(.phonePad)
            TextField("Address", text: $c.address, axis: .vertical)
            Section("Notes") { TextEditor(text: $c.notes).frame(minHeight: 120) }
            Section("History") {
                LabeledContent("Jobs", value: "\(s.jobs.filter { $0.clientID == c.id }.count)")
                LabeledContent("Estimates", value: "\(s.estimates.filter { $0.clientID == c.id }.count)")
                LabeledContent("Invoiced", value: money(s.invoices.filter { $0.clientID == c.id }.reduce(0) { $0 + $1.total }))
                LabeledContent("Balance due", value: money(s.invoices.filter { $0.clientID == c.id && $0.status != .draft }.reduce(0) { $0 + max($1.balance, 0) }))
            }
        }.navigationTitle(c.name)
    }
}

// MARK: Projects
struct ProjectsView: View {
    @EnvironmentObject var s: Store
    var body: some View {
        NavigationStack {
            List {
                ForEach($s.projects) { $p in
                    NavigationLink { ProjectDetail(p: $p) } label: {
                        VStack(alignment: .leading) {
                            Text(p.name.isEmpty ? "New project" : p.name).bold()
                            Text("\(p.status.rawValue) · \(s.client(p.clientID)?.name ?? "No client")").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }.onDelete { s.projects.remove(atOffsets: $0) }
            }
            .navigationTitle("Projects")
            .toolbar { Button { s.projects.append(Project()) } label: { Image(systemName: "plus") } }
        }
    }
}

struct ProjectDetail: View {
    @EnvironmentObject var s: Store
    @Binding var p: Project
    @State private var msg: String?
    var body: some View {
        Form {
            Section("Project") {
                TextField("Name", text: $p.name)
                Picker("Client", selection: $p.clientID) {
                    Text("None").tag(UUID?.none)
                    ForEach(s.clients) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Picker("Status", selection: $p.status) { ForEach(PStatus.allCases, id: \.self) { Text($0.rawValue) } }
                NumField(label: "Budget", value: $p.budget)
                NumField(label: "Hourly rate", value: $p.rate)
            }
            Section("Budget") {
                LabeledContent("Adjusted budget", value: money(s.budget(p)))
                LabeledContent("Receipts spent", value: money(s.spent(p.id)))
                LabeledContent("Remaining", value: money(s.budget(p) - s.spent(p.id)))
            }
            Section("Tasks") {
                ForEach($p.tasks) { $t in
                    HStack {
                        Button { t.done.toggle() } label: { Image(systemName: t.done ? "checkmark.circle.fill" : "circle") }.buttonStyle(.plain)
                        TextField("Task", text: $t.title)
                        TextField("hrs", value: $t.hours, format: .number).keyboardType(.decimalPad).frame(width: 50)
                    }
                }.onDelete { p.tasks.remove(atOffsets: $0) }
                Button("Add task") { p.tasks.append(TaskItem()) }
            }
            Section("Cost adjustments (change orders)") {
                ForEach($s.adjustments) { $a in
                    if a.projectID == p.id {
                        VStack(alignment: .leading) {
                            TextField("Description", text: $a.title)
                            HStack {
                                TextField("Amount (+/-)", value: $a.amount, format: .number).keyboardType(.numbersAndPunctuation)
                                Toggle("Approved", isOn: $a.approved).labelsHidden()
                                Text(a.approved ? "Approved" : "Pending").font(.caption)
                            }
                        }
                    }
                }
                Button("Add adjustment") { s.adjustments.append(Adjustment(projectID: p.id)) }
            }
            Section("Notes") { TextEditor(text: $p.notes).frame(minHeight: 120) }
            Section {
                Button("Create invoice from unbilled work") {
                    msg = s.makeInvoice(for: p.id).map { "Created \($0.number). Find it in Invoices." } ?? "Nothing unbilled: log hours, billable receipts or approved adjustments."
                }
            }
        }
        .navigationTitle(p.name)
        .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) { Button("OK") {} }
    }
}

// MARK: Receipts
struct ReceiptsView: View {
    @EnvironmentObject var s: Store
    @State private var editing: Receipt?
    @State private var scanning = false
    @State private var item: PhotosPickerItem?
    var body: some View {
        NavigationStack {
            List {
                ForEach(s.receipts.sorted { $0.date > $1.date }) { r in
                    Button { editing = r } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(r.vendor.isEmpty ? "Receipt" : r.vendor).bold()
                                Text("\(r.category) · \(s.project(r.projectID)?.name ?? "No project") · \(r.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(money(r.amount))
                                if r.invoiced { Text("Invoiced").font(.caption2).foregroundColor(.green) }
                            }
                        }
                    }.foregroundColor(.primary)
                    .swipeActions { Button("Delete", role: .destructive) { s.receipts.removeAll { $0.id == r.id } } }
                }
            }
            .navigationTitle("Receipts")
            .toolbar {
                ToolbarItemGroup {
                    ShareLink(item: s.csv()) { Image(systemName: "square.and.arrow.up") }
                    Button { scanning = true } label: { Image(systemName: "camera") }
                    PhotosPicker(selection: $item, matching: .images) { Image(systemName: "photo") }
                    Button { editing = Receipt() } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $editing) { r in
                ReceiptEditor(draft: r) { saved in
                    if let i = s.receipts.firstIndex(where: { $0.id == saved.id }) { s.receipts[i] = saved } else { s.receipts.append(saved) }
                }
            }
            .fullScreenCover(isPresented: $scanning) { Scanner { process($0) }.ignoresSafeArea() }
            .onChange(of: item) { _ in
                Task {
                    if let d = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: d) { process(img) }
                    item = nil
                }
            }
        }
    }
    func process(_ img: UIImage) {
        let file = s.saveImage(img)
        recognizeReceipt(img) { vendor, total, date in
            editing = Receipt(vendor: vendor, amount: total ?? 0, date: date ?? Date(), imageFile: file)
        }
    }
}

struct ReceiptEditor: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State var draft: Receipt
    var onSave: (Receipt) -> Void
    var body: some View {
        NavigationStack {
            Form {
                if let img = s.image(draft.imageFile) { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 220) }
                TextField("Vendor", text: $draft.vendor)
                NumField(label: "Amount", value: $draft.amount)
                DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                Picker("Category", selection: $draft.category) { ForEach(categories, id: \.self) { Text($0) } }
                Picker("Project", selection: $draft.projectID) {
                    Text("None").tag(UUID?.none)
                    ForEach(s.projects) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Toggle("Bill to client", isOn: $draft.billable)
                if draft.billable { NumField(label: "Markup %", value: $draft.markup) }
                TextField("Note", text: $draft.note, axis: .vertical)
            }
            .navigationTitle("Receipt")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(draft); dismiss() } }
            }
        }
    }
}

// MARK: Invoices
struct InvoicesView: View {
    @EnvironmentObject var s: Store
    var body: some View {
        NavigationStack {
            List {
                ForEach($s.invoices) { $inv in
                    NavigationLink { InvoiceDetail(inv: $inv) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(inv.number).bold()
                                Text(s.client(inv.clientID)?.name ?? s.project(inv.projectID)?.name ?? "").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) { Text(money(inv.total)); Text(inv.status.rawValue).font(.caption2).foregroundColor(inv.status == .paid ? .green : .orange) }
                        }
                    }
                }.onDelete { s.invoices.remove(atOffsets: $0) }
            }
            .navigationTitle("Invoices")
            .overlay { if s.invoices.isEmpty { Text("Create invoices from a project's detail page.").foregroundColor(.secondary).padding() } }
        }
    }
}

struct InvoiceDetail: View {
    @EnvironmentObject var s: Store
    @Binding var inv: Invoice
    @State private var pdf: URL?
    var body: some View {
        Form {
            Section {
                Picker("Status", selection: $inv.status) { ForEach(IStatus.allCases, id: \.self) { Text($0.rawValue) } }
                DatePicker("Date", selection: $inv.date, displayedComponents: .date)
                DatePicker("Due", selection: $inv.due, displayedComponents: .date)
            }
            Section("Line items") {
                ForEach($inv.lines) { $l in
                    VStack(alignment: .leading) {
                        TextField("Description", text: $l.desc)
                        HStack {
                            TextField("Qty", value: $l.qty, format: .number).keyboardType(.decimalPad).frame(width: 60)
                            Text("×")
                            TextField("Price", value: $l.price, format: .number).keyboardType(.decimalPad)
                            Spacer(); Text(money(l.total)).foregroundColor(.secondary)
                        }
                    }
                }.onDelete { inv.lines.remove(atOffsets: $0) }
                Button("Add line") { inv.lines.append(Line()) }
            }
            Section {
                NumField(label: "Tax %", value: $inv.taxRate)
                LabeledContent("Subtotal", value: money(inv.subtotal))
                LabeledContent("Tax", value: money(inv.tax))
                LabeledContent("Total", value: money(inv.total)).bold()
            }
            Section("Payments") {
                ForEach($inv.payments) { $p in
                    HStack {
                        Text(p.date.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                        Spacer()
                        TextField("Amount", value: $p.amount, format: .number).keyboardType(.decimalPad).frame(width: 90)
                        TextField("Method", text: $p.method).frame(width: 80)
                    }
                }.onDelete { inv.payments.remove(atOffsets: $0) }
                LabeledContent("Balance due", value: money(inv.balance)).bold()
                Button("Record payment of full balance") {
                    inv.payments.append(Payment(amount: inv.balance, method: "Card/Check/Cash"))
                    if inv.balance <= 0.005 { inv.status = .paid }
                }.disabled(inv.balance <= 0.005)
            }
            Section("Notes") { TextField("Payment details, thank-you…", text: $inv.notes, axis: .vertical) }
            Section {
                Button("Generate PDF") { pdf = renderPDF() }
                if let pdf { ShareLink(item: pdf) { Label("Share \(inv.number).pdf", systemImage: "square.and.arrow.up") } }
            }
        }
        .navigationTitle(inv.number)
    }

    @MainActor func renderPDF() -> URL? {
        let page = InvoicePage(inv: inv, biz: s.biz, client: s.client(inv.clientID)).frame(width: 612).background(Color.white)
        let r = ImageRenderer(content: page)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(inv.number).pdf")
        r.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let c = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF()
        }
        return url
    }
}

struct InvoicePage: View {
    let inv: Invoice, biz: Business, client: Client?
    var docTitle = "INVOICE"
    var dueLabel = "Due"
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading) { Text(biz.name).font(.title2.bold()); Text(biz.address); Text(biz.email) }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(docTitle).font(.title.bold())
                    Text(inv.number)
                    Text("Date: " + inv.date.formatted(date: .abbreviated, time: .omitted))
                    Text(dueLabel + ": " + inv.due.formatted(date: .abbreviated, time: .omitted))
                }
            }
            if let c = client { VStack(alignment: .leading) { Text("Bill to").font(.caption); Text(c.name).bold(); Text(c.address); Text(c.email) } }
            Divider()
            ForEach(inv.lines) { l in
                HStack { Text(l.desc); Spacer(); Text("\(l.qty.formatted()) × \(money(l.price))"); Text(money(l.total)).frame(width: 90, alignment: .trailing) }
                    .font(.system(size: 12))
            }
            Divider()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Subtotal: " + money(inv.subtotal))
                if inv.taxRate > 0 { Text("Tax (\(inv.taxRate.formatted())%): " + money(inv.tax)) }
                Text("Total: " + money(inv.total)).font(.title3.bold())
                if inv.paidAmount > 0 { Text("Paid: " + money(inv.paidAmount)); Text("Balance due: " + money(inv.balance)).bold() }
            }.frame(maxWidth: .infinity, alignment: .trailing)
            if !inv.notes.isEmpty { Text(inv.notes).font(.footnote) }
        }
        .padding(36).foregroundColor(.black).environment(\.colorScheme, .light)
    }
}
