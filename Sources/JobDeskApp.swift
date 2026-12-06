import SwiftUI
import VisionKit

@main
struct JobDeskApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            TabView {
                Dashboard().tabItem { Label("Home", systemImage: "chart.bar") }
                ScheduleView().tabItem { Label("Schedule", systemImage: "calendar") }
                EstimatesView().tabItem { Label("Estimates", systemImage: "list.clipboard") }
                InvoicesView().tabItem { Label("Invoices", systemImage: "doc.text") }
                MoreView().tabItem { Label("More", systemImage: "ellipsis.circle") }
            }
            .environmentObject(store)
        }
    }
}

struct Scanner: UIViewControllerRepresentable {
    var done: (UIImage) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController(); v.delegate = context.coordinator; return v
    }
    func updateUIViewController(_ v: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(done) }
    final class Coord: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (UIImage) -> Void
        init(_ d: @escaping (UIImage) -> Void) { done = d }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 { done(scan.imageOfPage(at: 0)) }
            c.dismiss(animated: true)
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { c.dismiss(animated: true) }
    }
}
