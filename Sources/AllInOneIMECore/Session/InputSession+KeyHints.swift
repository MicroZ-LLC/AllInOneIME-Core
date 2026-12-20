import Foundation

extension InputSession {
    func keyHinted(_ model: PanelModel) -> PanelModel {
        services.loadSettings().keyHints ? model : model.withoutKeyHints
    }
}
