import Foundation

func tr(_ ru: String, _ en: String) -> String {
    UserDefaults.standard.string(forKey: "chdv.lang") == "en" ? en : ru
}
