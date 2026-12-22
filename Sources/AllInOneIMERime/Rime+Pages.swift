import AllInOneIMECore
import CRime
import Foundation

extension RimeSession {
    public func candidatePage(_ number: Int) -> EngineSnapshot? {
        let current = snapshot()
        guard number >= 0, current.isComposing, enter() else { return nil }
        defer { leave() }
        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        guard api.pointee.get_context(id, &context) != 0 else { return nil }
        defer { _ = api.pointee.free_context(&context) }
        let size = Int(context.menu.page_size)
        let selectKeys = context.menu.select_keys.map { Array(String(cString: $0)) } ?? []
        var list = RimeCandidateListIterator()
        guard size > 0, api.pointee.candidate_list_from_index(id, &list, Int32(number * size)) != 0 else { return nil }
        defer { api.pointee.candidate_list_end(&list) }
        var page = current
        (page.candidates, page.highlighted, page.pageNumber) = ([], 0, number)
        while page.candidates.count < size, api.pointee.candidate_list_next(&list) != 0 {
            let place = page.candidates.count
            page.candidates.append(Self.row(list.candidate, label: Self.label(place, context, selectKeys)))
        }
        guard !page.candidates.isEmpty else { return nil }
        page.isLastPage = api.pointee.candidate_list_next(&list) == 0
        return page
    }

    static func label(_ place: Int, _ context: RimeContext, _ selectKeys: [Character]) -> String {
        if let labels = context.select_labels, let label = labels[place] { return String(cString: label) }
        return place < selectKeys.count ? String(selectKeys[place]) : String((place + 1) % 10)
    }

    static func row(_ candidate: RimeCandidate, label: String) -> EngineCandidate {
        EngineCandidate(label: label,
                        text: candidate.text.map { String(cString: $0) } ?? "",
                        comment: candidate.comment.map { String(cString: $0) } ?? "")
    }
}
