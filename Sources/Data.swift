import SwiftUI
import Combine
import Vision

func money(_ v: Double) -> String { v.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD")) }

enum PStatus: String, Codable, CaseIterable { case planning = "Planning", active = "Active", done = "Done" }
enum IStatus: String, Codable, CaseIterable { case draft = "Draft", sent = "Sent", paid = "Paid" }
let categories = ["Materials", "Travel", "Meals", "Software", "Subcontractor", "Other"]

struct Client: Identifiable, Codable {
    var id = UUID(); var name = ""; var email = ""; var phone = ""; var address = ""; var notes = ""
}
struct TaskItem: Identifiable, Codable {
    var id = UUID(); var title = ""; var done = false; var hours = 0.0; var billed = false
}
struct Project: Identifiable, Codable {
    var id = UUID(); var name = ""; var clientID: UUID?; var status = PStatus.active
    var budget = 0.0; var rate = 0.0; var notes = ""; var tasks: [TaskItem] = []
}
struct Receipt: Identifiable, Codable {
    var id = UUID(); var vendor = ""; var amount = 0.0; var date = Date(); var category = "Other"
    var projectID: UUID?; var billable = true; var markup = 0.0; var note = ""
    var imageFile: String?; var invoiced = false
}
struct Adjustment: Identifiable, Codable {
    var id = UUID(); var projectID: UUID; var title = ""; var amount = 0.0
    var approved = false; var invoiced = false
}
struct Line: Identifiable, Codable {
    var id = UUID(); var desc = ""; var qty = 1.0; var price = 0.0
    var total: Double { qty * price }
}
struct Invoice: Identifiable, Codable {
    var id = UUID(); var number = ""; var projectID: UUID?; var clientID: UUID?
    var date = Date(); var due = Date().addingTimeInterval(14 * 86400)
    var lines: [Line] = []; var taxRate = 0.0; var status = IStatus.draft; var notes = ""
    var payments: [Payment] = []
    var paidAmount: Double { payments.reduce(0) { $0 + $1.amount } }
    var balance: Double { total - paidAmount }
    var subtotal: Double { lines.reduce(0) { $0 + $1.total } }
    var tax: Double { subtotal * taxRate / 100 }
    var total: Double { subtotal + tax }
}
struct Business: Codable {
    var name = "My Business"; var address = ""; var email = ""; var taxRate = 0.0; var nextInvoice = 1001; var nextEstimate = 2001; var terms = 14
}

struct Payment: Identifiable, Codable {
    var id = UUID(); var amount = 0.0; var date = Date(); var method = "Card"
}
struct Tech: Identifiable, Codable { var id = UUID(); var name = "" }
enum EStatus: String, Codable, CaseIterable { case draft = "Draft", sent = "Sent", approved = "Approved", declined = "Declined" }
enum JStatus: String, Codable, CaseIterable { case scheduled = "Scheduled", inProgress = "In progress", done = "Done" }
enum Repeat: String, Codable, CaseIterable {
    case none = "Does not repeat", weekly = "Weekly", biweekly = "Every 2 weeks", monthly = "Monthly"
    var step: (Calendar.Component, Int)? {
        switch self { case .none: return nil; case .weekly: return (.day, 7); case .biweekly: return (.day, 14); case .monthly: return (.month, 1) }
    }
}
struct Estimate: Identifiable, Codable {
    var id = UUID(); var number = ""; var title = ""; var clientID: UUID?; var date = Date()
    var validUntil = Date().addingTimeInterval(30 * 86400); var lines: [Line] = []; var taxRate = 0.0
    var status = EStatus.draft; var notes = ""; var converted = false
    var subtotal: Double { lines.reduce(0) { $0 + $1.total } }
    var total: Double { subtotal * (1 + taxRate / 100) }
}
struct Job: Identifiable, Codable {
    var id = UUID(); var title = ""; var clientID: UUID?; var estimateID: UUID?
    var start = Date(); var hours = 1.0; var tech = ""; var status = JStatus.scheduled
    var repeatEvery = Repeat.none; var lines: [Line] = []; var taxRate = 0.0; var notes = ""
    var invoiced = false; var spawned = false
}

final class Store: ObservableObject {
    @Published var clients: [Client] = []
    @Published var projects: [Project] = []
    @Published var receipts: [Receipt] = []
    @Published var adjustments: [Adjustment] = []
    @Published var invoices: [Invoice] = []
    @Published var estimates: [Estimate] = []
    @Published var jobs: [Job] = []
    @Published var crew: [Tech] = []
    @Published var biz = Business()
    private var bag = Set<AnyCancellable>()

    struct Blob: Codable {
        var clients: [Client]; var projects: [Project]; var receipts: [Receipt]
        var adjustments: [Adjustment]; var invoices: [Invoice]; var biz: Business
        var estimates: [Estimate]; var jobs: [Job]; var crew: [Tech]
    }
    static var dir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    var file: URL { Store.dir.appendingPathComponent("jobdesk.json") }

    init() {
        if let d = try? Data(contentsOf: file), let b = try? JSONDecoder().decode(Blob.self, from: d) {
            clients = b.clients; projects = b.projects; receipts = b.receipts
            adjustments = b.adjustments; invoices = b.invoices; biz = b.biz
            estimates = b.estimates; jobs = b.jobs; crew = b.crew
        }
        objectWillChange.debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.save() }.store(in: &bag)
    }
    func save() {
        let b = Blob(clients: clients, projects: projects, receipts: receipts, adjustments: adjustments, invoices: invoices, biz: biz, estimates: estimates, jobs: jobs, crew: crew)
        try? JSONEncoder().encode(b).write(to: file)
    }

    // Images
    func saveImage(_ img: UIImage) -> String {
        let name = UUID().uuidString + ".jpg"
        try? img.jpegData(compressionQuality: 0.7)?.write(to: Store.dir.appendingPathComponent(name))
        return name
    }
    func image(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: Store.dir.appendingPathComponent(name).path)
    }

    // Lookups & money
    func client(_ id: UUID?) -> Client? { clients.first { $0.id == id } }
    func project(_ id: UUID?) -> Project? { projects.first { $0.id == id } }
    func spent(_ pid: UUID) -> Double { receipts.filter { $0.projectID == pid }.reduce(0) { $0 + $1.amount } }
    func budget(_ p: Project) -> Double {
        p.budget + adjustments.filter { $0.projectID == p.id && $0.approved }.reduce(0) { $0 + $1.amount }
    }
    var outstanding: Double { invoices.filter { $0.status != .draft }.reduce(0) { $0 + max($1.balance, 0) } }
    var paid: Double { invoices.reduce(0) { $0 + $1.paidAmount } }
    var unbilled: Double {
        receipts.filter { $0.billable && !$0.invoiced && $0.projectID != nil }.reduce(0) { $0 + $1.amount * (1 + $1.markup / 100) }
        + adjustments.filter { $0.approved && !$0.invoiced }.reduce(0) { $0 + $1.amount }
        + projects.reduce(0) { $0 + $1.tasks.filter { !$0.billed }.reduce(0) { a, t in a + t.hours } * $1.rate }
    }

    /// Builds a draft invoice from unbilled hours, billable receipts (with markup) and approved cost adjustments.
    func makeInvoice(for pid: UUID) -> Invoice? {
        guard let pi = projects.firstIndex(where: { $0.id == pid }) else { return nil }
        var lines: [Line] = []
        for ti in projects[pi].tasks.indices where projects[pi].tasks[ti].hours > 0 && !projects[pi].tasks[ti].billed {
            let t = projects[pi].tasks[ti]
            lines.append(Line(desc: t.title, qty: t.hours, price: projects[pi].rate))
            projects[pi].tasks[ti].billed = true
        }
        for ri in receipts.indices where receipts[ri].projectID == pid && receipts[ri].billable && !receipts[ri].invoiced {
            let r = receipts[ri]
            lines.append(Line(desc: "\(r.vendor) (\(r.category))", qty: 1, price: r.amount * (1 + r.markup / 100)))
            receipts[ri].invoiced = true
        }
        for ai in adjustments.indices where adjustments[ai].projectID == pid && adjustments[ai].approved && !adjustments[ai].invoiced {
            lines.append(Line(desc: "Adjustment: " + adjustments[ai].title, qty: 1, price: adjustments[ai].amount))
            adjustments[ai].invoiced = true
        }
        guard !lines.isEmpty else { return nil }
        var inv = Invoice(number: "INV-\(biz.nextInvoice)", projectID: pid, clientID: projects[pi].clientID, lines: lines, taxRate: biz.taxRate)
        inv.due = Date().addingTimeInterval(Double(biz.terms) * 86400)
        biz.nextInvoice += 1
        invoices.insert(inv, at: 0)
        return inv
    }

    // MARK: Estimates and jobs
    func newEstimate() -> Estimate {
        let e = Estimate(number: "EST-\(biz.nextEstimate)", taxRate: biz.taxRate)
        biz.nextEstimate += 1
        estimates.insert(e, at: 0)
        return e
    }
    /// Approves an estimate and schedules a job carrying its line items.
    func convert(_ id: UUID) {
        guard let i = estimates.firstIndex(where: { $0.id == id }), !estimates[i].converted else { return }
        estimates[i].status = .approved
        estimates[i].converted = true
        let e = estimates[i]
        jobs.append(Job(title: e.title, clientID: e.clientID, estimateID: e.id,
                        start: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(), lines: e.lines, taxRate: e.taxRate))
    }
    /// Marks a job done and, if it repeats, schedules the next visit.
    func completeJob(_ id: UUID) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].status = .done
        let j = jobs[i]
        if let step = j.repeatEvery.step, !j.spawned, let next = Calendar.current.date(byAdding: step.0, value: step.1, to: j.start) {
            jobs[i].spawned = true
            var n = j
            n.id = UUID(); n.start = next; n.status = .scheduled; n.invoiced = false; n.spawned = false
            jobs.append(n)
        }
    }
    func invoiceJob(_ id: UUID) -> Invoice? {
        guard let i = jobs.firstIndex(where: { $0.id == id }), !jobs[i].invoiced, !jobs[i].lines.isEmpty else { return nil }
        let j = jobs[i]
        var inv = Invoice(number: "INV-\(biz.nextInvoice)", clientID: j.clientID, lines: j.lines, taxRate: j.taxRate)
        inv.due = Date().addingTimeInterval(Double(biz.terms) * 86400)
        biz.nextInvoice += 1
        jobs[i].invoiced = true
        invoices.insert(inv, at: 0)
        return inv
    }

    func csv() -> String {
        var out = "Date,Vendor,Category,Project,Amount,Billable,Markup%\n"
        for r in receipts.sorted(by: { $0.date < $1.date }) {
            out += "\(r.date.formatted(date: .numeric, time: .omitted)),\"\(r.vendor)\",\(r.category),\"\(project(r.projectID)?.name ?? "")\",\(r.amount),\(r.billable),\(r.markup)\n"
        }
        return out
    }
}

