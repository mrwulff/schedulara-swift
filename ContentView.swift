import SwiftUI
import WebKit
import Combine

struct ScheduleEntry: Identifiable {
    let id = UUID()
    let date: String
    let time: String
    let jobNumber: String
    let show: String
    let venue: String
    let location: String
    let client: String
    let type: String
    let position: String
    let details: String
    let status: String
    let notes: String
}

class PortalClient: ObservableObject {
    @Published var scheduleHTML: String = ""
    @Published var scheduleEntries: [ScheduleEntry] = []
    
    let email = "your_email@example.com"
    let password = "your_password"
    
    let cacheURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("cached_schedule.html")
    }()
    
    func saveHTML(_ html: String) {
        try? html.write(to: cacheURL, atomically: true, encoding: .utf8)
    }
    
    func loadCachedHTML() {
        if let saved = try? String(contentsOf: cacheURL) {
            self.scheduleHTML = saved
            self.parseSchedule(html: saved)
        }
    }
    
    func parseSchedule(html: String) {
        var entries: [ScheduleEntry] = []
        let pattern = "<tr>(.*?)</tr>"
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) {
            let nsrange = NSRange(html.startIndex..<html.endIndex, in: html)
            let matches = regex.matches(in: html, options: [], range: nsrange)
            for match in matches {
                let rowRange = match.range(at: 1)
                if let range = Range(rowRange, in: html) {
                    let rowHTML = String(html[range])
                    let cols = rowHTML.components(separatedBy: "</td>").map { $0.replacingOccurrences(of: "<.*?>", with: "", options: .regularExpression) }
                    if cols.count >= 12 {
                        let entry = ScheduleEntry(
                            date: cols[0],
                            time: cols[1],
                            jobNumber: cols[2],
                            show: cols[3],
                            venue: cols[4],
                            location: cols[5],
                            client: cols[6],
                            type: cols[7],
                            position: cols[8],
                            details: cols[9],
                            status: cols[10],
                            notes: cols[11]
                        )
                        entries.append(entry)
                    }
                }
            }
        }
        DispatchQueue.main.async {
            self.scheduleEntries = entries
        }
    }
}

struct ContentView: View {
    @StateObject private var portal = PortalClient()
    @State private var showWebLogin = false
    
    var body: some View {
        NavigationStack {
            VStack {
                if portal.scheduleEntries.isEmpty {
                    Text("No schedule loaded")
                        .padding()
                } else {
                    List(portal.scheduleEntries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(entry.date) \(entry.time)").bold()
                            Text(entry.show)
                            Text(entry.venue)
                            Text(entry.location)
                            Text(entry.client)
                            Text(entry.status)
                        }
                        .padding(4)
                    }
                }
            }
            .onAppear {
                portal.loadCachedHTML()
            }
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button("Update / Login") {
                        showWebLogin.toggle()
                    }
                }
            }
            .sheet(isPresented: $showWebLogin) {
                WebLoginView(portal: portal, isPresented: $showWebLogin)
            }
        }
    }
}

struct WebLoginView: UIViewRepresentable {
    @ObservedObject var portal: PortalClient
    @Binding var isPresented: Bool
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self, portal: portal)
    }
    
    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.navigationDelegate = context.coordinator
        
        // Load login page
        if let url = URL(string: "https://www.thinkrhino.com/employee/lasvegas/index.aspx?id=805&cookieCheck=true") {
            let req = URLRequest(url: url)
            webView.load(req)
        }
        
        return webView
    }
    
    func updateUIView(_ uiView: WKWebView, context: Context) { }
    
    class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebLoginView
        var portal: PortalClient
        var loginDone = false
        
        init(_ parent: WebLoginView, portal: PortalClient) {
            self.parent = parent
            self.portal = portal
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript("document.readyState") { result, _ in
                guard let state = result as? String, state == "complete" else { return }
                
                if !self.loginDone {
                    // Fill credentials
                    let jsFillCreds = """
                    document.getElementById('emailaddress').value = '\(self.portal.email)';
                    document.getElementById('mypassword').value = '\(self.portal.password)';
                    """
                    webView.evaluateJavaScript(jsFillCreds) { _, _ in
                        // Click login button
                        let jsClickLogin = "document.getElementById('btnNewLogin').click();"
                        webView.evaluateJavaScript(jsClickLogin) { _, _ in
                            self.loginDone = true
                        }
                    }
                } else {
                    // Click 'View My Schedule'
                    let jsSchedule = """
                    if (typeof WebForm_DoPostBackWithOptions !== 'undefined') {
                        WebForm_DoPostBackWithOptions(new WebForm_PostBackOptions('btnSchedule', '', true, '', '', false, true));
                    }
                    """
                    webView.evaluateJavaScript(jsSchedule) { _, _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            webView.evaluateJavaScript("document.documentElement.outerHTML.toString()") { html, _ in
                                if let htmlStr = html as? String {
                                    self.portal.saveHTML(htmlStr)
                                    self.portal.parseSchedule(html: htmlStr)
                                    // Close WebView automatically
                                    DispatchQueue.main.async {
                                        self.parent.isPresented = false
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
