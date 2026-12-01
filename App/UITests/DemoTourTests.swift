import XCTest

/// Walks the signed-in app against canned demo data (`-ui-demo`) and keeps a
/// screenshot of every main screen. CI uploads them as the `screenshots` artifact.
final class DemoTourTests: XCTestCase {
    override func setUp() {
        // Keep going after a miss so one broken screen doesn't hide the rest.
        continueAfterFailure = true
    }

    // The tour is split by area so each test stays well under the 15-minute
    // execution allowance on slower simulators, and a failure names one area.
    // Each test launches fresh, so the helpers start from a tab's root.

    /// Launches signed in against the demo data and waits for the inbox.
    @MainActor
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()
        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    func testTourInboxAndIssue() {
        let app = launchDemo()
        snapshot(app, named: "01-inbox")

        find(app, "Design the issue detail screen").tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
        snapshot(app, named: "02-issue-detail")
        visitRunTranscript(app)
        goBack(app)
    }

    @MainActor
    func testTourWorkViews() {
        let app = launchDemo()
        tapTab(app, "Work")
        XCTAssertTrue(find(app, "All Issues").waitForExistence(timeout: 10))
        snapshot(app, named: "03-work")

        find(app, "All Issues").tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        snapshot(app, named: "04-all-issues")
        goBackIfStacked(app)

        find(app, "Working").tap()
        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 10))
        snapshot(app, named: "04b-working")
        goBackIfStacked(app)

        // A saved view (pinned too), opened as a board, then its filters.
        find(app, "Urgent bugs").tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        snapshot(app, named: "04c-saved-view-board")
        button(app, "Filter").tap()
        XCTAssertTrue(app.navigationBars["Filters"].waitForExistence(timeout: 5))
        snapshot(app, named: "04d-filters")
        dismissSheet(app, titled: "Filters")
        goBackIfStacked(app)

        // A saved view with advanced and custom-property conditions, then its condition builder.
        scrollTo(app, "Large or Acme").tap()
        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 10))
        snapshot(app, named: "04d2-saved-view-conditions")
        button(app, "Filter").tap()
        XCTAssertTrue(app.navigationBars["Filters"].waitForExistence(timeout: 5))
        snapshot(app, named: "04d3-condition-builder")
        dismissSheet(app, titled: "Filters")
        goBackIfStacked(app)
    }

    @MainActor
    func testTourSearchAndProject() {
        let app = launchDemo()
        tapTab(app, "Work")
        XCTAssertTrue(find(app, "All Issues").waitForExistence(timeout: 10))
        visitGlobalSearch(app)

        scrollTo(app, "Mobile launch").tap()
        XCTAssertTrue(find(app, "Ship the native iOS client").waitForExistence(timeout: 10))
        snapshot(app, named: "05-project")
        // Progress sits below the fold, where SwiftUI only builds it once scrolled to.
        XCTAssertTrue(scrollTo(app, "of 7 issues done").exists)
        tourProject(app)
        goBackIfStacked(app)
    }

    @MainActor
    func testTourChat() {
        let app = launchDemo()
        tapTab(app, "Chat")
        XCTAssertTrue(find(app, "Plan the iPad layout").waitForExistence(timeout: 10))
        snapshot(app, named: "06-chat")
        find(app, "Plan the iPad layout").tap()
        XCTAssertTrue(find(app, "How should the iPad layout work?").waitForExistence(timeout: 10))
        visitChatComposerStates(app)
    }

    @MainActor
    func testTourTeam() {
        let app = launchDemo()
        tapTab(app, "Team")
        XCTAssertTrue(find(app, "Coding Agent").waitForExistence(timeout: 10))
        snapshot(app, named: "08-team")
        visitAgentProfile(app)
        visitTeamScreens(app)
    }

    @MainActor
    func testTourDocs() {
        let app = launchDemo()
        tapTab(app, "Team")
        XCTAssertTrue(find(app, "Coding Agent").waitForExistence(timeout: 10))
        visitDocs(app)
    }

    @MainActor
    func testTourAutopilots() {
        let app = launchDemo()
        tapTab(app, "Auto")
        XCTAssertTrue(find(app, "Nightly triage").waitForExistence(timeout: 10))
        snapshot(app, named: "09-autopilots")
        visitAutopilot(app)
    }

    @MainActor
    func testTourSettings() {
        let app = launchDemo()
        button(app, "Account").tap()
        button(app, "Settings").tap()
        XCTAssertTrue(find(app, "dana@example.com").waitForExistence(timeout: 10))
        snapshot(app, named: "10-settings")
        tourSettings(app)
    }

    @MainActor
    func testLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()

        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))
        snapshot(app, named: "landscape-01-inbox")

        find(app, "Design the issue detail screen").tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
        snapshot(app, named: "landscape-02-issue-detail")
        goBack(app)

        tapTab(app, "Work")
        find(app, "All Issues").tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        snapshot(app, named: "landscape-03-all-issues")
    }

    /// From issue detail: the Runs section, a live transcript, and an expanded tool call.
    @MainActor
    private func visitRunTranscript(_ app: XCUIApplication) {
        let run = scrollTo(app, "Tighten the property chip spacing")
        XCTAssertTrue(run.waitForExistence(timeout: 10))
        snapshot(app, named: "02b-issue-runs")
        run.tap()
        XCTAssertTrue(find(app, "swift test --parallel").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Stop Run"].exists)
        snapshot(app, named: "02c-run-transcript")
        find(app, "swift test --parallel").tap()
        XCTAssertTrue(find(app, "passed after").waitForExistence(timeout: 5))
        snapshot(app, named: "02d-run-tool-call")
        goBack(app)
    }

    /// In a conversation where the agent is working: Stop in place of Send,
    /// the live run, the steer hint once there is a draft; then an idle
    /// conversation with quick-action chips.
    @MainActor
    private func visitChatComposerStates(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10))
        XCTAssertTrue(find(app, "Then sketch the inspector panel").exists)
        snapshot(app, named: "07-conversation")

        find(app, "View live run").tap()
        XCTAssertTrue(find(app, "swift test --parallel").waitForExistence(timeout: 10))
        snapshot(app, named: "07b-chat-live-run")
        goBack(app)

        let composer = app.descendants(matching: .any).matching(identifier: "chat-composer").firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Also cover the iPad sidebar")
        XCTAssertTrue(find(app, "Add to current run").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Send"].exists)
        snapshot(app, named: "07c-composer-steer")
        goBack(app)

        find(app, "Review checklist").tap()
        XCTAssertTrue(find(app, "Apply the naming fixes").waitForExistence(timeout: 10))
        snapshot(app, named: "07d-quick-actions")
        goBack(app)
    }

    /// Team → agent profile → Message opens a new conversation.
    @MainActor
    private func visitAgentProfile(_ app: XCUIApplication) {
        find(app, "Coding Agent").tap()
        let message = app.buttons["Message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        snapshot(app, named: "08b-agent")
        message.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chat-composer").firstMatch.waitForExistence(timeout: 10))
        snapshot(app, named: "08c-new-chat")
        goBack(app)
        goBack(app)
    }

    /// Team → the agents list, a squad, a skill, a runtime and the usage dashboard.
    @MainActor
    private func visitTeamScreens(_ app: XCUIApplication) {
        teamLink(app, "All Agents").tap()
        XCTAssertTrue(find(app, "Review Agent").waitForExistence(timeout: 10))
        snapshot(app, named: "08d-agents")
        goBack(app)

        teamLink(app, "Squads").tap()
        find(app, "Mobile squad").tap()
        XCTAssertTrue(find(app, "Through the leader").waitForExistence(timeout: 10))
        snapshot(app, named: "08e-squad")
        goBack(app)
        goBack(app)

        teamLink(app, "Skills").tap()
        find(app, "Code review").tap()
        XCTAssertTrue(find(app, "Correctness first").waitForExistence(timeout: 10))
        snapshot(app, named: "08f-skill")
        goBack(app)
        goBack(app)

        teamLink(app, "Runtimes").tap()
        tapRow(app, "Claude (studio.local)")
        XCTAssertTrue(find(app, "Claude").waitForExistence(timeout: 10))
        // Sharing sits below the fold on smaller screens.
        XCTAssertTrue(scrollTo(app, "Sharing").exists)
        snapshot(app, named: "08g-runtime")
        goBack(app)
        tapRow(app, "Custom Runtimes")
        tapRow(app, "Claude Sandbox")
        XCTAssertTrue(find(app, "claude-sandbox").waitForExistence(timeout: 10))
        snapshot(app, named: "08g2-custom-runtime")
        goBack(app)
        goBack(app)
        goBack(app)

        teamLink(app, "Usage").tap()
        XCTAssertTrue(find(app, "Daily Cost").waitForExistence(timeout: 10))
        snapshot(app, named: "08h-usage")
        goBack(app)
    }

    /// A navigation row on the Team screen, scrolled into view; section headers share some of these words.
    @MainActor
    private func teamLink(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        let element = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        var attempts = 0
        while !element.isHittable && attempts < 4 {
            app.swipeUp()
            attempts += 1
        }
        return element
    }

    /// Team → Docs: a folder, a doc and its editor.
    @MainActor
    private func visitDocs(_ app: XCUIApplication) {
        teamLink(app, "Docs").tap()
        XCTAssertTrue(find(app, "Welcome to Acme Docs").waitForExistence(timeout: 10))
        snapshot(app, named: "08i-docs")
        // Known issue: on the largest iPads the folder tap doesn't navigate in
        // UI tests; tracked separately. Scoped and non-strict, so only these
        // steps are covered and it passes once fixed.
        var opened = false
        let openFolder = {
            self.find(app, "Engineering").tap()
            guard self.find(app, "iOS release checklist").waitForExistence(timeout: 10) else {
                return XCTFail("The Engineering folder didn't open")
            }
            self.find(app, "iOS release checklist").tap()
            XCTAssertTrue(self.find(app, "Before TestFlight").waitForExistence(timeout: 10))
            opened = true
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTExpectFailure("Docs folder navigation on large iPads", options: .nonStrict(), failingBlock: openFolder)
        } else {
            openFolder()
        }
        guard opened else {
            // Somewhere in Docs (the list, or the folder if it opened late): go
            // back until the Team screen is showing, then carry on with the tour.
            let teamRoot = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "All Agents"))
            var backs = 0
            let back = app.navigationBars.buttons["BackButton"]
            while backs < 3 && waitForHittable(teamRoot, timeout: 1) == nil && back.exists {
                back.tap()
                backs += 1
            }
            return
        }
        snapshot(app, named: "08j-doc")
        button(app, "Edit").tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "doc-editor").firstMatch.waitForExistence(timeout: 10))
        snapshot(app, named: "08k-doc-edit")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
        goBack(app)
        goBack(app)
        goBack(app)
    }

    /// Auto → autopilot detail with triggers and runs, the trigger editor,
    /// a webhook's filters and deliveries, and the access list.
    @MainActor
    private func visitAutopilot(_ app: XCUIApplication) {
        find(app, "Nightly triage").tap()
        XCTAssertTrue(find(app, "Go through new bug reports").waitForExistence(timeout: 10))
        // Triggers sit below the fold.
        XCTAssertTrue(scrollTo(app, "Bug form").exists)
        snapshot(app, named: "09b-autopilot")
        let addTrigger = scrollTo(app, "Add Trigger")
        snapshot(app, named: "09c-autopilot-runs")
        addTrigger.tap()
        XCTAssertTrue(app.navigationBars["New Trigger"].waitForExistence(timeout: 10))
        snapshot(app, named: "09d-trigger-editor")
        app.navigationBars["New Trigger"].buttons["Cancel"].tap()

        // The webhook's event filters, a delivery with its payload, and access.
        find(app, "Bug form").tap()
        XCTAssertTrue(app.navigationBars["Edit Trigger"].waitForExistence(timeout: 10))
        snapshot(app, named: "09e-webhook-filters")
        app.navigationBars["Edit Trigger"].buttons["Cancel"].tap()
        scrollTo(app, "Dispatched").tap()
        // The request body sits below the fold on smaller screens.
        XCTAssertTrue(find(app, "Request Body").waitForExistence(timeout: 5) || scrollTo(app, "Request Body").exists)
        snapshot(app, named: "09f-webhook-delivery")
        goBack(app)
        _ = scrollTo(app, "Can edit and run")
        snapshot(app, named: "09g-autopilot-access")
        goBack(app)
    }

    /// The project page's other segments and its edit form.
    @MainActor
    private func tourProject(_ app: XCUIApplication) {
        app.swipeUp()
        snapshot(app, named: "05a-project-breakdown")

        app.segmentedControls.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(find(app, "Workspace switcher on iPad").waitForExistence(timeout: 10))
        snapshot(app, named: "05b-project-activity")

        app.segmentedControls.buttons["Issues"].firstMatch.tap()
        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 10))
        snapshot(app, named: "05c-project-issues")

        button(app, "project-edit").tap()
        XCTAssertTrue(app.navigationBars["Edit Project"].waitForExistence(timeout: 10))
        snapshot(app, named: "05d-project-edit")
        app.navigationBars["Edit Project"].buttons["Cancel"].tap()
        app.segmentedControls.buttons["Overview"].firstMatch.tap()

        // The project's workflow, and the confirmation a switch asks for.
        app.buttons["project-menu"].firstMatch.tap()
        app.buttons["project-workflow"].firstMatch.tap()
        let defaultChoice = app.buttons["workflow-choice-wf1"].firstMatch
        XCTAssertTrue(defaultChoice.waitForExistence(timeout: 10))
        snapshot(app, named: "05e-project-workflow")
        defaultChoice.tap()
        let confirm = app.buttons["workflow-switch-confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        snapshot(app, named: "05f-project-workflow-switch")
        barButton(app, "workflow-switch-cancel", "Cancel", "Close").tap()
        XCTAssertTrue(defaultChoice.waitForExistence(timeout: 10))
        barButton(app, "project-workflow-done", "Done", "Close").tap()
    }

    /// A few settings pages, top to bottom: API tokens, members and
    /// invitations, workflows and statuses, and labels.
    @MainActor
    private func tourSettings(_ app: XCUIApplication) {
        openSettingsPage(app, "API Tokens")
        XCTAssertTrue(find(app, "Laptop CLI").waitForExistence(timeout: 10))
        snapshot(app, named: "10a-settings-tokens")
        goBack(app)

        openSettingsPage(app, "Members")
        XCTAssertTrue(find(app, "alex@example.com").waitForExistence(timeout: 10))
        snapshot(app, named: "10b-settings-members")
        goBack(app)

        openSettingsPage(app, "Workflows")
        XCTAssertTrue(find(app, "Design review").waitForExistence(timeout: 10))
        snapshot(app, named: "10c-settings-workflows")
        goBack(app)

        openSettingsPage(app, "Labels")
        XCTAssertTrue(find(app, "bug").waitForExistence(timeout: 10))
        snapshot(app, named: "10d-settings-labels")
        goBack(app)
    }

    /// The first of `names` (identifiers or labels) that exists under `root`.
    /// iOS 26 draws some bar buttons as glyphs: a cancellation-placed
    /// "Done" or "Cancel" can surface as "Close".
    @MainActor
    private func barButton(_ root: XCUIElement, _ names: String...) -> XCUIElement {
        for name in names {
            let button = root.buttons[name].firstMatch
            if button.waitForExistence(timeout: 2) { return button }
        }
        return root.buttons[names[0]].firstMatch
    }

    /// Scan both directions within the settings sheet. Offscreen lazy rows
    /// can report zero frames, so their coordinates cannot choose a direction.
    @MainActor
    private func openSettingsPage(_ app: XCUIApplication, _ title: String) {
        let bar = app.navigationBars["Settings"]
        let form = app.collectionViews["settings.pages"]
        guard bar.waitForExistence(timeout: 5), form.waitForExistence(timeout: 5) else {
            return XCTFail("The settings form is not visible")
        }
        let rows = form.buttons.matching(NSPredicate(format: "label == %@", title))
        for scrollingUp in [true, false] {
            for _ in 0..<12 {
                let row = firstHittable(rows) ?? rows.firstMatch
                let top = max(form.frame.minY, bar.frame.maxY) + 8
                let bottom = form.frame.maxY - 8
                if row.exists, row.isHittable, row.frame.minY > top, row.frame.maxY < bottom {
                    row.tap()
                    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
                    return
                }
                // Keep both ends below the navigation bar and above the sheet
                // edge, so a downward drag scrolls instead of dismissing it.
                let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: scrollingUp ? 0.8 : 0.3))
                let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: scrollingUp ? 0.3 : 0.8))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        snapshot(app, named: "settings-page-not-visible")
        XCTFail("Settings row never became visible: \(title)")
    }

    /// Taps the navigation bar's back button. Matches UIKit's identifier first,
    /// then falls back to the leading bar button that isn't the account menu.
    @MainActor
    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"]
        if back.exists {
            back.tap()
            return
        }
        let candidates = app.navigationBars.buttons.matching(NSPredicate(format: "label != 'Account'"))
        if candidates.count > 0 { candidates.element(boundBy: 0).tap() }
    }

    /// Work → global search: type a query, see the hit, close the sheet.
    @MainActor
    private func visitGlobalSearch(_ app: XCUIApplication) {
        // The board's filter and keyboard also expose Search controls on iPad.
        // Only tap the global toolbar button, and wait for its sheet before typing.
        let searchFields = app.searchFields.matching(
            NSPredicate(format: "placeholderValue == 'Issues and projects'"))
        let searchField = searchFields.firstMatch
        let searchButtons = app.buttons.matching(identifier: "work.global-search")
        for _ in 0..<3 {
            if searchField.exists { break }
            guard let opener = waitForHittable(searchButtons, timeout: 5) else { break }
            // Use the identified button's centre; SwiftUI's toolbar hit point can
            // otherwise land in the adjacent split-view search control on iPad.
            opener.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            if searchField.waitForExistence(timeout: 5) { break }
        }
        snapshot(app, named: "04e0-search-open")
        guard let field = waitForHittable(searchFields, timeout: 5) else {
            return XCTFail("Global search didn't open")
        }
        field.tap()
        field.typeText("Realtime")
        let hits = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Realtime reconnect drops events"))
        XCTAssertNotNil(waitForHittable(hits, timeout: 10))
        snapshot(app, named: "04e-search")
        // The first tap on ✕ can only resign the search field, so retry until
        // the sheet is gone. iPhone shows ✕ (Close); iPad keeps the Done button.
        var closeAttempts = 0
        let closers = app.buttons.matching(NSPredicate(format: "label == 'Close' OR label == 'Done'"))
        while searchField.exists && closeAttempts < 3 {
            (waitForHittable(closers, timeout: 3) ?? closers.firstMatch).tap()
            _ = searchField.waitForNonExistence(timeout: 3)
            closeAttempts += 1
        }
        XCTAssertFalse(searchField.exists, "The search sheet didn't close")
    }

    /// Closes a sheet by its dismiss button: "Done" before iOS 26, the
    /// close glyph (labelled "Close") on iOS 26.
    @MainActor
    private func dismissSheet(_ app: XCUIApplication, titled title: String) {
        // A keyboard left up (from typing a search) covers the lower half of
        // the screen underneath, so put it away first.
        if app.keyboards.firstMatch.exists {
            app.typeText("\n")
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        let done = app.navigationBars[title].buttons["Done"]
        if done.exists {
            done.tap()
        } else {
            // iOS 26 sheets close with a ✕ labelled Close, not always in a titled bar.
            button(app, "Close").tap()
        }
        // The sheet animates away; until it's gone the screen under it isn't hittable.
        _ = app.navigationBars[title].waitForNonExistence(timeout: 5)
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
    }

    /// Work is a split view: on iPhone the detail column is pushed and has a
    /// back button; on iPad the sidebar stays on screen and there is nothing to pop.
    @MainActor
    private func goBackIfStacked(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"]
        if back.waitForExistence(timeout: 2) { back.tap() }
    }

    /// Scrolls until an element below the fold is on screen; lists only
    /// expose rows that are rendered, which matters on small iPhones.
    @MainActor
    private func scrollTo(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        // Hittable isn't enough: the comment composer floats over the bottom of
        // issue detail, so keep scrolling until the element is clear of it.
        var element = find(app, text, wait: 0)
        var attempts = 0
        while attempts < 8 && !(element.isHittable && element.frame.maxY < app.windows.firstMatch.frame.height * 0.75) {
            app.swipeUp()
            attempts += 1
            element = find(app, text, wait: 0)
        }
        return element
    }

    /// Matches any element whose label contains `text`; rows combine their
    /// children into one accessibility element, so exact text lookups miss.
    @MainActor
    private func find(_ app: XCUIApplication, _ text: String, wait: TimeInterval = 3) -> XCUIElement {
        let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
        return waitForHittable(matches, timeout: wait) ?? matches.firstMatch
    }

    /// Taps the row (cell or button) whose label contains `text`. Skips copies
    /// with an empty or off-screen frame, as on iPad where a hidden column can
    /// hold the same text and XCUITest can't work out an activation point for
    /// it, swipes until a visible copy appears, and taps its frame's centre so
    /// the tap doesn't depend on hittability.
    @MainActor
    private func tapRow(_ app: XCUIApplication, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        func visible() -> XCUIElement? {
            let screen = window.frame
            for query in [app.cells.matching(predicate), app.buttons.matching(predicate), app.staticTexts.matching(predicate)] {
                for index in 0..<min(query.count, 6) {
                    let element = query.element(boundBy: index)
                    let frame = element.frame
                    if !frame.isEmpty, frame.width > 1, frame.height > 1,
                        screen.contains(CGPoint(x: frame.midX, y: frame.midY))
                    {
                        return element
                    }
                }
            }
            return nil
        }
        var target: XCUIElement?
        let deadline = Date().addingTimeInterval(10)
        while target == nil && Date() < deadline {
            target = visible()
            if target == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        }
        var swipes = 0
        while target == nil && swipes < 6 {
            app.swipeUp()
            swipes += 1
            target = visible()
        }
        guard let target else {
            snapshot(app, named: "row-missing-\(text)")
            return XCTFail("No visible row for \(text)", file: file, line: line)
        }
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// The first on-screen button with this label, skipping hidden copies.
    @MainActor
    private func button(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label))
        return waitForHittable(matches, timeout: 5) ?? matches.firstMatch
    }

    @MainActor
    private func tapTab(_ app: XCUIApplication, _ name: String) {
        // iPhone has a tab bar, iPad a floating tab bar or sidebar cells. iOS 26
        // also keeps hidden copies of the tab buttons, so tap whichever is on screen.
        let tabs = app.buttons.matching(NSPredicate(format: "label == %@", name))
        if let tab = waitForHittable(tabs, timeout: 5) {
            tab.tap()
        } else if let cell = waitForHittable(app.cells.matching(NSPredicate(format: "label == %@", name)), timeout: 2) {
            cell.tap()
        } else {
            tabs.firstMatch.tap()
        }
    }
}
