import AllInOneIMECore

extension ComposerSession {
    func waitForOneAtList() {
        guard let id = composer.waitToOpenOneAtList() else { return }
        host.later(OneAtList.pause) { [weak self] in self?.feed { $0.oneAtPaused(id: id) } }
    }
}
