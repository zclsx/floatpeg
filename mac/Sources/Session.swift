@MainActor
protocol Session: AnyObject {
    var target: TargetWindow { get }
    var isConcealed: Bool { get set }
    func start()
    func end(_ message: String?)
}
