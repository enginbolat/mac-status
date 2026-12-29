import AppKit
import Darwin

@main
@MainActor
enum MacStatusAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()

        if CommandLine.arguments.contains("--smoke-test") {
            let ok = delegate.runSmokeTest()
            Darwin.exit(ok ? EXIT_SUCCESS : EXIT_FAILURE)
        }

        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