// MARK: Receipt OCR
extension UIImage {
    func normalized() -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}

func recognizeReceipt(_ img: UIImage, done: @escaping (String, Double?, Date?) -> Void) {
    guard let cg = img.normalized().cgImage else { done("", nil, nil); return }
    let req = VNRecognizeTextRequest { r, _ in
        let lines = (r.results as? [VNRecognizedTextObservation])?.compactMap { $0.topCandidates(1).first?.string } ?? []
        let vendor = lines.first { $0.rangeOfCharacter(from: .letters) != nil } ?? ""
        func amounts(_ s: String) -> [Double] {
            (try? NSRegularExpression(pattern: #"\d{1,6}[.,]\d{2}\b"#))?
                .matches(in: s, range: NSRange(s.startIndex..., in: s))
                .compactMap { Double(String(s[Range($0.range, in: s)!]).replacingOccurrences(of: ",", with: ".")) } ?? []
        }
        var total: Double?
        for l in lines where l.lowercased().contains("total") && !l.lowercased().contains("sub") {
            if let a = amounts(l).last { total = a }
        }
        if total == nil { total = lines.flatMap(amounts).max() }
        let text = lines.joined(separator: "\n")
        let date = (try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue))?
            .firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date
        DispatchQueue.main.async { done(vendor, total, date) }
    }
    req.recognitionLevel = .accurate
    DispatchQueue.global().async { try? VNImageRequestHandler(cgImage: cg).perform([req]) }
}
