// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// A document together with its undo history.
///
/// All changes go through steps. The editor compares the document before and after
/// each step and stores only the difference, so tools don't record anything
/// themselves.
///
/// Use `perform` for a single command. For a drag, call `beginStep`, then `modify`
/// for each movement, then `endStep` (or `cancelStep`), and it undoes as one step.
public struct DocumentEditor: Sendable {
    private struct Step: Sendable {
        var name: String
        var edit: DocumentEdit
    }

    private struct OpenStep: Sendable {
        var name: String
        var before: PaintDocument
    }

    public private(set) var document: PaintDocument
    private var undoSteps: [Step] = []
    private var redoSteps: [Step] = []
    private var openStep: OpenStep?
    private let memoryLimit: Int

    /// The oldest steps are forgotten once the history's pixels take more than
    /// `memoryLimit` bytes. The latest step can always be undone.
    public init(_ document: PaintDocument, memoryLimit: Int = 512 << 20) {
        self.document = document
        self.memoryLimit = memoryLimit
    }

    /// How many steps can be undone.
    public var undoCount: Int { undoSteps.count }
    public var isInStep: Bool { openStep != nil }
    public var canUndo: Bool { !isInStep && !undoSteps.isEmpty }
    public var canRedo: Bool { !isInStep && !redoSteps.isEmpty }
    /// The name of the step that `undo` would reverse, for the Edit menu.
    public var undoName: String? { canUndo ? undoSteps.last?.name : nil }
    public var redoName: String? { canRedo ? redoSteps.last?.name : nil }

    /// The document without the changes of a step that is still open. Save this one.
    public var settledDocument: PaintDocument { openStep?.before ?? document }

    /// Makes a layer active. This isn't an undo step, and it keeps the redo history.
    @discardableResult
    public mutating func activate(_ id: Layer.ID) -> Bool {
        document.activate(id)
    }

    /// Makes a change as one undo step, and returns the canvas area to redraw, which is
    /// empty for changes that can't be seen. Returns nil, and adds no step, if nothing
    /// changed.
    @discardableResult
    public mutating func perform(
        _ name: String, _ change: (inout PaintDocument) throws -> Void
    ) rethrows -> PixelRect? {
        beginStep(name)
        do {
            try change(&document)
        } catch {
            cancelStep()
            throw error
        }
        return endStep()
    }

    /// Starts a step made of several changes. A step that is still open is ended first.
    public mutating func beginStep(_ name: String) {
        endStep()
        openStep = OpenStep(name: name, before: document)
    }

    /// Changes the document within the open step. Does nothing, and returns false,
    /// if no step is open.
    @discardableResult
    public mutating func modify(_ change: (inout PaintDocument) -> Void) -> Bool {
        guard isInStep else { return false }
        change(&document)
        return true
    }

    /// Finishes the open step, and returns the area it changed. Returns nil, and adds no
    /// step to the history, if nothing changed or no step was open.
    @discardableResult
    public mutating func endStep() -> PixelRect? {
        guard let step = openStep else { return nil }
        openStep = nil
        // Stored backwards: the edit that would undo the step.
        guard let edit = DocumentEdit(from: document, to: step.before) else { return nil }
        undoSteps.append(Step(name: step.name, edit: edit))
        redoSteps.removeAll()
        forgetOldSteps()
        return edit.area.intersection(document.bounds).union(resizedArea(from: step.before))
    }

    /// Abandons the open step, putting the document back as it was.
    /// Returns the area to redraw.
    @discardableResult
    public mutating func cancelStep() -> PixelRect {
        guard let step = openStep else { return .empty }
        openStep = nil
        let edit = DocumentEdit(from: document, to: step.before)
        document = step.before
        return edit?.area ?? .empty
    }

    /// Reverses the latest step, and returns the area to redraw.
    /// Returns nil if there is nothing to undo or a step is open.
    @discardableResult
    public mutating func undo() -> PixelRect? {
        guard canUndo, let step = undoSteps.popLast() else { return nil }
        return apply(step, reverseInto: \.redoSteps)
    }

    /// Repeats the latest undone step, and returns the area to redraw.
    /// Returns nil if there is nothing to redo or a step is open.
    @discardableResult
    public mutating func redo() -> PixelRect? {
        guard canRedo, let step = redoSteps.popLast() else { return nil }
        return apply(step, reverseInto: \.undoSteps)
    }

    private mutating func apply(
        _ step: Step, reverseInto steps: WritableKeyPath<DocumentEditor, [Step]>
    ) -> PixelRect {
        let current = document
        document = step.edit.apply(to: current)
        if let reverse = DocumentEdit(from: document, to: current) {
            self[keyPath: steps].append(Step(name: step.name, edit: reverse))
        }
        return step.edit.area
    }

    private func resizedArea(from old: PaintDocument) -> PixelRect {
        old.size == document.size ? .empty : document.bounds
    }

    private mutating func forgetOldSteps() {
        var total = 0
        // Count from the newest step back, and drop everything past the limit.
        for i in undoSteps.indices.reversed() {
            total += undoSteps[i].edit.byteCount
            if total > memoryLimit && i < undoSteps.count - 1 {
                undoSteps.removeSubrange(...i)
                return
            }
        }
    }
}
