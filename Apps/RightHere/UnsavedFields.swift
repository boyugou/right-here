import Foundation

/// The fields of the window that hold typing the config does not have yet. A field makes its change when it is left, and ⌘Q leaves none: what was typed in it was gone. The app asks here
/// before it quits.
@MainActor
final class UnsavedFields {
    /// Makes a field's change and says whether the config has it now.
    typealias Finish = @MainActor () async -> Bool

    private var fields: [UUID: Finish] = [:]
    /// The fields whose refused change has stopped a quit once. The person was told, and the next ⌘Q quits.
    private var told: Set<UUID> = []
    /// Changes that fields asked for when their page went away, which nothing else waits for.
    private var leaving = 0

    var isEmpty: Bool { fields.isEmpty && leaving == 0 }

    func hold(_ field: UUID, finish: @escaping Finish) { fields[field] = finish }
    func release(_ field: UUID) {
        fields[field] = nil
        told.remove(field)
    }

    func leave(_ change: @escaping @MainActor () async -> Void) {
        leaving += 1
        Task {
            await change()
            leaving -= 1
        }
    }

    /// Makes the change of every field, one after the other, and says whether the app may quit. `false` when a change was refused or waits for the person's yes, the first time: the window says
    /// so, and the field keeps what was typed.
    /// - Parameter waits: How often the changes of pages that went away are waited for, 20 milliseconds each time; it is for a write that never ends. The waits are counted and no clock is
    ///   asked: a clock goes on while the Mac sleeps or the app is busy, and the app would quit over a change that had no chance to be written.
    func finish(waits: Int = 1500) async -> Bool {
        var mayQuit = true
        for (field, finish) in fields {
            if await finish() { release(field) } else if told.insert(field).inserted { mayQuit = false }
        }
        var left = waits
        while leaving > 0, left > 0 {
            try? await Task.sleep(for: .milliseconds(20))
            left -= 1
        }
        return mayQuit
    }
}
