import Foundation
import UIKit

enum CrashLogger {
    private static let key = "chdv.crash.lastLog"

    static func install() {
        NSSetUncaughtExceptionHandler { exc in
            let text = "\(Date()): \(exc.name.rawValue)\n\(exc.reason ?? "")\n" + exc.callStackSymbols.prefix(25).joined(separator: "\n")
            UserDefaults.standard.set(text, forKey: CrashLogger.key)
        }
        flushPreviousIntoDiag()
    }

    static func flushPreviousIntoDiag() {
        if let prev = UserDefaults.standard.string(forKey: key), !prev.isEmpty {
            DiagLog.add("ПРЕДЫДУЩИЙ КРАШ ПРИЛОЖЕНИЯ:\n\(prev.prefix(1800))")
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
