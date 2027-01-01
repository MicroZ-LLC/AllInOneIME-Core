import Foundation

extension InputSession {
    func warmAhead() {
        guard followsTyping() else { return }
        warmModelAhead()
        prewarmQuestionSession()
    }

    func runWhatIsTyped() {
        guard followsTyping() else { return }
        scheduleLiveSearch()
        scheduleOneAtFiles()
        scheduleRecipientSearch()
        scheduleListRun()
        refreshStatuses()
    }

    func scheduleListRun(now: Bool = false) {
        guard followsTyping() else { return }
        tasks.runList(composer.listQuery, command: composer.draftCommand, now: now, secureInput: nothingLeavesDevice()) { script, query in
            environmentMaker(script, query: query)
        }
    }

    private func refreshStatuses() {
        let listed: [Command]
        if composer.oneAt != nil {
            listed = composer.oneAtVisible.compactMap { if case let .command(command) = $0 { command } else { nil } }
        } else if composer.paletteQuery != nil {
            listed = Array(composer.paletteVisible)
        } else {
            return
        }
        let shown = listed.compactMap(\.script).filter(\.runsStatus)
        guard !shown.isEmpty, !nothingLeavesDevice() else { return }
        let config = services.loadSettings()
        let (index, context, preferences) = (
            services.loadExtensions(config, false), scriptContext(query: ""), services.extensionPreferences
        )
        let post = tasks.poster()
        services.refreshStatuses(
            shown,
            { command in
                let make = SessionTasks.environmentMaker(
                    command, bundle: index.bundle(of: command), config: config, context: context,
                    preferences: preferences, status: true)
                guard case let .success(environment) = await make() else { return nil }
                return environment
            }, { post(.statusEnded) })
    }

    private func scheduleRecipientSearch() {
        let query = composer.recipientQuery.flatMap { services.cachedContacts() == nil ? $0 : nil }
        tasks.findRecipients(query, recent: services.loadRecentHandles, contacts: services.loadContacts)
    }

    private func scheduleOneAtFiles() {
        tasks.searchNamesAsTyped(composer.oneAtFileQuery, history: services.loadOpenHistory, with: services.searchFileNames)
    }

    private func scheduleLiveSearch() {
        tasks.searchAsTyped(composer.liveQuery, history: services.loadOpenHistory, with: services.searchFiles)
    }
}
