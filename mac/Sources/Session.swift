@MainActor
protocol Session: AnyObject {
    var target: TargetWindow { get }
    func start()
    func end(_ message: String?)
}
