import Foundation

func L(_ key: String, _ arguments: CVarArg...) -> String {
    let chosen = Settings.language
        .flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }
        .flatMap(Bundle.init(path:))
    let format = (chosen ?? .main).localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}
